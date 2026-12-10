input=$(cat)
session=$(jq -r '.session_id' <<<"$input")
tool_use=$(jq -r '.tool_use_id' <<<"$input")
state="${TMPDIR:-/tmp}/claude-commit-wrap/$session/$tool_use"

# Claude Code fires every copy of this hook in parallel when the command
# contains `$()` or a variable, as it then matches every `if`. Only the copy
# whose rename succeeds may rewrite messages.
claimed="$state.$$"
if ! mv "$state" "$claimed" 2>/dev/null; then
  exit 0
fi
read -r vcs before root <"$claimed"
rm -f "$claimed"
# Since the command may have changed directory, check the repo it started in
cd "$root"

case $vcs in
  jj)
    command=(commit-wrap jj --since "$before")
    ;;
  git)
    if [[ $(git rev-parse -q --verify HEAD || echo none) == "$before" ]]; then
      exit 0
    fi
    command=(commit-wrap git)
    ;;
esac

if output=$("${command[@]}" 2>&1); then
  if [[ -z $output ]]; then
    exit 0
  fi
  context="\`${command[*]}\` ran on the commit messages your last Bash command set. Leave its wrapping as it is. Its output:
$output"
else
  context="Tell the user that \`${command[*]}\` failed. The commit messages your last Bash command set may not be wrapped. Its output:
$output"
fi

jq -n --arg context "$context" '{
  hookSpecificOutput: {
    hookEventName: "PostToolUse",
    additionalContext: $context
  }
}'
