#!/bin/bash
# Deny force pushes. Matches flags as whole tokens, so a branch name such as
# "fix-floor" does not trip it. Alias or `git -c alias.*` bypasses are out of
# scope; remote branch protection is the real backstop.
COMMAND=$(jq -r '.tool_input.command')

is_force_push() {
  # Split compound commands into one segment per line.
  awk '{ gsub(/&&|\|\||;|\|/, "\n"); print }' <<<"$1" | while IFS= read -r segment; do
    read -r -a tokens <<<"$segment"
    seen_git=0 seen_push=0
    for t in "${tokens[@]}"; do
      if [ $seen_push -eq 0 ]; then
        [ "$t" = "git" ] && seen_git=1
        [ $seen_git -eq 1 ] && [ "$t" = "push" ] && seen_push=1
        continue
      fi
      case "$t" in
        --force | --force=* | --force-with-lease | --force-with-lease=* | --force-if-includes) echo hit; exit ;;
        --*) ;;
        -*f*) echo hit; exit ;; # short-flag cluster: -f, -uf, -fu
        +*) echo hit; exit ;;   # +refspec forces that ref
      esac
    done
  done
}

if [ -n "$(is_force_push "$COMMAND")" ]; then
  jq -n '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "🚨 [System Block] git force push: do not run it yourself. If it is needed, ask the user to run it."
    }
  }'
fi
exit 0
