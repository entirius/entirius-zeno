#!/usr/bin/env bash
# make e2e-accept [ACCEPT=<scenario>] — one ux-tester session walks the CMS on phone and desktop (scenario prompt
# prompts/accept/<scenario>.md, default leads-funnel; only leads-funnel seeds a review draft first) and
# writes .runner/accept/<ts>/report.md + screenshots. Plan-free: no pick_plan, no commits; books its cost only.
# Guards like the runner: STOP file, CLI pin and daily cap before any paid session; no draft = no session.
# Confinement: the profile deny rules (init.sh) are best-effort patterns; the guarantee is the scope check —
# every watched repo (repos/*/* + zeno) is snapshotted before the session, and any change after it exits 1 with
# the paths. The run dir and the role workdir live under the gitignored .runner/, so they never count; anything
# gitignored elsewhere is invisible to the check. The role runs with a minimal environment: no .env value (the
# Makefile exports all of them, AI_TOOLBOX_* included) reaches it; the CMS login travels in the prompt.
# Exit 1 when a guard trips, the report is missing or its "## Blockers" section has a list item.
set -euo pipefail
shopt -s inherit_errexit   # a failing call inside $(…) fails the caller too (setup_draft)
RUNNER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
source "$RUNNER_DIR/lib.sh"
PLANS_DIR=${PLANS_DIR:-todo/leads-platform/dev-plans} load_env
API=http://localhost:$(sed -n 's/^SERVICE_PORT=//p' "$ZENO_ROOT/.env" 2>/dev/null | tail -1 | grep . || echo 8100)
ACCEPT_DOMAIN=example-shop-5.test
ACCEPT=${ACCEPT:-leads-funnel}
ACCEPT_PROMPT=$RUNNER_DIR/prompts/accept/$ACCEPT.md
# The CRM data lives on the suite channel of the selected test package (dataset role bdd_channel); a package without
# dataset roles needs CHANNEL=<idx>. The CMS shows that channel in its CRM screens only when it was started with
# CMS_LEADS_CHANNEL=$CHANNEL (the default is the demo CRM channel): leads-* scenarios check the running container.
CHANNEL=${CHANNEL:-$(make -s --no-print-directory -C "$ZENO_ROOT" dataset-role ROLE=bdd_channel 2>/dev/null || true)}
[[ -n $CHANNEL ]] || die "no bdd_channel role in the selected test package: set CHANNEL=<channel idx>"

env_value() { # key default → value from the zeno .env (never sourced: it is not ours to execute)
  local v; v=$(sed -n "s/^$1=//p" "$ZENO_ROOT/.env" 2>/dev/null | tail -1)
  echo "${v:-$2}"
}

cms_leads_channel_check() { # → dies unless the running CMS container's VUE_APP_LEADS_CHANNEL is the walk's channel
  local container have
  container=$(env_value COMPOSE_PROJECT_NAME entirius-zeno)-cms-1
  have=$(docker inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "$container" 2>/dev/null |
    sed -n 's/^VUE_APP_LEADS_CHANNEL=//p') || true
  [[ -n $have ]] || die "no running CMS container $container: start it with: make cms-dev CMS_LEADS_CHANNEL=$CHANNEL"
  [[ $have == "$CHANNEL" ]] || die "the CMS shows the CRM of channel $have, the walk needs $CHANNEL: run: make cms-dev CMS_LEADS_CHANNEL=$CHANNEL"
}

blockers_found() { # report → 0 when the Blockers section holds at least one list item
  awk '/^## /{on = ($0 ~ /^## Blockers/)} on && /^[[:space:]]*[-*] /{found=1} END{exit !found}' "$1"
}

api_token() { # → admin JWT for the zeno service
  curl -fsS "$API/api/token/" -H 'content-type: application/json' \
    -d "$(jq -n --arg u "$(env_value ADMIN_USERNAME admin)" --arg p "$(env_value ADMIN_PASSWORD admin123)" '{username: $u, password: $p}')" | jq -r .access
}

