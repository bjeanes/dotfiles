event=@event@
input=$(cat)

neutral=$(jq -c '{
  session: .session_id,
  call: .tool_use_id,
  cwd: .cwd,
  tool: (.tool_name // ""),
  input: {
    command: .tool_input.command,
    file: .tool_input.file_path,
    text: (.tool_input | .new_string // .content // ([.edits[]?.new_string] | join("\n")))
  }
}' <<<"$input")

set +e
output=$(printf '%s\n' "$neutral" | @hook@)
status=$?
set -e
if ((status != 0)); then
  exit "$status"
fi

if [[ -z $output ]]; then
  exit 0
fi

if [[ $event == pre ]]; then
  if [[ $(jq -r '.block // false' <<<"$output") == true ]]; then
    reason=$(jq -r '.reason // ""' <<<"$output")
    jq -n --arg reason "$reason" '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: $reason
      }
    }'
  fi
else
  context=$(jq -r '.context // empty' <<<"$output")
  if [[ -n $context ]]; then
    jq -n --arg context "$context" '{
      hookSpecificOutput: {
        hookEventName: "PostToolUse",
        additionalContext: $context
      }
    }'
  fi
fi
