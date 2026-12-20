.PHONY: scale-catalog search-bench dataset-role resume hotfix-agent hotfix-once hotfix-status hotfix-stop cms-dev-s2 setup mail mail-look mail-check toolbox-check e2e-funnel e2e-accept lookup-eval runner-init runner-once runner-loop runner-status runner-stop runner-test runner-dry help init clone clone-repos clone-tests clone-docs refresh-repos build up up-infra dev link embed module-test down logs status shell health urls migrate test smoke seed bdd e2e pwa cms cms-dev frontends docs docs-alt docs-screens www check clean stranger-run schema schema-settings schema-admin schema-storefront schema-check recipe-check recipe-probe pr-inventory
.DEFAULT_GOAL := help

-include .env
export

COMPOSE = docker compose
COMPOSE_DEV = $(COMPOSE) -f docker-compose.yml -f docker-compose.dev.yml
PROFILES = --profile infra --profile service
# pwa/cms are opt-in (started by their own targets), but teardown and introspection
# must always see the whole stack — otherwise frontends outlive `down`/`clean`.
ALL_PROFILES = $(PROFILES) --profile pwa --profile cms --profile cms-s2 --profile docs --profile www --profile embed --profile mail
# Embedding service: EMBED_GPU=1 layers the CUDA + GPU (CDI) override on the dev compose.
# Auto-detected from the CDI spec; .env or the command line override it.
EMBED_GPU ?= $(shell test -f /etc/cdi/nvidia.yaml && echo 1 || echo 0)
EMBED_COMPOSE = $(COMPOSE_DEV) $(if $(filter 1,$(EMBED_GPU)),-f docker-compose.gpu.yml)
SERVICE ?= entirius-service-volkanos
TESTS_PATH ?= ./repos/tests
# Directory under TESTS_PATH: the package the targets run and the containers mount (a changed value needs `make dev`).
TEST_PACKAGE ?= entirius-test-package-1
# Layers of the package a seed loads; DEMO_ONLY=1 leaves the BDD overlay out (the BDD suite needs both layers).
ifeq ($(DEMO_ONLY),1)
PACKAGE_LAYERS ?= demo
else
PACKAGE_LAYERS ?= demo,test-overlay
endif
DOCS_PATH ?= ./repos/docs
# Git URLs of the private docs portal and marketing site repos: set in .env (see .env.example), no default.
DOCS_REPO ?=
WWW_PATH ?= ./repos/www
WWW_BRANCH ?= master
WWW_REPO ?=
ZENO_PORT_OFFSET ?= 1000

# $(call NEED_URL,VAR,clone-dir): stop with one line when the clone is missing and the URL variable VAR is empty.
define NEED_URL
test -d $(2)/.git || [ -n "$($(1))" ] || { echo "ERROR: $(1) is not set - put the repo URL in .env (see .env.example)"; exit 1; }
endef

help:  ## List targets
	@grep -E '^[a-z0-9-]+:.*##' $(firstword $(MAKEFILE_LIST)) | awk -F':.*##' '{printf "  %-12s %s\n", $$1, $$2}'

# ZENO_STACK=<suffix> (in a separate checkout): the .env of an isolated second stack — own project name,
# every host port shifted by ZENO_PORT_OFFSET. Written through a temp file: a failed generation leaves no .env.
# RECIPE=<name> is written into a newly created .env (an unknown recipe creates none); an existing .env keeps its own.
init:  ## Create .env from template + repos/ layout (RECIPE=<name>; ZENO_STACK=s2 [ZENO_PORT_OFFSET=1000] = an isolated second stack)
	@test -f .env || { RECIPE="$(RECIPE)" sh recipes/resolve.sh apps >/dev/null || exit 1; \
	if [ -n "$(ZENO_STACK)" ]; then \
		sh scripts/isolated-env.sh "$(ZENO_STACK)" "$(ZENO_PORT_OFFSET)" > .env.tmp || { rm -f .env.tmp; exit 1; }; \
		mv .env.tmp .env && echo "Created .env for the isolated stack entirius-zeno-$(ZENO_STACK) (ports +$(ZENO_PORT_OFFSET))"; \
	else cp .env.example .env && echo "Created .env from .env.example"; fi || exit 1; \
	if [ -n "$(RECIPE)" ]; then echo "RECIPE=$(RECIPE)" >> .env; fi; }
	@mkdir -p repos/py repos/django repos/services repos/tests repos/pwa repos/docs repos/www

setup:  ## One command to a seeded baked stack: build, up, mail, frontends, toolbox check, seed (DEV=1 [REFS=… SETUP_DRY=1] EMBED=1 SEED=0)
	@command -v python3 >/dev/null 2>&1 || { echo "make setup needs python3 (see README § Requirements)"; exit 1; }
	@python3 scripts/setup.py

