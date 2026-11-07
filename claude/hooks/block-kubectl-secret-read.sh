#!/bin/bash
# Deny `kubectl get secret ... -o <format that prints the data>`. Matches whole
# tokens, so a pod or label named "secret" or a jsonpath over secretKeyRef does
# not trip it. Plain `get secrets` (names and types) and `describe secret` (sizes
# only) stay allowed. Aliases, `$(...)` resource names, `exec ... env` and direct
# API calls are out of scope; RBAC is the real boundary.
COMMAND=$(jq -r '.tool_input.command')

is_secret_read() {
  # Split compound commands into one segment per line.
  awk '{ gsub(/&&|\|\||;|\|/, "\n"); print }' <<<"$1" | while IFS= read -r segment; do
    read -r -a tokens <<<"$segment"
    seen_kubectl=0 seen_get=0 expect_value=0 type_seen=0 secret=0 reveals=0 next_is_output=0
    for t in "${tokens[@]}"; do
      if [ $seen_kubectl -eq 0 ]; then
        [ "${t##*/}" = "kubectl" ] && seen_kubectl=1
        continue
      fi
      if [ $next_is_output -eq 1 ]; then
        next_is_output=0
        case "$t" in yaml | json | jsonpath* | go-template* | custom-columns* | template*) reveals=1 ;; esac
        continue
      fi
      if [ $expect_value -eq 1 ]; then
        expect_value=0
        continue
      fi
      case "$t" in
        -o | --output) next_is_output=1; continue ;;
        -o=* | --output=* | -o*)
          # -o=yaml, --output=yaml, -oyaml
          fmt="${t#--output}"
          fmt="${fmt#-o}"
          fmt="${fmt#=}"
          case "$fmt" in yaml | json | jsonpath* | go-template* | custom-columns* | template*) reveals=1 ;; esac
          continue
          ;;
        --template | --template=*) reveals=1; continue ;;
        # Flags whose value is a separate token.
        -n | --namespace | --context | --cluster | --user | --kubeconfig | -l | --selector | \
          --field-selector | -f | --filename | -L | --label-columns | --sort-by | --server | -s | --token | \
          --as | --as-group | --chunk-size | --request-timeout)
          expect_value=1
          continue
          ;;
        -*) continue ;;
      esac
      if [ $seen_get -eq 0 ]; then
        # The first positional after kubectl is the verb.
        [ "$t" = "get" ] && seen_get=1 || break
        continue
      fi
      lower=$(tr '[:upper:]' '[:lower:]' <<<"$t")
      if [ $type_seen -eq 0 ]; then
        # First positional after `get`: a type, a comma list of types, or type/name.
        type_seen=1
        IFS=',' read -r -a parts <<<"$lower"
        for p in "${parts[@]}"; do
          case "${p%%/*}" in secret | secrets | secret.v1 | secrets.v1) secret=1 ;; esac
        done
      elif [[ "$lower" == */* ]]; then
        case "${lower%%/*}" in secret | secrets) secret=1 ;; esac
      fi
    done
    [ $secret -eq 1 ] && [ $reveals -eq 1 ] && { echo hit; exit; }
  done
}

if [ -n "$(is_secret_read "$COMMAND")" ]; then
  jq -n '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "🚨 [System Block] Reading Kubernetes Secret values is prohibited by a system hook. Hand the command to the user instead."
    }
  }'
fi
exit 0