setup_draft() { # → company name; one review_required draft on the seeded funnel company (test endpoint)
  local token company body
  token=$(api_token)
  company=$(curl -fsS -H "Authorization: Bearer $token" "$API/api/leads/v2/admin/$CHANNEL/companies/?search=$ACCEPT_DOMAIN" | jq -c '.results[0] // empty')
  [[ -n $company ]] || die "no company for $ACCEPT_DOMAIN (make seed first) — no session started"
  body=$(jq -n --argjson c "$company" --arg email "accept-$(date +%s)@$ACCEPT_DOMAIN" '{template_key: "followup",
    recipient: {email: $email, first_name: "Anna", language: "pl", legal_footer: "Administrator danych: Example Seller."},
    context: {company_name: $c.name, body: "Acceptance run draft."}, subject_ref: "leads.Company:\($c.id)", requires_review: true}')
  curl -fsS -o /dev/null -H "Authorization: Bearer $token" -H 'content-type: application/json' \
    -d "$body" "$API/api/communicator/v2/admin/$CHANNEL/test/communicate/"
  jq -r .name <<<"$company"
}

ai_studio_context() { # the package's bdd_ai_* roles (SKUs on the suite channel), resolved here so the prompt names no product
  local role
  for role in bdd_ai_drawer_sku bdd_ai_bulk_skus bdd_ai_profile_sku; do
    printf -- '- %s: %s\n' "$role" "$(make -s --no-print-directory -C "$ZENO_ROOT" dataset-role ROLE=$role 2>/dev/null || true)"
  done
}

build_accept_prompt() { # run-dir company → stdout
  cat "$RUNNER_DIR/roles/ux-tester.md"
  printf '\n'; cat "$ACCEPT_PROMPT"
  printf '\n---\n## Run context\n- Scenario: %s\n- Run directory (report + screenshots): %s\n- Zeno root: %s\n- Setup: %s\n' "$ACCEPT" "$1" "$ZENO_ROOT" "$2"
  printf -- '- Channel: %s\n' "$CHANNEL"
  if [[ $ACCEPT == ai-studio ]]; then ai_studio_context; fi
  printf -- '- CMS login: %s / %s\n' "$(env_value ADMIN_USERNAME admin)" "$(env_value ADMIN_PASSWORD admin123)"
  untrusted "URLs (make urls)" "$(make -s -C "$ZENO_ROOT" urls 2>&1)"
  # shellcheck disable=SC2016
  printf '\n### When done\nLAST action: `touch %s/.runner-done` — only after report.md is written.\n' "$(role_workdir ux-tester)"
}

guards_ok() { # the runner's pre-session checks; any trip → 1
  [[ ! -f $STOP_FILE ]] || { log "STOP file present — not starting (remove $STOP_FILE to resume)"; return 1; }
  cli_pin_ok || return 1
  daily_cap_ok || return 1
}

role_env_minimal() { # un-export everything but HOME, PATH, LANG — shell variables stay for the lib functions
  local v
  for v in $(compgen -e); do
    # shellcheck disable=SC2163  # un-exports the variable NAMED by $v
    case $v in HOME | PATH | LANG) ;; *) export -n "$v" ;; esac
  done
}

run_confined() { # run-dir → role rc; the role process sees the minimal environment only
  ( role_env_minimal; run_role_live ux-tester "$1" "$UX_CAP_USD" "" "$1/ux-tester-prompt.md" )
}

scope_changes() { # snapshot-file → 0 clean; 1 + changed lines on stdout
  local new
  new=$(comm -3 <(sort "$1") <(scope_snapshot | sort) | sed 's/^\t//')
  [[ -z $new ]] || { echo "$new"; return 1; }
}

main() {
  local dir company changes rc=0
  [[ $ACCEPT =~ ^[a-z0-9-]+$ && -f $ACCEPT_PROMPT ]] || die "unknown acceptance scenario: $ACCEPT (no $ACCEPT_PROMPT)"
  guards_ok || exit 1
  [[ $ACCEPT == leads-* ]] && cms_leads_channel_check
  dir=$STATE_DIR/accept/$(date +%Y%m%d-%H%M%S)
  mkdir -p "$dir" "$(role_workdir ux-tester)"
  if [[ $ACCEPT == leads-funnel ]]; then company=$(setup_draft); else company="none (scenario data comes from the seed)"; fi
  build_accept_prompt "$dir" "$company" > "$dir/ux-tester-prompt.md"
  scope_snapshot > "$dir/scope-base.txt"
  run_confined "$dir" || rc=$?
  record_cost ux-tester "$dir" "$UX_CAP_USD"
  if ! changes=$(scope_changes "$dir/scope-base.txt"); then
    log "out-of-scope changes during the session:"; printf '%s\n' "$changes" >&2; exit 1
  fi
  [[ -f $dir/report.md ]] || { log "no report in $dir (role rc=$rc)"; exit 1; }
  if blockers_found "$dir/report.md"; then log "blockers in $dir/report.md"; exit 1; fi
  log "accepted: $dir/report.md"
}

main "$@"