clone:  ## Clone the service under test into repos/services/ (dev mode prerequisite)
	@test -d repos/services/$(SERVICE)/.git || \
		git clone https://github.com/entirius/$(SERVICE).git repos/services/$(SERVICE)

clone-repos:  ## Clone ALL entirius repos into repos/ groups at master (CLONE_REF=lock: modules at the service uv.lock versions; CLONE_REF=develop|<ref>)
	@sh scripts/clone-repos.sh $(SERVICE)

clone-tests:  ## Clone the selected test package (TEST_PACKAGE; data + BDD) into repos/tests/
	@test -d $(TESTS_PATH)/$(TEST_PACKAGE)/.git || \
		git clone https://github.com/entirius/$(TEST_PACKAGE).git $(TESTS_PATH)/$(TEST_PACKAGE)

refresh-repos:  ## Update existing repos/ clones: service to SERVICE_BRANCH, modules to uv.lock tags
	@sh scripts/refresh-repos.sh $(SERVICE)

# Compose builds a missing image implicitly — without the REF build arg, so with no
# cache busting on HEAD change. Require an explicit `make build` instead.
define REQUIRE_IMAGE
docker image inspect $${COMPOSE_PROJECT_NAME:-entirius-zeno}-service >/dev/null 2>&1 || \
{ echo "service image not built yet - run 'make build' first"; exit 1; }
endef

