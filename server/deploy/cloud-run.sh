#!/usr/bin/env bash
# Deploys the MealPal API to Cloud Run. Run from the repo's server/ folder.
#   PROJECT=<gcp project id> deploy/cloud-run.sh setup    # once: APIs, service account, secrets access
#   PROJECT=<gcp project id> deploy/cloud-run.sh deploy   # every release
# Secrets are created by hand first, so no key passes through this script:
#   gcloud secrets create anthropic-api-key --data-file=-   (paste the key, then Ctrl-D)
#   openssl rand -base64 32 | tr -d '\n' | gcloud secrets create mealpal-app-key --data-file=-
# The database and the price runs are optional. Each secret is wired in once it exists (README.md, Prices
# and Accounts); run setup again after creating one:
#   mealpal-db-url          the database's JDBC URL: prices, and saved weeks
#   anthropic-webhook-key   the Console webhook's signing key
# ACCOUNTS_ISSUER=https://<project ref>.supabase.co/auth/v1 on deploy turns accounts on; they need the database.
# Later releases keep it from the running service; ACCOUNTS_ISSUER=off turns accounts off.
set -euo pipefail

: "${PROJECT:?set PROJECT to the Google Cloud project id}"
REGION="${REGION:-asia-southeast1}"
SERVICE="${SERVICE:-mealpal-api}"
SA="mealpal-api@${PROJECT}.iam.gserviceaccount.com"
LOCK="anthropic/claude-lock.json"

# Listed once and up front, so a failed lookup stops the script instead of reading as "no such secret"
# and quietly deploying without the database.
SECRETS=""
list_secrets() { SECRETS=$(gcloud secrets list --project "$PROJECT" --format 'value(name.basename())'); }
has_secret() { grep -qx "$1" <<<"$SECRETS"; }

# The issuer the running service has, or nothing: a deploy replaces every variable, so what is not passed
# again is gone. Listed first for the same reason as the secrets: describe fails alike for "no such
# service" and for no connection.
live_issuer() {
  local found service
  found=$(gcloud run services list --project "$PROJECT" --region "$REGION" --format 'value(metadata.name)')
  grep -qx "$SERVICE" <<<"$found" || return 0
  service=$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" --format json)
  jq -r '.spec.template.spec.containers[0].env[]?
    | select(.name == "MEALPAL_ACCOUNTS_ISSUER") | .value // empty' <<<"$service"
}

case "${1:-}" in
  setup)
    gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
      artifactregistry.googleapis.com secretmanager.googleapis.com --project "$PROJECT"
    gcloud iam service-accounts describe "$SA" --project "$PROJECT" >/dev/null 2>&1 ||
      gcloud iam service-accounts create mealpal-api --project "$PROJECT" \
        --display-name "MealPal API (Cloud Run)"
    # The service reads only its own secrets; nothing else in the project.
    list_secrets
    wanted=(anthropic-api-key mealpal-app-key)
    for optional in mealpal-db-url anthropic-webhook-key; do
      if has_secret "$optional"; then wanted+=("$optional"); fi
    done
    for secret in "${wanted[@]}"; do
      gcloud secrets add-iam-policy-binding "$secret" --project "$PROJECT" \
        --member "serviceAccount:${SA}" --role roles/secretmanager.secretAccessor >/dev/null
    done
    echo "setup done for ${PROJECT}"
    ;;
  deploy)
    planner=$(jq -r '.resources["./agents/meal-planner.md"].id' "$LOCK")
    environment=$(jq -r '.resources["./environments/planner.yaml"].id' "$LOCK")
    vars="MEALPAL_AGENT_PLANNER_ID=${planner},MEALPAL_AGENT_ENVIRONMENT_ID=${environment}"
    secrets="ANTHROPIC_API_KEY=anthropic-api-key:latest,MEALPAL_API_APP_KEY=mealpal-app-key:latest"
    list_secrets
    if has_secret mealpal-db-url; then
      secrets+=",MEALPAL_DATABASE_URL=mealpal-db-url:latest"
    else
      echo "no mealpal-db-url secret: plans will use the meal bank's estimated prices" >&2
    fi
    issuer="${ACCOUNTS_ISSUER:-}"
    if [ -z "$issuer" ]; then issuer=$(set -e; live_issuer); fi
    if [ -n "$issuer" ] && [ "$issuer" != off ]; then
      vars+=",MEALPAL_ACCOUNTS_ISSUER=${issuer}"
    else
      echo "accounts are off: nobody will be able to sign in" >&2
    fi
    if has_secret anthropic-webhook-key; then
      store=$(jq -er '.resources["./memory_stores/price-book.yaml"].id' "$LOCK") || {
        echo "$LOCK has no price book memory store; run ant apply for the price checker first" >&2
        exit 1
      }
      vars+=",MEALPAL_PRICES_MEMORY_STORE_ID=${store}"
      secrets+=",MEALPAL_PRICES_WEBHOOK_KEY=anthropic-webhook-key:latest"
    else
      echo "no anthropic-webhook-key secret: finished price runs will not be collected" >&2
    fi
    # Scale to zero; at most two instances, which also caps how fast anyone can spend.
    gcloud run deploy "$SERVICE" --project "$PROJECT" --region "$REGION" --source . \
      --service-account "$SA" --allow-unauthenticated \
      --cpu 1 --memory 512Mi --min-instances 0 --max-instances 2 \
      --set-env-vars "$vars" --set-secrets "$secrets"
    ;;
  *)
    echo "usage: PROJECT=<id> $0 setup|deploy" >&2
    exit 2
    ;;
esac
