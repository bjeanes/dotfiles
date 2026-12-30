# Dry-runs every NixOS and nix-darwin host in this flake against each recent
# nixos-unstable release, newest first. Locks nixpkgs to the first release
# that every host can evaluate and build without compiling anything expensive.
# Run it from the root of the flake.
#
# With --containing REV, it only considers releases that contain that nixpkgs
# commit. If none of those pass, it locks the one with the least to compile.

shopt -s inherit_errexit

releases=https://releases.nixos.org/nixos/unstable
max_candidates=10
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

log() { echo "$@" >&2; }

containing=
while (($# > 0)); do
  case $1 in
    --containing) containing=${2:?--containing needs a nixpkgs revision}; shift 2 ;;
    *) log "usage: update-nixpkgs [--containing REV]"; exit 2 ;;
  esac
done

if [[ -n $containing ]] &&
  ! curl -fs -o /dev/null "https://api.github.com/repos/NixOS/nixpkgs/commits/$containing"; then
  log "couldn't find $containing in nixpkgs on GitHub"
  exit 2
fi

contains() { # rev ancestor
  local status
  status=$(curl -fsS "https://api.github.com/repos/NixOS/nixpkgs/compare/$2...$1?per_page=1" | jq -r .status)
  [[ $status == ahead || $status == identical ]]
}

# Reads .drv store paths and prints "pname path" for each, splitting the
# version off the way builtins.parseDrvName does.
pnames() {
  sed -E 's|^(/nix/store/.{32}-(.*)\.drv)$|\2 \1|; s/-[0-9][^ ]* / /'
}

cached() { # store path
  curl -fsI -o /dev/null "https://cache.nixos.org/$(basename "$1" | cut -c1-32).narinfo"
}

# Counts a source as 1 MiB if the cache doesn't have it.
source_size() { # store path
  curl -fsS "https://cache.nixos.org/$(basename "$1" | cut -c1-32).narinfo" 2>/dev/null |
    awk '/^NarSize:/ { print $2; found = 1 } END { if (!found) print 1048576 }'
}

locked_rev=$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.rev' flake.lock)
locked_time=$(jq -r '.nodes[.nodes.root.inputs.nixpkgs].locked.lastModified' flake.lock)
log "locked: $locked_rev ($(date -d "@$locked_time" +%F))"

attrs=()
while read -r host; do
  attrs+=(".#nixosConfigurations.$host.config.system.build.toplevel")
