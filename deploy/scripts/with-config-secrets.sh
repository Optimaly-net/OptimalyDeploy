#!/usr/bin/env bash
# Run a command with the secrets named in the app config `secretsFromEnv` exported as env vars.
# Usage: OPT_SECRETS_JSON='{"NAME":"value",...}' with-config-secrets.sh <app-config.json> <command> [args...]
#
# OPT_SECRETS_JSON is `${{ toJSON(secrets) }}` of the deploy job: every secret the job can see (caller's
# `secrets: inherit` plus the job's GitHub environment). Only names listed in secretsFromEnv are exported;
# OPT_SECRETS_JSON itself is unset before the command runs, so no other secret reaches deploy.sh or hooks.
# A variable that is already set and non-empty (explicit mapping in the workflow) is left as it is.
# Output names only, never values.
set -euo pipefail

APP_CONFIG="${1:?Usage: with-config-secrets.sh <app-config.json> <command> [args...]}"
shift
if [[ $# -eq 0 ]]; then
  echo "Usage: with-config-secrets.sh <app-config.json> <command> [args...]" >&2
  exit 2
fi

secrets_json="${OPT_SECRETS_JSON:-}"
unset OPT_SECRETS_JSON

if [[ -n "$secrets_json" ]] && jq -e '.secretsFromEnv | length > 0' "$APP_CONFIG" >/dev/null 2>&1; then
  # printf | jq (pipe), not a here-string: bash may back a here-string with a temp file on disk.
  if ! printf '%s' "$secrets_json" | jq -e 'type == "object"' >/dev/null 2>&1; then
    echo "ERROR: OPT_SECRETS_JSON is not a JSON object" >&2
    exit 1
  fi

  mapfile -t secret_keys < <(jq -r '.secretsFromEnv[]? // empty' "$APP_CONFIG")
  exported=0
  for key in "${secret_keys[@]}"; do
    [[ -z "$key" ]] && continue
    if [[ ! "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      echo "  skipped secretsFromEnv entry: not a valid env var name" >&2
      continue
    fi
    # GITHUB_* is reserved (GitHub refuses such secret names); never hand out the job token.
    if [[ "${key^^}" == GITHUB_* ]]; then
      echo "  skipped $key: GITHUB_* is reserved" >&2
      continue
    fi
    [[ -n "${!key:-}" ]] && continue
    # Exact value (trailing newlines kept): jq -j prints raw without newline, the sentinel protects $(...).
    value="$(printf '%s' "$secrets_json" | jq -j --arg k "$key" '.[$k] | select(type == "string")'; printf x)"
    value="${value%x}"
    if [[ -n "$value" ]]; then
      export "$key=$value"
      exported=$((exported + 1))
    fi
  done
  unset value secrets_json
  echo "Secrets from secretsFromEnv: $exported exported from GitHub secrets (names in 'Update runtime secrets')"
fi
unset secrets_json

exec "$@"
