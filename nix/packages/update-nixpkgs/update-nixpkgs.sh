# Dry-runs every NixOS and nix-darwin host in this flake against each recent
# nixos-unstable release, newest first. Locks nixpkgs to the first release
# that every host can evaluate and build without compiling anything expensive.
# Run it from the root of the flake.

shopt -s inherit_errexit

releases=https://releases.nixos.org/nixos/unstable
max_candidates=10
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

log() { echo "$@" >&2; }

# Reads .drv store paths and prints "pname path" for each, splitting the
# version off the way builtins.parseDrvName does.
pnames() {
  sed -E 's|^(/nix/store/.{32}-(.*)\.drv)$|\2 \1|; s/-[0-9][^ ]* / /'
}

cached() { # store path
  curl -fsI -o /dev/null "https://cache.nixos.org/$(basename "$1" | cut -c1-32).narinfo"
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
  candidates+=("$rev")
  ((${#candidates[@]} < max_candidates)) || break
done < <(curl -fsS "https://nix-releases.s3.amazonaws.com/?list-type=2&prefix=nixos/unstable/$latest&delimiter=/" |
  grep -oE "${latest}[0-9]+\.[0-9a-f]+" | sed -E "s/^${latest}([0-9]+)\..*/\1 &/" | sort -urn | cut -d' ' -f2)

if ((${#candidates[@]} == 0)); then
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

# Reads .drv store paths and prints "path cheap" or "path expensive" for each.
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
    | (.value.inputDrvs // .value.inputs.drvs | keys | map(sub("^(/nix/store/)?.{32}-"; ""))) as $inputs
    | (uses($inputs; "^vim-gen-doc-hook")
      or (uses($inputs; "^pypa-build-hook") and (uses($inputs; "cython|meson|cmake|cargo|maturin|pkg-config") | not))) as $cheap
    | "\(.key | store_path) \(if $cheap then "cheap" else "expensive" end)"'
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

# Sets verdict to one line describing the outcome, for the closing summary.
check() { # rev
  local attr host pkg drv misses names more ok=() broken=0 evaluated=0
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
    while read -r pkg drv; do
      if was_cached "$attr" "$pkg"; then
        printf '%s\t%s\t%s\n' "$(basename "$drv" .drv | cut -c34-)" "$host" \
          "$(awk -v d="$drv" '$1 == d { print $2 }' "$work/costs")" >>"$work/misses"
      fi
    done <"$work/to-build"
    (($(grep -c $'\texpensive$' "$work/misses" || true) > misses)) || ok+=("$host")
  done

  ((${#ok[@]} == 0)) || log "  $(printf '✓ %s  ' "${ok[@]}" | sed 's/ *$//')"
  grep $'\texpensive$' "$work/misses" | cut -f1,2 >"$work/expensive" || true
  grep $'\tcheap$' "$work/misses" | cut -f1,2 >"$work/cheap" || true
  if [[ -s $work/expensive ]]; then
    log "  ✗ $(packages "$(cut -f1 "$work/expensive" | sort -u | wc -l)") cached at the current lock would compile locally:"
    hosts_by_package "$evaluated" <"$work/expensive"
  fi
  if [[ -s $work/cheap ]]; then
    log "  $(cut -f1 "$work/cheap" | sort -u | wc -l) more would build locally, but they're cheap:"
    hosts_by_package "$evaluated" <"$work/cheap"
  fi

  if ((broken > 0)); then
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

for rev in "${candidates[@]}"; do
  date=$(released "$rev")
  log
  log "${rev:0:7}  $date"
  if check "$rev"; then
    summary+=("${rev:0:7}  $date  $verdict → locked")
    summarise
    nix flake lock --override-input nixpkgs "github:NixOS/nixpkgs/$rev"
    exit 0
  fi
  summary+=("${rev:0:7}  $date  $verdict")
done

summarise
log
log "none of the ${#candidates[@]} newest releases build on every host"
exit 1