done < <(nix eval --json .#nixosConfigurations --apply builtins.attrNames 2>/dev/null | jq -r '.[]')
while read -r host; do
  attrs+=(".#darwinConfigurations.$host.system")
done < <(nix eval --json .#darwinConfigurations --apply builtins.attrNames 2>/dev/null |
  jq -r '.[] | select(endswith("-bootstrap") | not)')

# Every release of the channel gets a directory such as
# nixos-26.11pre1119549.d5cc68339997, numbered in the order they were made. We
# only list those sharing the latest release's series prefix.
latest=$(curl -fsSI https://channels.nixos.org/nixos-unstable | sed -nE 's|^location: .*/(nixos-[0-9.]+pre)[0-9]+\..*|\1|Ip')
candidates=()
while read -r release; do
  rev=$(curl -fsS "$releases/$release/git-revision")
  [[ $rev == "$locked_rev" ]] && break
  if [[ -n $containing ]] && ! contains "$rev" "$containing"; then
    break
  fi
  candidates+=("$rev")
  ((${#candidates[@]} < max_candidates)) || break
done < <(curl -fsS "https://nix-releases.s3.amazonaws.com/?list-type=2&prefix=nixos/unstable/$latest&delimiter=/" |
  grep -oE "${latest}[0-9]+\.[0-9a-f]+" | sed -E "s/^${latest}([0-9]+)\..*/\1 &/" | sort -urn | cut -d' ' -f2)

if [[ -n $containing ]] && contains "$locked_rev" "$containing"; then
  log "the current lock already contains $containing"
  containing=
fi
if ((${#candidates[@]} == 0)); then
  if [[ -n $containing ]]; then
    log "no nixos-unstable release contains $containing yet"
    exit 1
  fi
  log "nixpkgs is already locked to the latest nixos-unstable release"
  exit 0
fi

# Computed on first use and kept for the rest of the run.
locked_closure() { # attr
  local file=$work/locked-closure-${1//[^A-Za-z0-9]/_}
  if [[ ! -f $file ]]; then
    nix-store -qR "$(nix eval --raw "$1.drvPath" 2>/dev/null)" | grep '\.drv$' | pnames >"$file"
  fi
  echo "$file"
}

# A closure can hold several variants of one package, such as an overridden
# nodejs beside the stock one. Building it locally only counts as a regression
# if the cache had every one of them.
was_cached() { # attr pname
  local drv out found=false
  while read -r drv; do
    found=true
    out=$(nix-store -q --outputs "$drv" | head -1)
    cached "$out" || return 1
  done < <(awk -v p="$2" '$1 == p { print $2 }' "$(locked_closure "$1")")
  $found
}

# Keeps derivations that build a fetched source, such as a release tarball.
# Wrappers can go, because what they wrap is checked on its own. Since
# derivations with allowSubstitutes = false or preferLocalBuild always build
# locally, they never count either.
keep_source_builds() {
  local drvs
  mapfile -t drvs
  ((${#drvs[@]} > 0)) || return 0
  nix derivation show "${drvs[@]}" 2>/dev/null | jq -r '
    def store_path: if startswith("/") then . else "/nix/store/" + . end;
    (.derivations // .) | to_entries[]
    | .value as $drv
    | ($drv.structuredAttrs // ($drv.env.__json | fromjson?) // $drv.env) as $attrs
    | select(($attrs.allowSubstitutes // true) | IN(false, "") | not)
    | select(($attrs.preferLocalBuild // false) | IN(true, "1") | not)
    | ($drv.inputSrcs // $drv.inputs.srcs | map(store_path)) as $local
    | select([$attrs.src, $attrs.srcs] | flatten | map(strings | split(" ")[])
      | any(.[]; startswith("/nix/store/") and (IN($local[]) | not)))
    | .key | store_path'
}

# Reads .drv store paths and prints "path cheap source" or "path expensive
# source" for each, where source is the first fetched source, or "-".
# Since most builds compile something, a build counts as expensive unless we
# recognise it as cheap. The only cheap ones we recognise are Vim plugins, which
# copy files and generate help tags, and Python packages that look pure, which
# copy and byte-compile their sources.
build_costs() {
  local drvs
  mapfile -t drvs
  ((${#drvs[@]} > 0)) || return 0
  nix derivation show "${drvs[@]}" 2>/dev/null | jq -r '
    def store_path: if startswith("/") then . else "/nix/store/" + . end;
    def uses($inputs; re): $inputs | any(.[]; test(re));
    (.derivations // .) | to_entries[]
    | .value as $drv
    | ($drv.structuredAttrs // ($drv.env.__json | fromjson?) // $drv.env) as $attrs
    | ($drv.inputDrvs // $drv.inputs.drvs | keys | map(sub("^(/nix/store/)?.{32}-"; ""))) as $inputs
    | (uses($inputs; "^vim-gen-doc-hook")
      or (uses($inputs; "^pypa-build-hook") and (uses($inputs; "cython|meson|cmake|cargo|maturin|pkg-config") | not))) as $cheap
    | ([$attrs.src, $attrs.srcs] | flatten | map(strings | split(" ")[]) | map(select(startswith("/nix/store/"))) | first // "-") as $src
    | "\(.key | store_path) \(if $cheap then "cheap" else "expensive" end) \($src)"'
}

host_of() { # attr
  local host=${1#.#*Configurations.}
  echo "${host%%.*}"
}

released() { # rev
  date -d "@$(nix flake metadata --json "github:NixOS/nixpkgs/$1" 2>/dev/null | jq -r .lastModified)" +%F
}

packages() { # count
  if (($1 == 1)); then echo "1 package"; else echo "$1 packages"; fi
}

# Reads "package\thost" lines and prints each package once with the hosts it
# affects, or "every host" if it affects all of the hosts that evaluated.
hosts_by_package() { # evaluated
  sort | awk -F'\t' -v all="$1" '
    function flush() { if (name != "") printf "      %-45s %s\n", name, (n == all && all > 1 ? "every host" : hosts) }
    $1 != name { flush(); name = $1; hosts = $2; n = 1; next }
    { hosts = hosts ", " $2; n++ }
    END { flush() }' >&2
}

mib() { # bytes
  awk -v b="$1" 'BEGIN { printf "%.0f MiB", b / 1048576 }'
}

# Sets verdict to one line describing the outcome, for the closing summary, and
# cost to the bytes of source behind the expensive builds that were cached at
# the current lock, summed over every host, or -1 if any host doesn't evaluate.
check() { # rev
  local attr host pkg drv class src misses names more ok=() broken=0 evaluated=0
  cost=0
  : >"$work/misses"
  for attr in "${attrs[@]}"; do
    host=$(host_of "$attr")
    if ! nix build --dry-run "$attr" --override-input nixpkgs "github:NixOS/nixpkgs/$1" \
      2>"$work/dry-run" >/dev/null; then
      log "  ✗ $host doesn't evaluate:"
      { grep 'error:' "$work/dry-run" || true; } | tail -1 | sed -E 's/^ *(error: )?/      /' >&2
      ((++broken))
      continue
    fi
    ((++evaluated))
    awk '/will be built:$/ { f = 1; next } !/^  / { f = 0 } f && /\.drv$/ { print $1 }' \
      "$work/dry-run" | keep_source_builds | pnames >"$work/to-build"
    cut -d' ' -f2 "$work/to-build" | build_costs >"$work/costs"
    misses=$(grep -c $'\texpensive$' "$work/misses" || true)
    : >"$work/srcs"
    while read -r pkg drv; do
      if was_cached "$attr" "$pkg"; then
        read -r class src < <(awk -v d="$drv" '$1 == d { print $2, $3 }' "$work/costs")
        printf '%s\t%s\t%s\n' "$(basename "$drv" .drv | cut -c34-)" "$host" "$class" >>"$work/misses"
        [[ $class != expensive || $src == - ]] || echo "$src" >>"$work/srcs"
      fi
    done <"$work/to-build"
    while read -r src; do
      cost=$((cost + $(source_size "$src")))
    done < <(sort -u "$work/srcs")
    (($(grep -c $'\texpensive$' "$work/misses" || true) > misses)) || ok+=("$host")
  done

  ((${#ok[@]} == 0)) || log "  $(printf '✓ %s  ' "${ok[@]}" | sed 's/ *$//')"
  grep $'\texpensive$' "$work/misses" | cut -f1,2 >"$work/expensive" || true
  grep $'\tcheap$' "$work/misses" | cut -f1,2 >"$work/cheap" || true
  if [[ -s $work/expensive ]]; then
    log "  ✗ $(packages "$(cut -f1 "$work/expensive" | sort -u | wc -l)") cached at the current lock would compile locally:"
    hosts_by_package "$evaluated" <"$work/expensive"
    log "    $(mib "$cost") of source to compile for them, across all hosts"
  fi
  if [[ -s $work/cheap ]]; then
    log "  $(cut -f1 "$work/cheap" | sort -u | wc -l) more would build locally, but they're cheap:"
    hosts_by_package "$evaluated" <"$work/cheap"
  fi

  if ((broken > 0)); then
    cost=-1
    verdict="✗ $broken of ${#attrs[@]} hosts don't evaluate"
    return 1
  fi
  if [[ -s $work/expensive ]]; then
    names=$(cut -f1 "$work/expensive" | sed -E 's/-[0-9].*//' | sort -u)
    more=""
    (($(wc -l <<<"$names") <= 4)) || more=", …"
    verdict="✗ $(wc -l <<<"$names") would compile ($(head -4 <<<"$names" | paste -sd, | sed 's/,/, /g')$more)"
    return 1
  fi
  if [[ -s $work/cheap ]]; then
    verdict="✓ every host builds from cache, apart from $(cut -f1 "$work/cheap" | sort -u | wc -l) cheap packages"
  else
    verdict="✓ every host builds from cache"
  fi
}

summary=()
summarise() {
  log
  log "summary"
  printf '  %s\n' "${summary[@]}" >&2
}

lock() { # rev
  nix flake lock --override-input nixpkgs "github:NixOS/nixpkgs/$1"
}

costs=()
for i in "${!candidates[@]}"; do
  rev=${candidates[i]}
  date=$(released "$rev")
  log
  log "${rev:0:7}  $date"
  if check "$rev"; then
    summary+=("${rev:0:7}  $date  $verdict → locked")
    summarise
    lock "$rev"
    exit 0
  fi
  summary+=("${rev:0:7}  $date  $verdict")
  costs[i]=$cost
done

lowest=''
for c in "${costs[@]}"; do
  if ((c >= 0)) && [[ -z $lowest || $c -lt $lowest ]]; then lowest=$c; fi
done
# Since source size only roughly tracks compile time, costs within 10% of the
# lowest count as a tie, which the newest release wins.
best=''
for i in "${!costs[@]}"; do
  if [[ -n $lowest ]] && ((costs[i] >= 0 && costs[i] * 10 <= lowest * 11)); then best=$i; break; fi
done

if [[ -n $containing && -n $best ]]; then
  summary[best]+=" → locked, as it compiles within 10% of the least ($(mib "${costs[best]}"))"
  summarise
  lock "${candidates[best]}"
  exit 0
fi

summarise
log
log "none of the ${#candidates[@]} newest releases build on every host"
exit 1
