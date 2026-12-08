#!/usr/bin/env bash
# Tests for deploy/scripts/with-config-secrets.sh and its use by update-secrets.sh (dummy values only).
# Usage: tests/with-config-secrets.test.sh   (bash 4+, jq)
# ok/ko never fail (A && ok || ko is safe); single quotes are meant for the inner bash -c.
# shellcheck disable=SC2015,SC2016
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WRAP="$ROOT/deploy/scripts/with-config-secrets.sh"
UPDATE="$ROOT/deploy/scripts/update-secrets.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail=0
ok() { echo "ok   $1"; }
ko() { echo "FAIL $1" >&2; fail=1; }

# App config like btm-staging: names an app-specific secret (AGENT_UI_HESLO) besides OAUTH2_PROXY_*.
mkdir -p "$TMP/stack"
cat > "$TMP/app.json" <<EOF
{
  "id": "test-app",
  "server": "test",
  "stackPath": "$TMP/stack",
  "secretsFromEnv": ["AGENT_UI_HESLO", "OAUTH2_PROXY_CLIENT_SECRET", "MULTI_LINE", "NOT_IN_GITHUB", "bad-name", "GITHUB_TOKEN"],
  "secretsFile": "secrets/.env"
}
EOF
cat > "$TMP/servers.json" <<'EOF'
{ "servers": { "test": { "runnerLabels": ["self-hosted"], "deployMode": "local" } } }
EOF
export OPT_SERVERS_FILE="$TMP/servers.json"

SECRETS_JSON='{
  "github_token": "dummy-job-token",
  "AGENT_UI_HESLO": "dummy-agent-ui",
  "OAUTH2_PROXY_CLIENT_SECRET": "dummy-oauth-from-json",
  "MULTI_LINE": "line1\nline2\n",
  "NOT_NAMED_IN_CONFIG": "dummy-must-not-leak"
}'

# 1. Only names from secretsFromEnv are exported; the JSON itself is gone.
env -u OAUTH2_PROXY_CLIENT_SECRET OPT_SECRETS_JSON="$SECRETS_JSON" \
  "$WRAP" "$TMP/app.json" bash -c 'env > "$0"' "$TMP/env.txt" >/dev/null 2>&1
grep -qx 'AGENT_UI_HESLO=dummy-agent-ui' "$TMP/env.txt" && ok "named secret exported" || ko "named secret exported"
grep -qx 'OAUTH2_PROXY_CLIENT_SECRET=dummy-oauth-from-json' "$TMP/env.txt" && ok "OAUTH2 from JSON" || ko "OAUTH2 from JSON"
grep -q 'NOT_NAMED_IN_CONFIG' "$TMP/env.txt" && ko "unnamed secret not exported" || ok "unnamed secret not exported"
grep -q 'dummy-must-not-leak' "$TMP/env.txt" && ko "unnamed value absent" || ok "unnamed value absent"
grep -q 'dummy-job-token' "$TMP/env.txt" && ko "job token not exported" || ok "job token not exported"
grep -q '^OPT_SECRETS_JSON=' "$TMP/env.txt" && ko "OPT_SECRETS_JSON unset" || ok "OPT_SECRETS_JSON unset"
grep -q '^NOT_IN_GITHUB=' "$TMP/env.txt" && ko "missing secret stays unset" || ok "missing secret stays unset"

# 2. Exact value incl. newlines.
OPT_SECRETS_JSON="$SECRETS_JSON" "$WRAP" "$TMP/app.json" bash -c 'printf "%s" "$MULTI_LINE" > "$0"' "$TMP/v.txt" >/dev/null 2>&1
printf 'line1\nline2\n' > "$TMP/want.txt"
cmp -s "$TMP/v.txt" "$TMP/want.txt" && ok "multi-line value exact" || ko "multi-line value exact"

# 3. Explicit mapping (already set env var) wins, as with the fixed list in v1.
OAUTH2_PROXY_CLIENT_SECRET=dummy-explicit OPT_SECRETS_JSON="$SECRETS_JSON" \
  "$WRAP" "$TMP/app.json" bash -c 'printf "%s" "$OAUTH2_PROXY_CLIENT_SECRET" > "$0"' "$TMP/v.txt" >/dev/null 2>&1
got="$(cat "$TMP/v.txt")"
[[ "$got" == "dummy-explicit" ]] && ok "explicit env var kept" || ko "explicit env var kept"

# 4. Output carries no values.
OPT_SECRETS_JSON="$SECRETS_JSON" "$WRAP" "$TMP/app.json" true > "$TMP/out.txt" 2>&1
grep -q 'dummy' "$TMP/out.txt" && ko "wrapper log has no values" || ok "wrapper log has no values"

# 4b. Config names that look like shell internals (key, value) still work.
jq '.secretsFromEnv = ["key", "value"]' "$TMP/app.json" > "$TMP/app-names.json"
env -u key -u value OPT_SECRETS_JSON='{"key":"dummy-k","value":"dummy-v"}' \
  "$WRAP" "$TMP/app-names.json" bash -c 'printf "%s/%s" "$key" "$value" > "$0"' "$TMP/v.txt" >/dev/null 2>&1
[[ "$(cat "$TMP/v.txt")" == "dummy-k/dummy-v" ]] && ok "names key/value exported" || ko "names key/value exported"

# 5. No JSON (caller without secrets) = command runs unchanged.
env -u OPT_SECRETS_JSON "$WRAP" "$TMP/app.json" true && ok "runs without OPT_SECRETS_JSON" || ko "runs without OPT_SECRETS_JSON"

# 6. Invalid JSON fails without echoing it.
if OPT_SECRETS_JSON='not json dummy-x' "$WRAP" "$TMP/app.json" true > "$TMP/bad.txt" 2>&1; then
  ko "invalid JSON fails"
else
  grep -q 'dummy-x' "$TMP/bad.txt" && ko "invalid JSON not echoed" || ok "invalid JSON fails, not echoed"
fi

# 7. End to end with update-secrets.sh: secrets/.env gets named secrets only, log has names only.
#    (update-secrets.sh itself rejects invalid names, so this config lists valid ones only.)
jq '.secretsFromEnv = ["AGENT_UI_HESLO", "OAUTH2_PROXY_CLIENT_SECRET", "NOT_IN_GITHUB"]' "$TMP/app.json" > "$TMP/app-e2e.json"
env -u OAUTH2_PROXY_CLIENT_SECRET OPT_SECRETS_JSON="$SECRETS_JSON" \
  "$WRAP" "$TMP/app-e2e.json" "$UPDATE" "$TMP/app-e2e.json" > "$TMP/update.log" 2>&1 \
  || { ko "update-secrets.sh runs"; grep -v dummy "$TMP/update.log" >&2 || true; }
ENVF="$TMP/stack/secrets/.env"
grep -qx 'AGENT_UI_HESLO=dummy-agent-ui' "$ENVF" && ok ".env has AGENT_UI_HESLO" || ko ".env has AGENT_UI_HESLO"
grep -q 'NOT_NAMED_IN_CONFIG\|dummy-must-not-leak\|dummy-job-token' "$ENVF" && ko ".env has no unnamed secret" || ok ".env has no unnamed secret"
grep -q '  updated AGENT_UI_HESLO' "$TMP/update.log" && ok "log names AGENT_UI_HESLO" || ko "log names AGENT_UI_HESLO"
grep -q 'dummy' "$TMP/update.log" && ko "update log has no values" || ok "update log has no values"

exit $fail
