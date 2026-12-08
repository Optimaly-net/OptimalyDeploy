# Changelog

## v1.1 — 2026-12-08

- Reusable deploy passes **every secret named in the app config `secretsFromEnv`** into `deploy.sh` (new `deploy/scripts/with-config-secrets.sh` reads `toJSON(secrets)` of the job, exports only those names, drops the rest). Callers with `secrets: inherit` no longer need the framework to declare app-specific keys (e.g. BTM `AGENT_UI_HESLO`, an environment secret of `staging`). Secrets not named in the config never reach `secrets/.env` and are not exported to `deploy.sh`, with one v1 exception: the explicit mapping (MISTRAL_API_KEY, SMTP_PASSWORD, LINKUP_API_KEY, OAUTH2_PROXY_*) stays in the env of `deploy.sh` as before and wins when set. Logs carry names only. The step `exec`s the wrapper, so no process keeps the full secrets JSON in its environment during the deploy; the app config path goes through `env:`, not into the script text.
- `framework_ref` default is `v1.1` (the workflow needs the new script); the workflow fails early with a clear message for an older ref.
- CI runs `tests/with-config-secrets.test.sh`.
- Tag `v1` is unchanged; move callers to `@v1.1` one by one.

## v1 follow-ups (in tag v1)

- Declare `LINKUP_API_KEY` in reusable deploy `workflow_call` secrets and pass it into `deploy.sh` env (Patriot Linkup web search). Callers that pass undeclared secrets were failing with Actions `startup_failure`.
- `build-images.sh` now injects `GIT_VERSION` / app `versionVar` / `GIT_COMMIT_HASH` from `version.json` + git SHA so Docker builds bake a real version (not Dockerfile default `dev`).

## v1.0.0 — 2026-07-06

Initial public release — extracted from battle-tested Patriot production deploy.

- Config-driven deploy framework (`deploy/scripts/`)
- Reusable GitHub Actions workflow (tests on ubuntu-latest, deploy on self-hosted)
- `normalize-secrets.sh` — ASP.NET `__` env var mapping
- Health check via `docker exec` with retries
- `deploy-compose.sh` — force recreate, required secret validation
- Self-hosted runner installer (org + repo level)
- JSON Schema, examples (Patriot, SLP), gotchas doc
