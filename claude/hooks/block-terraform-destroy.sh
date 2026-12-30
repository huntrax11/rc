#!/bin/bash
# Deny `terraform destroy` and its alias `terraform apply -destroy`, with any
# arguments in between. `plan -destroy` only previews, so it stays allowed.
# Text that merely mentions the command can still trip it. Wrapper scripts and
# aliases are out of scope.
COMMAND=$(jq -r '.tool_input.command')
# Join backslash-continued lines so that one command stays in one segment.
COMMAND=${COMMAND//\\$'\n'/ }

is_destroy() {
  # Split compound commands into one segment per line. Drop quotes and
  # substitution characters so `$(terraform ...)` and `bash -c "terraform ..."` match.
  awk '{ gsub(/&&|\|\||;|\|/, "\n"); gsub(/["\047`$()]/, " "); print }' <<<"$1" | while IFS= read -r segment; do
    read -r -a tokens <<<"$segment"
    seen_terraform=0 seen_apply=0
    for t in "${tokens[@]}"; do
      if [ $seen_terraform -eq 0 ]; then
        [ "${t##*/}" = "terraform" ] && seen_terraform=1
        continue
      fi
      case "$t" in
        destroy) echo hit; exit ;;
        apply) seen_apply=1 ;;
        -destroy | --destroy | -destroy=true | --destroy=true)
          [ $seen_apply -eq 1 ] && { echo hit; exit; } ;;
      esac
    done
  done
}

if [ -n "$(is_destroy "$COMMAND")" ]; then
  jq -n '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "🚨 [System Block] terraform destroy: do not run it yourself. If it is needed, ask the user to run it."
    }
  }'
fi
exit 0