# Resolves the remote branch or tag SHA into $$ref — passed as a build arg so the clone
# layer cache busts exactly on HEAD change. Tags come second (a branch wins a name clash)
# and annotated tags are peeled to the commit (`^{}`). Empty means repo or ref does not
# exist: fail here instead of misleadingly deep inside `git clone` in the Dockerfile.
define REF
ref=$$(GIT_TERMINAL_PROMPT=0 git ls-remote https://github.com/entirius/$(1).git refs/heads/$(2) 2>/dev/null | cut -f1); \
[ -n "$$ref" ] || ref=$$(GIT_TERMINAL_PROMPT=0 git ls-remote https://github.com/entirius/$(1).git "refs/tags/$(2)^{}" refs/tags/$(2) 2>/dev/null | tail -1 | cut -f1); \
[ -n "$$ref" ] || { echo "cannot resolve entirius/$(1)@$(2) - missing repo, branch/tag, or not public?"; exit 1; }
endef

build:  ## Build the service image (clones SERVICE@SERVICE_BRANCH from GitHub; BUILD_ARGS="--no-cache --pull" for a cold build)
	@$(call REF,$(SERVICE),$${SERVICE_BRANCH:-master}); \
	SERVICE_REF=$$ref $(COMPOSE) $(PROFILES) build $(BUILD_ARGS)

up:  ## Start infra + service (code baked into the image)
	@$(call REQUIRE_IMAGE)
	$(COMPOSE) $(PROFILES) up -d
	@$(MAKE) --no-print-directory urls

docs-alt:  ## Start a second docs portal from a feature branch: make docs-alt DOCS_ALT_BRANCH=<branch>
	@test -n "$(DOCS_ALT_BRANCH)" || { echo "ERROR: DOCS_ALT_BRANCH is required (e.g. make docs-alt DOCS_ALT_BRANCH=rafaldev)"; exit 1; }
	@$(call NEED_URL,DOCS_REPO,$(DOCS_PATH)/entirius-docs-$(DOCS_ALT_BRANCH))
	@test -d $(DOCS_PATH)/entirius-docs-$(DOCS_ALT_BRANCH)/.git || \
		git clone -b $(DOCS_ALT_BRANCH) $(DOCS_REPO) $(DOCS_PATH)/entirius-docs-$(DOCS_ALT_BRANCH)
	@DOCS_ALT_BRANCH=$(DOCS_ALT_BRANCH) $(COMPOSE) $(PROFILES) --profile docs up -d --build docs-alt
	@$(MAKE) --no-print-directory urls

www:  ## Start the marketing site (Next.js, hot reload) from repos/www/entirius-react-www-$(WWW_BRANCH)
	@$(call NEED_URL,WWW_REPO,$(WWW_PATH)/entirius-react-www-$(WWW_BRANCH))
	@test -d $(WWW_PATH)/entirius-react-www-$(WWW_BRANCH)/.git || \
		git clone -b $(WWW_BRANCH) $(WWW_REPO) $(WWW_PATH)/entirius-react-www-$(WWW_BRANCH)
	@WWW_BRANCH=$(WWW_BRANCH) $(COMPOSE) $(PROFILES) --profile www up -d --build www
	@$(MAKE) --no-print-directory urls

up-infra:  ## Start infra only (postgres, redis, rabbitmq)
	$(COMPOSE) --profile infra up -d
	@$(MAKE) --no-print-directory urls

dev:  ## Start with repos/ mounted for hot reload (run `make clone` first)
	@test -f repos/services/$(SERVICE)/pyproject.toml || \
		{ echo "repos/services/$(SERVICE) is empty - run 'make clone' first"; exit 1; }
	@$(call REQUIRE_IMAGE)
	$(COMPOSE_DEV) $(PROFILES) up -d
# `up` without the embed profile would leave an already-running embed orphaned/stopped on
# the next recreate — keep it in the stack when it is up (the lookup module needs it).
	@docker ps --format '{{.Names}}' | grep -q -- '-embed-1$$' && $(MAKE) --no-print-directory embed >/dev/null || true
# Best-effort: right after start the venv may still be syncing, so the dashboard can
# report stale provenance — rerun `make dashboard` once the stack settles.
	@python3 scripts/dashboard.py 2>/dev/null || true
	@$(MAKE) --no-print-directory urls

# After a Docker restart `make dev` alone leaves the CMS dev server and the mail sandbox down. The storefront is
# started from its existing container (no rebuild); the toolbox runs outside zeno, so it is only checked.
resume:  ## Back to the state after `make setup DEV=1` after a Docker restart: dev, mail, cms-dev, storefront, embed if it existed, toolbox check
	@$(MAKE) --no-print-directory dev
	@$(MAKE) --no-print-directory mail
	@$(MAKE) --no-print-directory cms-dev
	@if [ -z "$$($(COMPOSE_DEV) $(PROFILES) --profile pwa ps -aq pwa)" ]; then \
		echo "storefront: no container (make pwa builds it; a recipe without django_matrix has none)"; \
	elif $(COMPOSE_DEV) $(PROFILES) --profile pwa start pwa >/dev/null; then echo "storefront started"; \
	else echo "storefront: failed to start (docker compose logs pwa)"; fi
	@if [ -n "$$($(EMBED_COMPOSE) $(PROFILES) --profile embed ps -aq embed)" ]; then $(MAKE) --no-print-directory embed; fi
	@$(MAKE) --no-print-directory toolbox-check || { \
		echo "toolbox not answering: start it in its own repo (runserver 0.0.0.0:8300, the fake models),"; \
		echo "then 'make toolbox-check' — or set AI_TOOLBOX_ENABLED=0 in .env and run 'make dev'"; }
	@$(MAKE) --no-print-directory health

link:  ## Re-link mounted module repos in service AND workers without restarting (dev mode)
	@for svc in service worker worker-bulk; do \
		echo "== $$svc =="; \
		$(COMPOSE) exec $$svc sh -c '\
			for dir in /entirius/py/*/ /entirius/django/*/; do \
				[ -f "$$dir/pyproject.toml" ] || continue; \
				uv pip install --no-deps -e "$$dir"; \
			done' || echo "$$svc is not running - skipped"; \
	done
	@echo "NOTE: celery does not autoreload — restart worker and worker-bulk to pick up task-code changes"

embed:  ## Start the embedding service (profile embed; EMBED_GPU=0 for CPU) — first start downloads the model
	@$(EMBED_COMPOSE) $(PROFILES) --profile embed up -d embed
	@$(MAKE) --no-print-directory urls

# A PIM channel shaped like a large production catalogue, and the timing of the CMS product search on it. Both
# scripts live in the test package (devtools/) and run in the service container: in dev mode the mounted PIM clone.
PERF_ENV = $(foreach v,$(filter SCALE_% BENCH_%,$(.VARIABLES)),-e $(v)=$($(v)))

scale-catalog:  ## Build the scale channel `sloik-scale` (8000 products, 14 languages, ~1.7 GB text; SCALE_PRODUCTS=…, SCALE_RESET=1, SCALE_PRODUCTS=0 SCALE_RESET=1 = remove)
	@$(COMPOSE) $(PROFILES) exec -T $(PERF_ENV) service python manage.py shell \
		< $(TESTS_PATH)/$(TEST_PACKAGE)/devtools/scale_catalog.py

search-bench:  ## Time the admin product search on the scale channel (BENCH_TERMS=a,b, BENCH_RUNS=2, BENCH_EXPLAIN=0)
	@$(COMPOSE) $(PROFILES) exec -T $(PERF_ENV) service python manage.py shell \
		< $(TESTS_PATH)/$(TEST_PACKAGE)/devtools/search_bench.py

# Runs the module's own suite with the service venv (dev mode: repos/django/ is mounted at
# /entirius/django). -p no:cacheprovider: container is root, the repo is a bind mount.
lookup-eval:  ## Measure lookup precision/recall on the labelled pairs of the test package (fresh `make seed` first)
	@$(COMPOSE) $(PROFILES) exec -T service python manage.py lookup_eval \
		--pairs /entirius/test-package/fixtures/lookup/labelled_pairs.csv $(LOOKUP_EVAL_ARGS)

module-test:  ## Run a mounted module's tests in the service container: make module-test MODULE=entirius-django-x
	@echo "$(MODULE)" | grep -Eq '^[A-Za-z0-9._-]+$$' || { echo "ERROR: MODULE is required (e.g. make module-test MODULE=entirius-django-lookup)"; exit 1; }
	@$(COMPOSE) exec service sh -c 'test -d "/entirius/django/$$1" || { echo "/entirius/django/$$1 not mounted - clone it under repos/django/ and run make dev"; exit 1; }; cd "/entirius/django/$$1" && { ! grep -q "^test *=" pyproject.toml || uv pip install -q --python "$$(command -v python)" -e ".[test]"; } && python -m pytest tests -q -p no:cacheprovider' _ '$(MODULE)'

# Public OpenAPI specs from the running service. The container never mounts this checkout, so the YAML comes over
# stdout; spectacular warnings go to the .log next to it. A failed run leaves the previous spec in place.
SCHEMA_OUT = build/openapi
SCHEMA_DOCS ?= $(DOCS_PATH)/entirius-docs/public/openapi
SCHEMA_RUN = $(COMPOSE) $(PROFILES) exec -T service python manage.py spectacular --skip-checks --custom-settings

# The dev entrypoint's copy of docker/settings_local.py, repeated here; an unchanged file is not written, and a
# container without the recipes mount (created before it existed) keeps its settings until `make dev` recreates it.
schema-settings:
	@mkdir -p $(SCHEMA_OUT)
	@$(COMPOSE) $(PROFILES) exec -T service sh -c 'cat > /tmp/settings_local.py && { [ ! -d /entirius/recipes ] || cmp -s /tmp/settings_local.py main/settings_local.py || cp /tmp/settings_local.py main/settings_local.py; }' < docker/settings_local.py

schema-admin: schema-settings  ## Admin OpenAPI spec into build/openapi/
	@$(SCHEMA_RUN) main.settings_local.SCHEMA_ADMIN > $(SCHEMA_OUT)/volkanos-api-admin.yaml.tmp 2> $(SCHEMA_OUT)/volkanos-api-admin.log
	@mv $(SCHEMA_OUT)/volkanos-api-admin.yaml.tmp $(SCHEMA_OUT)/volkanos-api-admin.yaml

schema-storefront: schema-settings  ## Storefront OpenAPI spec into build/openapi/
	@$(SCHEMA_RUN) main.settings_local.SCHEMA_STOREFRONT > $(SCHEMA_OUT)/volkanos-api-storefront.yaml.tmp 2> $(SCHEMA_OUT)/volkanos-api-storefront.log
	@mv $(SCHEMA_OUT)/volkanos-api-storefront.yaml.tmp $(SCHEMA_OUT)/volkanos-api-storefront.yaml

schema: schema-admin schema-storefront  ## Public OpenAPI specs (admin / storefront, v2 only, tag groups) from the running service
	@echo "$(SCHEMA_OUT)/volkanos-api-admin.yaml"
	@echo "$(SCHEMA_OUT)/volkanos-api-storefront.yaml"

schema-check: schema  ## Regenerate the specs and diff them against the docs clone (SCHEMA_DOCS); exit 1 on drift or a version other than platform.json
	@bash scripts/schema-check.sh $(SCHEMA_DOCS)

pr-inventory:  ## PR review inventory: clones, open PRs of the entirius org, public docs drift (SYNC=1 = clones to develop first)
	@python3 scripts/pr-review/inventory.py $(if $(filter 1,$(SYNC)),--sync)

down:  ## Stop everything
	$(COMPOSE_DEV) $(ALL_PROFILES) down

logs:  ## Tail logs
	$(COMPOSE) $(ALL_PROFILES) logs -f

status:  ## Container status
	$(COMPOSE) $(ALL_PROFILES) ps

shell:  ## Shell into the service container
	$(COMPOSE) exec service bash

# Ports read from the live containers (docker compose port), not from .env — never lies.
urls:  ## URLs and ports of running services
	@up=0; \
	p=$$($(COMPOSE) port service 8000 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  service      http://localhost:$$p  (Swagger UI: /api/schema/swagger-ui/)"; up=1; }; \
	p=$$($(COMPOSE) port dashboard 8080 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  zeno suite   http://localhost:$$p  (dashboard)"; up=1; }; \
	p=$$($(COMPOSE) --profile pwa port pwa 3000 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  storefront   http://localhost:$$p"; up=1; }; \
	p=$$($(COMPOSE) --profile cms port cms 8080 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  cms          http://localhost:$$p  (admin / admin123)"; up=1; }; \
	p=$$($(COMPOSE) --profile docs port docs 4321 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  docs         http://localhost:$$p"; up=1; }; \
	p=$$($(COMPOSE) --profile docs port docs-alt 4321 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  docs-alt     http://localhost:$$p  (branch: $${DOCS_ALT_BRANCH:-?})"; up=1; }; \
	p=$$($(COMPOSE) --profile www port www 3000 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  www          http://localhost:$$p  (branch: $(WWW_BRANCH))"; up=1; }; \
	p=$$($(COMPOSE) --profile embed port embed 7997 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  embed        http://localhost:$$p  (embeddings; /docs, /models)"; up=1; }; \
	p=$$($(COMPOSE) port greenmail 8080 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  greenmail    http://localhost:$$p  (REST; SMTP $$($(COMPOSE) port greenmail 3025 | cut -d: -f2), IMAP $$($(COMPOSE) port greenmail 3143 | cut -d: -f2); sandbox/sandbox)"; up=1; }; \
	p=$$($(COMPOSE) --profile mail port mailpit 8025 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  mailpit      http://localhost:$$p  (viewer + HTML check; make mail-look copies GreenMail in, SMTP $$($(COMPOSE) --profile mail port mailpit 1025 | cut -d: -f2))"; up=1; }; \
	p=$$($(COMPOSE) port db 5432 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  postgres     localhost:$$p  ($${POSTGRES_USER:-entirius}/$${POSTGRES_PASSWORD:-entirius-dev}, db: $${POSTGRES_DB:-entirius})"; up=1; }; \
	p=$$($(COMPOSE) port redis 6379 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  redis        localhost:$$p"; up=1; }; \
	p=$$($(COMPOSE) port rabbitmq 5672 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  rabbitmq     amqp://localhost:$$p"; up=1; }; \
	p=$$($(COMPOSE) port rabbitmq 15672 2>/dev/null | cut -d: -f2); \
	[ -n "$$p" ] && { echo "  rabbitmq-ui  http://localhost:$$p  ($${RABBITMQ_DEFAULT_USER:-guest}/$${RABBITMQ_DEFAULT_PASS:-guest})"; up=1; }; \
	[ "$$up" = "1" ] || echo "  (nothing running — make up)"

health:  ## Verify infra healthchecks + service HTTP
	@fail=0; \
	for svc in db redis rabbitmq; do \
		s=$$(docker inspect --format='{{.State.Health.Status}}' $${COMPOSE_PROJECT_NAME:-entirius-zeno}-$$svc-1 2>/dev/null); \
		if [ "$$s" = "healthy" ]; then echo "  $$svc: healthy"; else echo "  $$svc: $${s:-not running}"; fail=1; fi; \
	done; \
	code=$$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:$${SERVICE_PORT:-8100}/api/schema/ 2>/dev/null); \
	if [ "$$code" -ge 200 ] && [ "$$code" -lt 400 ] 2>/dev/null; then echo "  service: HTTP $$code"; \
	else echo "  service: FAIL (HTTP $$code)"; fail=1; fi; \
	if [ $$fail -eq 0 ]; then echo "All services OK"; else echo "Some services unhealthy"; exit 1; fi

migrate:  ## Apply service migrations
	$(COMPOSE) exec service python manage.py migrate

# -p no:cacheprovider: container runs as root — a cache dir would land root-owned
# on the bind-mounted repo in dev mode
test:  ## Migration drift check + service test suite (against postgres)
	$(COMPOSE) exec service python manage.py makemigrations --check --dry-run
	$(COMPOSE) exec service pytest -x -q -p no:cacheprovider

smoke:  ## Boot proof: migrations, system check, admin + API over HTTP, session login
	@$(MAKE) --no-print-directory health
	@sh scripts/smoke.sh

PWA_LOCAL_CLONE = repos/pwa/entirius-pwa-storefront
pwa:  ## Start the storefront (build from GitHub on first run; PWA_SRC=local = the commits of repos/pwa/entirius-pwa-storefront)
	@if [ "$${PWA_SRC:-github}" = local ]; then \
		ref=$$(git -C $(PWA_LOCAL_CLONE) rev-parse --verify "$${PWA_BRANCH:-develop}^{commit}") || exit 1; \
		export PWA_LOCAL_GIT=$(PWA_LOCAL_CLONE)/.git; \
	else $(call REF,entirius-pwa-storefront,$${PWA_BRANCH:-develop}); fi; \
	export PWA_REF=$$ref; $(COMPOSE) $(PROFILES) --profile pwa build $(BUILD_ARGS) pwa && \
	$(COMPOSE) $(PROFILES) --profile pwa up -d pwa
	@$(MAKE) --no-print-directory urls

cms:  ## Start the admin CMS (build from GitHub on first run)
	@$(call REF,entirius-pwa-cms,$${CMS_BRANCH:-develop}); \
	export CMS_REF=$$ref; $(COMPOSE) $(PROFILES) --profile cms build $(BUILD_ARGS) cms && \
	$(COMPOSE) $(PROFILES) --profile cms up -d cms
	@$(MAKE) --no-print-directory urls

cms-dev:  ## Start the admin CMS from repos/pwa/entirius-pwa-cms (hot reload)
	@test -d repos/pwa/entirius-pwa-cms/.git || \
		{ echo "ERROR: repos/pwa/entirius-pwa-cms not cloned — run:"; \
		  echo "  git clone https://github.com/entirius/entirius-pwa-cms.git repos/pwa/entirius-pwa-cms"; exit 1; }
	@$(MAKE) --no-print-directory cms COMPOSE="$(COMPOSE_DEV)"

cms-dev-s2:  ## Second CMS dev server on :8181 from the worktree repos/pwa/entirius-pwa-cms-s2 (dev-runner stream 2)
	@test -e repos/pwa/entirius-pwa-cms-s2/.git || \
		{ echo "ERROR: no worktree — run:"; \
		  echo "  git -C repos/pwa/entirius-pwa-cms worktree add -b <branch>-s2 ../entirius-pwa-cms-s2 <branch>"; exit 1; }
	@$(COMPOSE_DEV) $(PROFILES) --profile cms-s2 up -d cms-s2
	@$(MAKE) --no-print-directory urls

frontends: pwa cms  ## Start both frontends

DOCS_SCREENS_REPO ?= $(DOCS_PATH)/entirius-docs
DOCS_SCREENS_OUT ?= $(DOCS_SCREENS_REPO)/src/assets/screens
docs-screens:  ## CMS screenshots for the docs how-tos (GUIDE=<name>; DOCS_SCREENS_REPO=<docs checkout>; needs make cms-dev)
	@test -d repos/pwa/entirius-pwa-cms/tests/docs || \
		{ echo "ERROR: repos/pwa/entirius-pwa-cms/tests/docs is missing — the CMS clone has no docs capture project"; exit 1; }
	@curl -fsS --max-time 5 -o /dev/null http://localhost:$${CMS_PORT:-8180}/ || \
		{ echo "ERROR: the CMS does not answer on :$${CMS_PORT:-8180} — run: make cms-dev"; exit 1; }
	@mkdir -p "$(DOCS_SCREENS_OUT)"
	@cd repos/pwa/entirius-pwa-cms && \
	DOCS_SCREENS_OUT="$(abspath $(DOCS_SCREENS_OUT))" \
	CMS_BASE_URL=http://localhost:$${CMS_PORT:-8180} \
	CMS_API_URL=http://localhost:$${SERVICE_PORT:-8100} \
	npx playwright test -c tests/docs/playwright.docs.config.js \
		$(if $(GUIDE),tests/docs/guides/$(GUIDE).spec.js,--grep-invert @self-test)

clone-docs:  ## Clone the documentation portal (private repo, DOCS_REPO from .env) into repos/docs/
	@$(call NEED_URL,DOCS_REPO,$(DOCS_PATH)/entirius-docs)
	@test -d $(DOCS_PATH)/entirius-docs/.git || git clone $(DOCS_REPO) $(DOCS_PATH)/entirius-docs

docs: clone-docs  ## Start the docs portal from repos/docs/entirius-docs (hot reload)
	@$(COMPOSE) $(PROFILES) --profile docs up -d --build docs
	@$(MAKE) --no-print-directory urls

dashboard:  ## Regenerate the Zeno Suite dashboard from the live stack
	@python3 scripts/dashboard.py

seed:  ## Seed the service with the selected test package (fixtures + full import pipeline; DEMO_ONLY=1, PACKAGE_LAYERS=…, SIMULATE=1)
	@CONTAINER=$$($(COMPOSE) $(PROFILES) ps -q service) \
	DB_CONTAINER=$$($(COMPOSE) $(PROFILES) ps -q db) \
	SVC_DIR=/entirius/services/$(SERVICE) \
	DB_USER=$${POSTGRES_USER:-entirius} \
	DB_NAME=$${POSTGRES_DB:-entirius} \
	GREENMAIL_API_URL=http://localhost:$${GREENMAIL_API_PORT:-8380} \
	SEED_PROFILE=$$(cat recipes/$${RECIPE:-shop}/seed-profile) \
	PACKAGE_LAYERS=$(PACKAGE_LAYERS) \
	$(if $(SIMULATE),SIMULATE=$(SIMULATE)) \
	bash $(TESTS_PATH)/$(TEST_PACKAGE)/scripts/seed.sh

# The package's own reader (entirius_tests.dataset, stdlib only) over PACKAGE_LAYERS; a list role is comma-joined.
dataset-role:  ## Print one dataset role of the selected test package (ROLE=bdd_channel), for scripts that name a channel
	@python3 -c 'import sys; sys.path.insert(0, sys.argv[1] + "/src"); from entirius_tests.dataset import load_dataset; \
		v = load_dataset(sys.argv[1] + "/package")[sys.argv[2]]; print(",".join(v) if isinstance(v, list) else v)' \
		$(TESTS_PATH)/$(TEST_PACKAGE) $(ROLE)

# -@spec-first: scenarios ahead of their module; -@blocked-by-module: known module gaps (registry)
bdd:  ## Run the BDD suite of the selected test package against the running service (TAGS=@tag optional)
	@API_BASE_URL=http://localhost:$${SERVICE_PORT:-8100} \
	GREENMAIL_API_URL=http://localhost:$${GREENMAIL_API_PORT:-8380} \
	SERVICE_CONTAINER=$$($(COMPOSE) $(PROFILES) ps -q service) \
	$(MAKE) --no-print-directory -C $(TESTS_PATH)/$(TEST_PACKAGE) bdd TAGS=$(TAGS)

e2e:  ## Run Playwright e2e of the selected test package (storefront + CMS) against the running frontends
	@API_BASE_URL=http://localhost:$${SERVICE_PORT:-8100} \
	CMS_BASE_URL=http://localhost:$${CMS_PORT:-8180} \
	E2E_DEVICE="$(E2E_DEVICE)" \
	SERVICE_CONTAINER=$$($(COMPOSE) $(PROFILES) ps -q service) \
	TOOLBOX_URL=$${TOOLBOX_URL:-$(subst host.docker.internal,localhost,$(or $(AI_TOOLBOX_BASE_URL),http://host.docker.internal:8300))} \
	$(MAKE) --no-print-directory -C $(TESTS_PATH)/$(TEST_PACKAGE) e2e E2E_BASE_URL=http://localhost:$${PWA_PORT:-3100} E2E_ARGS="$(E2E_ARGS)"

mail:  ## Start the GreenMail mail sandbox (SMTP/IMAP/REST) and the Mailpit viewer, wait until both are ready
	@$(COMPOSE) $(PROFILES) --profile mail up -d greenmail mailpit
	@for url in http://localhost:$${GREENMAIL_API_PORT:-8380}/api/service/readiness \
		http://localhost:$${MAILPIT_UI_PORT:-8125}/readyz; do \
	for i in $$(seq 30); do curl -fsS -o /dev/null --max-time 2 $$url 2>/dev/null && break; \
		[ $$i -eq 30 ] && { echo "$$url not ready after 30s - docker compose logs greenmail mailpit"; exit 1; }; sleep 1; done; done
	@$(MAKE) --no-print-directory urls

# GreenMail stays the sandbox of the stack and of BDD; Mailpit only receives copies for looking.
MAIL_LOOK = GREENMAIL_API_URL=http://localhost:$${GREENMAIL_API_PORT:-8380} \
	MAILPIT_URL=http://localhost:$${MAILPIT_UI_PORT:-8125} MAILPIT_SMTP_PORT=$${MAILPIT_SMTP_PORT:-1125} \
	python3 scripts/mail-look.py --limit $${MAIL_LOOK_LIMIT:-50}
mail-look:  ## Copy the newest GreenMail messages into Mailpit and print its URL (MAIL_LOOK_LIMIT, default 50)
	@$(MAIL_LOOK)

# Samples of every email type first, and only their mailbox is checked, so the result never depends on what BDD left.
# MAIL_CHECK_SEND=0 skips the samples and checks the newest messages of every mailbox instead.
mail-check:  ## Every email type to GreenMail, mail-look, Mailpit HTML check: red on an unsupported feature not allowlisted (MAIL_CHECK_SUBJECT)
	@[ "$(MAIL_CHECK_SEND)" = "0" ] || $(COMPOSE) $(PROFILES) exec -T -e MAIL_CHECK_CHANNEL=$${PWA_CHANNEL:-sloik-pl} \
		service python manage.py shell < scripts/mail-check-send.py
	@$(MAIL_LOOK) --check --subject "$(MAIL_CHECK_SUBJECT)" \
		$(if $(filter 0,$(MAIL_CHECK_SEND)),,--user mail-check@greenmail.test)

toolbox-check:  ## Verify the AI toolbox answers for AI_TOOLBOX_CHANNEL and exposes only fake models
	@sh scripts/toolbox-check.sh

# The funnel test file ships with the test package; phone first, then desktop.
e2e-funnel:  ## Run the leads funnel e2e twice: iPhone 14 emulation, then desktop
	@$(MAKE) --no-print-directory e2e E2E_ARGS=e2e/cms/test_leads_funnel.py E2E_DEVICE="iPhone 14"
	@$(MAKE) --no-print-directory e2e E2E_ARGS=e2e/cms/test_leads_funnel.py E2E_DEVICE=

e2e-accept:  ## AI-tester acceptance run of the funnel (ux-tester role)
	@test -f $$HOME/.claude-runner/ux-tester/settings.json || { echo "ux-tester role not registered (make runner-init)"; exit 1; }
	@bash scripts/dev-runner/accept.sh

# --- dev-runner (scripts/dev-runner): executes todo/<topic>/dev-plans one plan per tick ---
# PLANS=<dir> has no default: every target that reads it stops without it.
define NEED_PLANS
test -n "$(PLANS)" || { echo "ERROR: PLANS=<dir> is required (a dev-plans folder, e.g. PLANS=todo/<topic>/dev-plans)"; exit 1; }
endef

runner-once:  ## One runner tick on PLANS=<dir> (required)
	@$(call NEED_PLANS)
	@scripts/dev-runner/runner.sh --once --plans $(PLANS)

runner-dry:  ## Dry run: pick the next plan, change nothing
	@$(call NEED_PLANS)
	@scripts/dev-runner/runner.sh --once --dry-run --plans $(PLANS)

runner-test:  ## Runner mock suite (zero tokens)
	@scripts/dev-runner/tests/run-local.sh

runner-init:  ## Create role profiles ~/.claude-runner/{coder,reviewer,triage,ux-tester} (idempotent)
	@scripts/dev-runner/init.sh

runner-loop:  ## Tick every minute until scripts/dev-runner/STOP exists (sleep inhibited; STREAM=2 for a second loop)
	@$(call NEED_PLANS)
	@scripts/dev-runner/loop.sh $(PLANS)

runner-status:  ## Plans table, journal tail, today's spend
	@$(call NEED_PLANS)
	@scripts/dev-runner/status.sh $(PLANS)

runner-stop:  ## Stop the runner after the current tick
	@touch scripts/dev-runner/STOP && echo "STOP set — remove scripts/dev-runner/STOP to resume"

hotfix-agent:  ## CMS hotfix agent loop: Redmine cms-blueprint issues → fix → patch release (scripts/hotfix-agent)
	@mkdir -p .runner/hotfix && rm -f .runner/hotfix/STOP
	@setsid nohup scripts/hotfix-agent/agent.sh >> .runner/hotfix/loop.log 2>&1 < /dev/null & echo "hotfix agent started — make hotfix-status"

hotfix-once:  ## One hotfix-agent tick in the foreground
	@scripts/hotfix-agent/agent.sh --once

hotfix-status:  ## Hotfix agent: plans, releases, last log lines
	@pgrep -f "scripts/hotfix-agent/agent.sh" >/dev/null && echo "agent: running" || echo "agent: stopped"
	@cat todo/hotfix/dev-plans/00-README.md 2>/dev/null | tail -n +5
	@echo "== releases"; tail -5 .runner/hotfix/releases.log 2>/dev/null || true
	@echo "== log"; tail -8 .runner/hotfix/agent.log 2>/dev/null || true

hotfix-stop:  ## Stop the hotfix agent after the current tick
	@mkdir -p .runner/hotfix && touch .runner/hotfix/STOP && echo "STOP set — make hotfix-agent to start again"

stranger-run:  ## Quickstart from zero on an isolated second stack, every step timed (ZENO_STACK=s2 KEEP=1 RECIPE=… TESTS_FROM=local BDD=1 OUT=…; see scripts/stranger-run.sh)
	@bash scripts/stranger-run.sh

recipe-check:  ## Validate a recipe against the service's modules.yaml (RECIPE=shop)
	@python3 scripts/recipe-check.py $(or $(RECIPE),shop) $(or $(MODULES_YAML),repos/services/$(SERVICE)/modules.yaml)

# The running container has no recipes mount until its next `make dev`, so the app list travels as an argument.
recipe-probe:  ## Boot the recipe's app set inside the running service container, read-only (RECIPE=shop)
	@apps=$$(RECIPE=$(or $(RECIPE),shop) sh recipes/resolve.sh apps | paste -sd, -) && [ -n "$$apps" ] && \
	$(COMPOSE) $(PROFILES) exec -T -e PYTHONDONTWRITEBYTECODE=1 -e RECIPE=$(or $(RECIPE),shop) \
		-w /entirius/services/$(SERVICE) service python - "$$apps" < scripts/recipe-probe.py

check:  ## Verify the canonical .gitleaks.toml is linked here and in every mounted clone
	@sh scripts/check-gitleaks-links.sh

clean:  ## Remove containers and volumes
	$(COMPOSE_DEV) $(ALL_PROFILES) down -v
