#!/usr/bin/env bash
# Manual Codemagic entry point: build the exercise drawings (Free Exercise DB,
# pinned commit) and upload them to the public `exercise-images` bucket.
# Needs the bucket migration to be deployed first (supabase-database job).
# The service key is fetched with the protected access token for this one run;
# it is never stored, echoed or passed to Flutter.
set -euo pipefail
set +x

fail() { printf 'Supabase storage upload blocked: %s\n' "$1" >&2; exit 1; }
require() { [[ -n "${!1:-}" ]] || fail "missing required setting $1"; }
py="${NS_PYTHON:-python3}"

[[ "$#" == 0 ]] || fail "no arguments expected"
[[ "${CM_TRIGGER_SOURCE:-}" == "api" ]] || fail "must be started manually in Codemagic"
[[ "${CM_BRANCH:-}" == "main" ]] || fail "main branch required"
require CM_BUILD_STARTED_BY
case "${NS_SUPABASE_ACTION:-}" in
  preview|deploy) ;;
  *) fail "invalid action (preview or deploy)" ;;
esac
for setting in SUPABASE_ACCESS_TOKEN SUPABASE_PROJECT_ID NS_FEDB_SHA; do
  require "$setting"
done
[[ "$SUPABASE_PROJECT_ID" =~ ^[a-z0-9]{20}$ ]] || fail "malformed Supabase project ref"
[[ "$NS_FEDB_SHA" =~ ^[0-9a-f]{40}$ ]] || fail "dataset commit must be a full 40-character SHA"

if [[ "$NS_SUPABASE_ACTION" == "deploy" ]]; then
  require NS_SUPABASE_CONFIRM_PROJECT_ID
  [[ "$NS_SUPABASE_CONFIRM_PROJECT_ID" == "$SUPABASE_PROJECT_ID" ]] ||
    fail "deployment project confirmation does not match protected credentials"
  require NS_SUPABASE_CONFIRM_COMMIT_SHA
  [[ "$NS_SUPABASE_CONFIRM_COMMIT_SHA" =~ ^[0-9a-f]{40}$ ]] ||
    fail "reviewed commit confirmation must be a full 40-character SHA"
  current_sha="$(git rev-parse HEAD)" || fail "could not read checked-out commit"
  [[ "$NS_SUPABASE_CONFIRM_COMMIT_SHA" == "$current_sha" ]] ||
    fail "reviewed commit SHA does not match checked-out HEAD"
fi
[[ -f catalog/images/mapping.json ]] || fail "must run from repository root"

"$py" -m pip install --quiet "Pillow==13.0.0"
out="$(mktemp -d)"
"$py" scripts/exercise_images_build.py build --fedb-sha "$NS_FEDB_SHA" --out "$out"

if [[ "$NS_SUPABASE_ACTION" == "deploy" ]]; then
  keys="$(npx --yes supabase@2.81.3 projects api-keys --project-ref "$SUPABASE_PROJECT_ID" -o json)" ||
    fail "could not read project keys"
  SUPABASE_SERVICE_ROLE_KEY="$(printf '%s' "$keys" | "$py" -c \
    'import json,sys; print(next(k["api_key"] for k in json.load(sys.stdin) if k["name"]=="service_role"))')" ||
    fail "service key not found"
  export SUPABASE_SERVICE_ROLE_KEY
  export SUPABASE_URL="https://${SUPABASE_PROJECT_ID}.supabase.co"
  "$py" scripts/exercise_images_build.py upload --dir "$out"
  echo "Exercise images uploaded; open one object URL to verify the public bucket."
else
  echo "Storage preview complete; images built but nothing uploaded."
fi
