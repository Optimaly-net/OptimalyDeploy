#!/usr/bin/env bash
# Run a command with the secrets named in the app config `secretsFromEnv` exported as env vars.
# Usage: OPT_SECRETS_JSON='{"NAME":"value",...}' with-config-secrets.sh <app-config.json> <command> [args...]
#
# OPT_SECRETS_JSON is `${{ toJSON(secrets) }}` of the deploy job: every secret the job can see (caller's
# `secrets: inherit` plus the job's GitHub environment). Only names listed in secretsFromEnv are exported;
# OPT_SECRETS_JSON itself is unset before the command runs, so no other secret from it reaches deploy.sh or hooks
# (the workflow's explicit v1 mapping of six names is separate and unchanged).
# A variable that is already set and non-empty (explicit mapping in the workflow) is left as it is.
# Output names only, never values. Internal variables use the _ocs_ prefix so config names do not collide with them.
set -euo pipefail

_ocs_config="${1:?Usage: with-config-secrets.sh <app-config.json> <command> [args...]}"
shift
if [[ $# -eq 0 ]]; then
  echo "Usage: with-config-secrets.sh <app-config.json> <command> [args...]" >&2
  exit 2
fi

_ocs_json="${OPT_SECRETS_JSON:-}"
unset OPT_SECRETS_JSON

if [[ -n "$_ocs_json" ]] && jq -e '.secretsFromEnv | length > 0' "$_ocs_config" >/dev/null 2>&1; then
  # printf | jq (pipe), not a here-string: bash may back a here-string with a temp file on disk.
  if ! printf '%s' "$_ocs_json" | jq -e 'type == "object"' >/dev/null 2>&1; then
    echo "ERROR: OPT_SECRETS_JSON is not a JSON object" >&2
    exit 1
  fi

  mapfile -t _ocs_keys < <(jq -r '.secretsFromEnv[]? // empty' "$_ocs_config")
  _ocs_exported=0
  for _ocs_key in "${_ocs_keys[@]}"; do
    [[ -z "$_ocs_key" ]] && continue
    if [[ ! "$_ocs_key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      echo "  skipped secretsFromEnv entry: not a valid env var name" >&2
      continue
    fi
    # GITHUB_* is reserved (GitHub refuses such secret names); never hand out the job token.
    if [[ "${_ocs_key^^}" == GITHUB_* || "$_ocs_key" == _ocs_* ]]; then
      echo "  skipped $_ocs_key: reserved name" >&2
      continue
    fi
    if [[ -n "${!_ocs_key:-}" ]]; then
      echo "  $_ocs_key: already set in the workflow env, kept"
      continue
    fi
    # Exact value (trailing newlines kept): jq -j prints raw without newline, the sentinel protects $(...).
    _ocs_value="$(printf '%s' "$_ocs_json" | jq -j --arg k "$_ocs_key" '.[$k] | select(type == "string")'; printf x)"
    _ocs_value="${_ocs_value%x}"
    if [[ -n "$_ocs_value" ]]; then
      export "$_ocs_key=$_ocs_value"
      _ocs_exported=$((_ocs_exported + 1))
    else
      echo "  $_ocs_key: not among GitHub secrets of this job (secrets/.env keeps its current value)"
    fi
  done
  unset _ocs_value
  echo "Secrets from secretsFromEnv: $_ocs_exported exported from GitHub secrets (names in 'Update runtime secrets')"
fi
unset _ocs_json

exec "$@"
