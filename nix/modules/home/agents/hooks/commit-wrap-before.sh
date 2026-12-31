input=$(cat)
session=$(jq -r '.session_id' <<<"$input")
tool_use=$(jq -r '.tool_use_id' <<<"$input")
cd "$(jq -r '.cwd' <<<"$input")"

if op=$(jj op log --ignore-working-copy --no-graph -n 1 -T 'id.short()' 2>/dev/null); then
  state="jj $op $(jj root --ignore-working-copy)"
elif root=$(git rev-parse --show-toplevel 2>/dev/null); then
  state="git $(git rev-parse -q --verify HEAD || echo none) $root"
else
  exit 0
fi

dir="${TMPDIR:-/tmp}/claude-commit-wrap/$session"
mkdir -p "$dir"
echo "$state" >"$dir/$tool_use"
