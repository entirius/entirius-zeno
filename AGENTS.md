# AGENTS.md

entirius-zeno — Docker harness for Entirius services: full stack
(service + PostgreSQL/Redis/RabbitMQ) for testing and development, seeded with the Słoik Chwil demo shop
(`repos/tests/entirius-test-package-1`, selected by `TEST_PACKAGE`).
No application code lives here — compose + Makefile + Dockerfile only.

## Commands

| Command | Meaning |
|---|---|
| `make setup` | one command to a seeded baked stack: prerequisites, test package, build, up, mail, frontends, toolbox check (disabled = fine, enabled and broken = DEGRADED, never fatal), seed; `DEV=1` = clones + dev mounts + CMS hot reload (`REFS=release\|develop\|<feature branches>`, `SETUP_DRY=1`); `EMBED=1`, `SEED=0`; `RECIPE=<name>` on a fresh checkout picks the recipe (without `django_matrix` only the CMS is started); `--dry-run` on `scripts/setup.py` prints the steps |
| `make init` / `clone` | bootstrap `.env` (`RECIPE=<name>` is written into a new one) + https clone of the service under test; `ZENO_STACK=s2 make init` in a separate checkout writes the `.env` of an isolated second stack (project `entirius-zeno-s2`, every host port +`ZENO_PORT_OFFSET`, default 1000) |
| `make clone-repos` | https clones of all entirius repos into `repos/` groups, modules at uv.lock versions (`gh` lists the org) |
| `make build` / `up` / `down` | build image (`BUILD_ARGS="--no-cache --pull"` = cold build; also on `pwa` / `cms`), start/stop the stack (service, worker, beat) |
| `make dev` / `link` | dev mode: mount `repos/`, editable-install module clones |
| `make resume` | after a Docker restart, back to the state of `make setup DEV=1`: `dev`, `mail`, `cms-dev`, storefront from its container ("no container" and "failed to start" are told apart), `embed` when its container exists, toolbox checked only (says how to start it), `health`; the data stays |
| `make migrate` / `test` / `health` | migrations, service test suite (postgres), stack health |
| `make module-test MODULE=x` | a mounted module's own pytest suite (`repos/django/x`) inside the service container; installs the module's `test` extra first (the next `make dev` sync drops it) |
| `make embed` | image-embedding service (Infinity, :8097, loopback only) for the lookup module; GPU auto-detected, `EMBED_GPU=0/1` forces; `make dev` keeps it in the stack when it is up |
| `make lookup-eval` | precision/recall of the lookup engine on the test package's labelled pairs (needs a fresh `make seed`) |
| `make mail` | GreenMail mail sandbox (SMTP :3125, IMAP :3243, REST :8380) — every mail of the stack lands here — and the Mailpit viewer next to it (UI + API :8125, SMTP :1125, loopback only); waits for both |
| `make mail-look` / `mail-check` | copy the newest GreenMail messages (`MAIL_LOOK_LIMIT`, 50) into an emptied Mailpit and print its URL; `mail-check` sends one sample of every `django_email` type in every language to its own mailbox and checks only that one (`MAIL_CHECK_SEND=0` = no samples, the newest messages of every mailbox), red when Mailpit's HTML check finds a feature some mail client does not support for a message whose subject matches `MAIL_CHECK_SUBJECT` (regex, default every message), unless `scripts/mail-check-allowlist.txt` names it with a reason |
| `make toolbox-check` | AI toolbox (outside zeno, `AI_TOOLBOX_*` in `.env`) answers for the test channel and exposes only `fake` models; red on any real model; `AI_TOOLBOX_ENABLED=0` → reports disabled, exit 0 |
| `make e2e-funnel` / `e2e-accept` | leads funnel e2e twice (`E2E_DEVICE="iPhone 14"`, then desktop); AI-tester acceptance run (ux-tester role, needs `make runner-init`; report in `.runner/accept/<ts>/`; `ACCEPT=leads-funnel`, `leads-crm` (phone), `leads-crm-desktop`, `leads-crm-admin`, `ai-studio`) |
| `scripts/crm-walk-data.sh` | data for a walk through the CRM: fresh seed, one `@crm` run, six tasks for `manager`, send window open all day (`SEED=0` keeps the database); runs on the package's `bdd_channel` (`sloik-eu`; start the CMS on it: `make cms-dev CMS_LEADS_CHANNEL=$(make -s dataset-role ROLE=bdd_channel)`), the tasks go to the seeded companies `Example Shop 2` to `4`; stops first when the toolbox is enabled but not answering, warns when it is disabled (no drafts for part A); the walk itself is `doc/howto-test-leads-crm.md` |
| `make clone-tests` / `seed` / `bdd` | the selected test package (`TEST_PACKAGE`, default `entirius-test-package-1`, a directory under `repos/tests/`): clone it, seed the DB (needs the `worker` container up), behave suite (`TAGS=@tag`; `TAGS=-@oneshot` = the re-runnable part). `make seed` takes `DEMO_ONLY=1` (= `PACKAGE_LAYERS=demo`, no BDD overlay; default `demo,test-overlay`), `PACKAGE_LAYERS=<list>` and `SIMULATE=1` (18 months of simulated history as the last step: the shop, and phases `leads`, `consents`, `notifications`, `market`; package README § Simulated history) |
| `make dataset-role ROLE=<role>` | prints one dataset role of the selected package (`ROLE=bdd_channel` = `sloik-eu`; a list is comma-joined); the scripts that need a channel (`crm-walk-data.sh`, `dev-runner/accept.sh`) read it this way, `CHANNEL=<idx>` overrides |
| `make pwa` / `cms` / `frontends` | storefront (:3100) and admin CMS (:8180), each built from its GitHub repo |
| `make cms-dev` | admin CMS served from `repos/pwa/entirius-pwa-cms` with hot reload |
| `make cms-dev-s2` | second CMS dev server (:8181) from the worktree `repos/pwa/entirius-pwa-cms-s2` — dev-runner stream 2 |
| `make docs` / `clone-docs` | docs portal (:4421, Astro hot reload) from `repos/docs/entirius-docs` — private GitLab clone, not built from GitHub; `make docs-alt DOCS_ALT_BRANCH=x` runs a second branch on :4422 |
| `make docs-screens` | CMS screenshots for the docs how-tos, captured from the dev CMS (English, dark, 1280 × 800) by the CMS clone's `tests/docs/` project into `DOCS_SCREENS_REPO` (a docs checkout, default `repos/docs/entirius-docs`) `src/assets/screens/<guide>/`; `GUIDE=<name>` runs one guide, `DOCS_SCREENS_OUT` overrides the folder; needs `make cms-dev`; captures write to the live database |
| `make www WWW_BRANCH=x` | marketing site entirius.com (:3200, Next.js hot reload) from `repos/www/entirius-react-www-<branch>` — private GitLab clone |
| `make schema` / `schema-check` | public OpenAPI specs from the running service into `build/openapi/` (admin / storefront, v2 only, tag groups); `schema-check` diffs them against the docs clone (`SCHEMA_DOCS`, default `repos/docs/entirius-docs/public/openapi`), exit 1 on drift or when the published `info.version` is not `service` in the docs' `platform.json`. Specs for docs.entirius.com come from a stack built from the release tag (`make build SERVICE_BRANCH=vX.Y.Z`, `make up`), never from dev mounts |
| `make pr-inventory` | PR review inventory: main clones off their upstream, every open PR of the `entirius` org (author team/external/bot, base, size, CI, mergeable, age), public docs drift (docs.entirius.com spec and demo-api `info.version`, latest service and CMS releases against the docs' `platform.json`); `SYNC=1` first puts every clean clone on `develop` level with origin, leaves dirty ones, ones with commits origin lacks and ones whose origin has no `develop` (the clone keeps its branch), never touches worktrees |
| `scripts/pr-review/merge-train.py <clone> <owner/repo> <pr>[:team] …` | phase 6 of a PR review: merges reviewed PRs into `develop` one by one (merge `develop` into the PR head, CHANGELOG conflicts joined under one heading, any other conflict stops it; push over https, wait until the PR head is the pushed commit and its checks are green, approve `:team` PRs, merge commit); worktrees in `~/.cache/pr-review/train/`, never `/tmp` |
| `scripts/pr-review/merge-direct.sh <clone> <owner/repo> "<summary>" <branch> …` | own fix branches straight into `develop`, no PR (worktree from `origin/develop`, `--no-ff` merge with the summary in the body, CHANGELOG-only conflicts joined by section, module suite when develop moved, push, check `origin/develop`); `PUSH_URL=git@github.com:entirius/<repo>.git` for a commit that touches `.github/workflows` |
| `scripts/pr-review/release-module.sh <clone> <owner/repo> <version> [<dist>]` | one Python package release per Handbook `releases.md`: `chore: release` on develop (version, `__version__`, CHANGELOG heading, `uv lock --no-cache`, the module suite), PR to master after `lint` + `test` pass, merge, tag, GitHub release from the CHANGELOG section, wait for PyPI; `PRE='<shell>'` runs in the release worktree before the lock (floors, dropping `[tool.uv.sources]` git entries); `DISPATCH=1` for repos whose workflows run only by `workflow_dispatch` (communicator, leads, siteintel, notifications, googlechat, todo): `ci.yml` on develop gates the PR, `publish.yml` is dispatched on the tag; a repo without `master` needs it created first (Handbook) |
| `make urls` / `dashboard` | ports/URLs of running services from live containers (auto after `up`/`dev`); regenerate the Zeno Suite page |
| `make shell` / `logs` / `status` | debugging |
| `make hotfix-agent` / `hotfix-status` / `hotfix-stop` | CMS hotfix agent: takes cms-blueprint issues from the internal Redmine (New/To Do, unassigned or ours), fixes them through the dev-runner on a `hotfix/<issue>` worktree (`repos/pwa/entirius-pwa-cms-hotfix`, from `origin/master`) and releases the next patch version on GitHub; max 3 releases/day, $25/issue; runbook `scripts/hotfix-agent/README.md` |
| `make stranger-run` | the first run from zero on an isolated second stack, every step timed into one JSON: a clone of this tree in `.runner/stranger/`, no SSH, no `gh`, no `uv`, cold `make setup`, checks, cached re-run, teardown, then the service alone with `uv` (`ZENO_STACK=s2`, `ZENO_PORT_OFFSET=1000`, `STRANGER_BRANCH`, `BUILD_ARGS`, `RECIPE`, `TESTS_FROM=local` = this tree's test-package clone instead of GitHub, `BDD=1` = `make bdd` after the checks, never fatal, `KEEP=1`, `SERVICE_ONLY=0`, `STRANGER_SERVICE_BRANCH=release/X.Y.Z` = build that service branch's lock, `OUT`, `STRANGER_DIR`); built from the service lock (access included since service 4.0.0) |
| `make recipe-check` / `recipe-probe` | a recipe (`RECIPE=shop`) against the service's `modules.yaml`: known apps, requirements present and in order, core modules, queues, seed profile; `recipe-probe` boots that app set inside the running service container (system check, URL conf, every module imported), read-only |
| `make check` | guard: canonical `.gitleaks.toml` symlink present |
| `make clean` | remove containers and volumes |

## How it works

- Entirius services REQUIRE a per-environment `main/settings_local.py` (fail-closed boot);
  zeno's lives in `docker/settings_local.py` — baked into the image at build, copied into
  the mounted clone on every dev-mode start. It reads compose env vars (`DATABASE_URL`, …).
- `make up`: image built from GitHub (`SERVICE` / `SERVICE_BRANCH` in `.env`);
  `uv sync --frozen` into the project-dir `.venv` (standard layout).
- `make dev`: bind-mounts `repos/` over the image; a named volume shadows the service
  `.venv` (host clone's venv untouched); the entrypoint re-syncs and editable-installs
  every module repo found in `repos/py/` and `repos/django/`. A module clone ahead of the service lock may need a
  package the lock lacks until the next release: the entrypoint installs what is missing and upgrades nothing the
  lock pinned (`=== Dev mode: installing dependencies missing from the service lock` in the service log). The worker gets the same
  mounts with its own venv volume; its queue list is the recipe's `queues.txt`. A second worker, `worker-bulk`
  (`-c 1`, own venv volume), consumes the recipe's `bulk-queues.txt` (`enrichment_bulk`: enrichment "Add to queue"
  runs), so a bulk run never blocks a single click on the main worker's `enrichment_interactive`; a recipe without
  `bulk-queues.txt` leaves it exited (0).
- A recipe (`recipes/<name>/`: `apps.txt`, `queues.txt`, optional `bulk-queues.txt`, `seed-profile`) names the modules the stack enables
  (`LOCAL_APPS`, registry order), the queues the worker consumes and the seed profile of the test package;
  `recipes/resolve.sh` reads it for compose, `docker/settings_local.py` and the scripts. Unset `RECIPE` = `shop`, every
  module. Access is never in a recipe: the service enables it wherever the package is installed.
- Host ports are shifted +100 from standard (postgres 5532, redis 6479, rabbitmq 5772,
  service 8100, embed 8097) — developers run local instances on the standard ones.
- `repos/` is gitignored — group local clones: `py/`, `django/`, `services/`, `pwa/`
  (storefront + CMS), `docs/` (documentation portal), `www/` (entirius.com). Frontend containers build from GitHub, not from `repos/pwa/`.

## Green baselines

Measured on the Słoik Chwil package (`entirius-test-package-1`, dev mode, modules on `develop`, AI toolbox 0.2.1 with fake
models): the seed and `make bdd` @ d323adc with the platform 5.0.1 modules (service 5.0.1, matrix 5.1.2); the two `make e2e` rows @ fb8bc6a; `TAGS=-@oneshot`, `@crm` and `@order-mail` @ 9deaaa1; the
other rows @ 2a03931 (before four scenarios that waited for module fixes were unblocked; a row says so where its number
depends on them). Every number comes from a run, never from a calculation; re-measure after a change to the package.

| Gate | Expected | Takes |
|---|---|---|
| `make seed` (fresh stack, `worker` up, `make mail`) | `SEED OK`, 1 skipped (Simulated History), 0 warnings; `CONTENT OK`, `DEMO MODULES OK`, `OVERLAY OK`, `OVERLAY MODULES OK`, `SEED CHECK OK` (measured 2026-11-29, again on d323adc with the 5.0.1 modules) | ~15 min (845–1006 s) |
| `make seed SIMULATE=1` (as above; adds the simulated history as the last step) | `SEED OK`, 0 skipped, 0 warnings, `SIMULATION OK`; `check-simulation` green, a full `RESET=1` reproduces the hashes (measured 2026-11-29) | ~17 min (1024 s; the simulation 164 s) |
| `make bdd` (dev mode, fresh seed, `make mail`, toolbox up) | 1419 passed / 0 failed / 15 skipped (all `@spec-first`; measured 2026-11-29, again on d323adc with the 5.0.1 modules; a seed with `SIMULATE=1` gave the same result as a plain seed on 2a03931, 1415 / 0 / 19, not re-measured) | ~7 min |
| `make bdd` (dev mode, fresh seed, `make mail`, `make dev AI_TOOLBOX_ENABLED=0`) | 1401 passed / 0 failed / 33 skipped (`@needs-toolbox` skipped; measured 2026-11-29 on 2a03931, with four scenarios still blocked: not re-measured since) | ~6.5 min |
| `make bdd TAGS=-@oneshot` (dev mode, run twice in a row on the database of a full run, `make mail`) | 1395 passed / 0 failed / 39 skipped, twice (measured 2026-11-29) | ~6.5 min each |
| `make bdd TAGS=@crm` (dev mode, fresh seed, `make mail`; twice in a row on one database) | 80 passed / 0 failed / 0 skipped, twice (measured 2026-11-29) | ~1 min |
| `make bdd TAGS=@order-mail` (dev mode, fresh seed, `make mail`; twice in a row on one database; the three online-payment scenarios need `CHECKOUT_TEST_GATEWAY`, set in `docker/settings_local.py`) | 12 passed / 0 failed / 0 skipped, twice (measured 2026-11-29) | ~11 s |
| `make bdd TAGS=@stock-alerts` (dev mode, fresh seed, `make mail`; twice in a row on one database) | 13 passed, twice (measured 2026-11-29) | ~1 min 45 s |
| `make bdd TAGS=@access` (dev mode, seed with the access users, after the full run; `TAGS=@access-security` alone as well) | 552 passed (`TAGS=@access-security` alone: 507 passed; measured 2026-11-29) | ~1 min 15 s |
| `make bdd TAGS=@funnel` (fresh seed, toolbox up) | 9 passed (measured 2026-11-29) | ~6 s |
| `make bdd TAGS=@toolbox-down` (fresh seed, toolbox up) | 1 passed (measured 2026-11-29, on the seed of the `@funnel` run, after it) | ~1 s |
| `make bdd TAGS=@harness` (`make mail`) | 2 passed (measured 2026-11-29) | ~1 s |
| `make mail-check` (`make mail`) | 32 HTML messages checked, 0 outside the allowlist (measured 2026-11-29) | ~5 s |
| `make e2e` (frontends up, built for `sloik-pl`; `make mail`) | 44 passed / 9 failed / 2 skipped — the 9 are the AI Studio tests that need toolbox 0.5 (measured 2026-11-29) | ~6 min |
| `make e2e E2E_ARGS="e2e/storefront e2e/mail"` (`make pwa`, `make mail`, fresh seed; the back-in-stock test needs the demo hook `30-stock-alerts.py`, `docs/e2e-shop.md` of the package) | 6 passed (measured 2026-11-29) | ~18 s |
| `make e2e-funnel` (`make cms-dev`, after `make bdd TAGS=@funnel` on a fresh seed, `make mail`) | iPhone 14: 4 passed / 4 skipped · desktop: 8 passed (measured 2026-11-29) | ~45 s |
| `make e2e E2E_ARGS="e2e/cms/ -k ai_studio"` (`make cms-dev`, fake toolbox; 9 failed on AI toolbox 0.2.1, `docs/e2e-ai-studio.md` of the package) | 25 passed / 9 failed / 2 skipped (measured 2026-11-29: lanes 3, media 3, product 2, profile 1 fail; seo and article skip) | ~5 min |
| `make e2e-accept` (after `make e2e-funnel`, `make runner-init`, `make cms-dev CMS_LEADS_CHANNEL=<bdd_channel>`; `ACCEPT=leads-funnel` or a `leads-crm*` scenario) | not measured on this package (exit 0, `report.md` with no item under `## Blockers`) | ~15-40 min, ≤ `UX_CAP_USD` |
| `make stranger-run RECIPE=shop TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=release/5.0.1`) | `SEED OK`; BDD 1405 passed / 0 failed / 29 skipped (the toolbox is off there: `@needs-toolbox` skips); service alone: `migrate` and `runserver` ok (measured 2026-11-29, service 5.0.1, package d323adc) | ~28 min (1683 s) |
| `make stranger-run RECIPE=catalog TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=release/5.0.1`) | `SEED OK` (70 skipped, 0 warnings); BDD 856 passed / 0 failed / 578 skipped: matrix 5.1.2 creates `pg_trgm`, so search answers without django-lookup (on 5.0.0 the same run had 19 search scenarios red); service alone ok (measured 2026-11-29, service 5.0.1) | ~16 min (934 s) |
| `make stranger-run RECIPE=pim TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=v5.0.0`) | `SEED OK`; BDD 697 passed / 0 failed / 737 skipped; service alone ok (measured 2026-11-29, service 5.0.0) | ~14 min |
| `make stranger-run RECIPE=website TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=v5.0.0`) | `SEED OK` (98 skipped, 0 warnings); BDD 641 passed / 0 failed / 793 skipped: the recipe has no PIM channels (no `django_pim_csv`), so the package skips its PIM-channel files in the seed (`a90a95e`) and its `@needs-pim-channels` scenarios in BDD (`d323adc`); service alone ok (measured 2026-11-29, service 5.0.0) | ~8 min (479 s) |
| `make lookup-eval` (fresh seed, embed up) | 240 pairs (positives = match) · P/R @45 = 1.00/0.98 · @75 = 1.00/0.47 · auto-linked true pairs 38/59, wrongly auto-linked 0 · recall@50 name-leg 0.99 · recall@20 image-leg 0.63 (SigLIP so400m; measured 2026-11-29 on one fresh seed, after `make bdd`) | ~11 s |
| CMS clone: `npx playwright test` with `CMS_BASE_URL` = a build of the clone for the stack (live e2e; test data in the clone's `tests/fixtures/dataset.js`) | 231 passed / 3 failed / 10 skipped on the last full run (measured 2026-11-29); two of the three were a new case fixed afterwards (it passes alone), the third is the leads inbox opening a thread whose company a BDD run deleted; skips: the suppliers live specs and the voucher list. The pixel baselines (`npm run visual:screens`, 268 tests) are not recorded on this package | ~15 min |
| Storefront clone: `pnpm test:e2e` against a build of the clone for `sloik-pl` (`docs/testing.md` there; on a machine without Chrome a local Playwright config with bundled Chromium) | 200 passed / 0 failed / 22 skipped on a fresh seed (measured 2026-11-29 on `develop` = v0.1.0, bundled Chromium; the first run had 3 red, all the category order of a fill without `ORDER BY`, fixed in matrix 5.1.1); skips: blog posts, a second delivery country, form keys the build lacks, visual baselines | ~2-3 min |

`@oneshot` is the package's single rule for "can this run twice on one database": a scenario that carries it consumes a
seeded row (review, push, merge, accept, anonymise) and fails on a database a full run has used; everything else passes
again. Members: the scenarios of `@lookup-oneshot`, `@leads-oneshot` (incl. the whole `@funnel`), `@communicator-oneshot`
and `@toolbox-oneshot` (`@toolbox-down`), the review, push and re-queue scenarios of the suppliers features, the atlas
merge and push, and L-12 and L-14 of `leads_pipeline`. A full run needs a fresh `make seed`; `make bdd TAGS=-@oneshot` is the part that may be repeated (package
`AGENTS.md` § One-shot scenarios). The lookup numbers are measured, never derived: re-measure after any change to scoring,
fixtures or the embedding model, and keep the order `seed` → `bdd` → `lookup-eval` — the `@lookup-oneshot` scenario links one
fixture pair, so an eval run after BDD skips it by design.

## Where errors hide

- `make dev` exits 0 even when the service failed to start — truth is in `docker compose logs service`.
- Seed names its failed phase at the end of output: `SEED FAILED (exit N) during: <step>`. Its checks print `SEED CHECK OK`,
  `OVERLAY OK`, `OVERLAY MODULES OK`, `DEMO MODULES OK`, `CONTENT OK`; a difference is one `<NAME> MISMATCH …` line (`SEED CHECK`,
  `OVERLAY`, `OVERLAY MODULES`, `DEMO MODULES`, `CONTENT`). A `skipped:` line is a named skip, counted in the `SEED OK` summary.
- Right after a dev start the dashboard may report baked mode — venv still syncing; rerun `make dashboard`.

## Fix ownership

Zeno is the harness — most bugs found here are fixed elsewhere:

| Symptom | Fix in |
|---|---|
| Storefront behavior/UI | `entirius-pwa-storefront` |
| Admin CMS behavior/UI | `entirius-pwa-cms` |
| API/service behavior | the service repo (`SERVICE` in `.env`) |
| BDD steps, fixtures, e2e, seed, the demo dataset | `entirius-test-package-1` |
| Makefile, compose, images, docs | here |

## Gotchas

- The test package is `TEST_PACKAGE` (`.env`, default `entirius-test-package-1`), a directory under `repos/tests/`. The mounts
  of the service, worker and `fixtures` containers follow it, and a mount is fixed when the container is created: a changed
  value needs `make dev` (`make up` for the baked stack), and `docker restart` of `beat`, which mounts no package but reads
  `settings_local.py`. The seed refuses a stack that mounts another package (identity probe, before anything is dropped).
  `make clone-tests` clones `github.com/entirius/$TEST_PACKAGE` over https; the repository is private, so it needs
  credentials, and `make stranger-run` (no credentials by design) needs `TESTS_FROM=local`.
- Layers: `make seed` loads `PACKAGE_LAYERS`, default `demo,test-overlay`; `DEMO_ONLY=1` is `demo` alone, the shop without
  the BDD edge data. The BDD suite needs both layers and stops on a demo-only seed. `SIMULATE=1` adds the simulated history.
- Channels: the frontends serve the demo channel `sloik-pl` (`PWA_CHANNEL`); the BDD suite runs on `sloik-eu` (role
  `bdd_channel`) and the hidden `sloik-bdd`; the CRM panels of the CMS follow `CMS_LEADS_CHANNEL` (`sloik-firmy`, the demo CRM
  of role `crm_channel`; the suite's CRM test data is on `sloik-eu`, so `crm-walk-data.sh` and `make e2e-accept ACCEPT=leads-*`
  need `make cms-dev CMS_LEADS_CHANNEL=$(make -s dataset-role ROLE=bdd_channel)`, and `make cms-dev` alone takes you back). The CMS e2e select their channel themselves (`select_cms_channel`, `E2E_CMS_CHANNEL`); the
  storefront e2e use the one the storefront is built for. `ZENO_CHANNELS` in `docker/settings_local.py` lists every channel
  with a mail configuration and stock-alert links; a package with a channel not listed there needs it added.
- The operator's `.env` beats the defaults of a new tree: a `.env` made from an older `.env.example` keeps its
  old `PWA_CHANNEL`, and the storefront and CMS then serve a channel the seed does not create. Compare it
  with `.env.example` after a pull.
- The seed's warehouse backfill runs with QMS's Matrix receiver (`qms.matrix_enqueue`) disconnected: connected, it would queue
  one read-model fill per product (about 500, half an hour); the seed check rebuilds the read model once anyway. The seed
  stops when the receiver is not there.
- Three `@order-mail` scenarios (online payment unpaid, confirmed by an admin, canceled unpaid) pay by checkout's test gateway
  (provider `test_gateway`: counts as an online gateway, never calls a payment provider, moves no money). Checkout allows it only
  with `CHECKOUT_TEST_GATEWAY = True` (`docker/settings_local.py`) and `ENVIRONMENT` one of `development`, `local`, `test`; the
  package seeds one such method on the hidden `sloik-bdd` channel and its overlay check fails the seed if another channel has one.
- `SHOW_INVALID_GRATIS = True` (`docker/settings_local.py`; off by default in checkout): a cart below a gift rule's tier lists the
  rule as not yet available with the amount missing, which the storefront shows as "add PLN … more to get a gift". The demo gift
  (`PREZENT150`) is offered from 150 PLN measured after codes; a gift rule needs a code and is never automatic.
- A v2 cart carries a language (`language_code`): the storefront sends the page language with every cart write, and checkout
  stores it only when the checkout channel's `languages` list has it (the default language always counts), else the channel
  default. A package with a storefront language missing from that list gets method names in the default language.
- A recipe is chosen at `make init` and lives in `.env`; measure recipes on an isolated stack
  (`make stranger-run RECIPE=…`), never by switching the main stack.
- The service, worker and beat containers read `recipes/` through a mount: after pulling a tree that adds it, a
  container created before needs `make dev` (a restart keeps the old mounts and fails on the missing recipe).
- An isolated stack is a separate checkout: `ZENO_STACK=s2 make init` there, never a second `.env` here. A checkout
  without its own `.env` resolves to the main project name — `make down` / `clean` there would hit the main stack.
- Scripted `docker compose` here MUST pass profiles — without them `ps -q` resolves
  nothing (services depend on `db` from the `infra` profile).
- `make clone-tests` before `make up` — the test-package checkout is bind-mounted into
  three containers.
- Edit `docker/settings_local.py`, never `main/settings_local.py` in the clone — the
  entrypoint overwrites it on every dev start.
- The dev-mode workers run your mounts, but Celery has no autoreload — restart `worker` and
  `worker-bulk` after module changes that affect tasks.
- Feed URLs pointing at the `fixtures` container need the SSRF escape hatches in
  `docker/settings_local.py` (`SUPPLIER_BLOCK_PRIVATE_HOSTS` / `ATLAS_BLOCK_PRIVATE_HOSTS`). The demo market's feeds are read from
  `DEMO_FEEDS_BASE_URL` (a variable of the `make seed` environment, default the `fixtures` host); when the first feed does not answer,
  the seed prints one `skipped: demo market (…)` line for the whole market and goes on.
- Storefront config is baked at image build: a changed `SERVICE_PORT`, `PWA_CHANNEL`, `CHECKOUT_API_KEY` or any
  `PWA_*` (`PWA_LANGUAGES`, `PWA_DEFAULT_LANGUAGE`, `PWA_CURRENCIES`, `PWA_DEFAULT_CURRENCY`, `PWA_MENU_URL_KEYS`) needs
  `make pwa` again. The defaults are the Słoik Chwil demo shop; another package needs its own channel, checkout key
  and menu `url_key`s.
- First `make e2e` needs `uv run --extra e2e playwright install chromium` in the
  test-package clone (`repos/tests/$TEST_PACKAGE`, host side).
- Mailpit is for looking only: the stack sends to GreenMail and BDD reads GreenMail; Mailpit gets copies from
  `make mail-look` and is emptied by every copy.
- GreenMail is purged by seed, not by scenarios — a scenario that needs an empty mailbox purges in its own
  `Background` (`Given the sandbox mailbox is empty`); never rely on scenario order.
- `@toolbox-down` simulates an outage with communicator `test/toolbox-outage/` (`AI_TOOLBOX_TEST_SWITCH` in
  `docker/settings_local.py`); the switch lives in Redis and expires after 15 min — a stack whose AI calls all fail
  with `ToolboxConnectionError` while the toolbox is up has the switch on. Beat retries transiently failed drafts and
  intel analyses every 10 min once the toolbox answers.
- With the toolbox enabled it must be up before seed (`make toolbox-check` green); with `AI_TOOLBOX_ENABLED=0` seed
  and BDD run without it and skip `@needs-toolbox`. It runs outside zeno (its own repo,
  `runserver 0.0.0.0:8300`), containers reach it as `host.docker.internal`.
- The toolbox client `zeno-test` needs the tools `django_ai_completion`, `django_ai_translator` and `django_ai_tracker`
  and the translator fixture (toolbox `docs/deploy-notes.md`). Without them `make toolbox-check` stays green, but every
  CMS page logs a 503 from `usage/month/` and the translation screens a 502, which fails the CMS e2e error collector. `make e2e` passes `TOOLBOX_URL` (from `AI_TOOLBOX_BASE_URL`, `host.docker.internal` read as
  `localhost`) to the AI Studio browser tests; on toolbox 0.2.1 nine of them fail (the fake provider answers text to a JSON schema,
  no `/api/ai-media/`) and two skip (no `/api/ai-seo/`), `docs/e2e-ai-studio.md` of the package. Toolbox 0.5 is expected to pass them.
- `make dev` leaves running containers alone when compose sees no change: after editing `docker/settings_local.py`
  run `docker restart` on service, worker, worker-bulk and beat, so the entrypoint copies the file again.
- Enrichment runs go through a work queue: a run is planned into units (`enrichment.plan_task`), workers claim them
  with a lease (`enrichment.consume`), and beat runs `enrichment.reap` every minute (expired leases back to the queue,
  stale-queue and failure alerts). A run spawned while `worker` / `worker-bulk` are down waits in RabbitMQ and runs
  once they are up. Logs: `docker compose logs worker worker-bulk | grep event=`.
- Pointing the stack at a real (paid) toolbox: swap `AI_TOOLBOX_BASE_URL` / `AI_TOOLBOX_API_KEY` in `.env` and
  `make dev`; `make toolbox-check` is red by design then (a real model is enabled), and e2e/BDD runs cost money —
  switch back to the fake toolbox for them.
- Postgres is `pgvector/pgvector:pg16` — ships `vector`, `pg_trgm`, `unaccent`; module migrations
  create them. Data volume is shared with the old `postgres:16-alpine` (same major, but musl→glibc
  collation: run `REINDEX DATABASE entirius` once after the switch).
- The lookup image layer MUST point at Infinity's `/embeddings_image`, never `/embeddings`
  (`docker/settings_local.py`). Both exist and both answer 200; the text route embeds an image
  data URL as a *string*, and since every photo shares the `data:image/jpeg;base64,` prefix they
  all collapse onto one vector — image blocking dies silently, with nothing in the logs. Measured
  here 2026-08-25: black vs white square came back at cosine 1.0000 through `/embeddings` and
  0.9264 through `/embeddings_image`; fixing the route moved `recall@20` from 0.25 to 0.63.
  It also explains a symptom that used to be blamed on HNSW being approximate: near-identical
  vectors left the search resolving ties by traversal order, so the image leg looked random. With
  real vectors it is deterministic — three fresh seeds returned the same number.
  `manage.py lookup_doctor` is the handshake that catches it.
- The access gate runs in the baked stack and in dev mode: access ships in the service lock since service 4.0.0.
  In dev mode `django_access` is on in `enforce`; the mode comes from `.env` `ACCESS_GATE_MODE` (`enforce` |
  `observe` | `off`) through compose — a changed value needs `make dev` (a restart keeps the old env). Staff see it
  as `gate_mode` in `GET api/access/v2/me/`.
- Seed creates the staff role users `viewer`, `editor`, `manager`, `accessadmin` (Administrator) and `norole` (staff,
  no role), password `<username>123` (dev defaults), and imports the legacy fixture API keys as access tokens
  (`access_import_legacy_keys --report`, then `--check`). `norole` is role-less only on a seeded DB — migration 0002
  grants Manager to staff that exist at migrate time.
- The storefront is built with two country profiles (`docker/Dockerfile.pwa`), both on the one channel `PWA_CHANNEL`:
  `default` (no prefix; languages `PWA_LANGUAGES` = `pl,en`, default `pl` picked by the `lg` cookie; PLN only) and `pl`
  (addresses under `/pl/`, Polish, PLN), so the Polish pages have addresses of their own with hreflang and sitemap
  entries. A storefront unit or e2e test that names another profile (`uk`) or another currency does not hold here.
- The same `AGREEMENTS_API_KEY` is baked as the storefront's agreements key (`API_AGREEMENTS_KEY`): without it the
  agreements a guest accepts at checkout and at registration are not recorded.
- Sign-ups and password resets are throttled at 200 an hour per address here (`docker/settings_local.py`; the service
  default is 10): one storefront e2e run signs up about six accounts.
- The storefront's newsletter key is `AGREEMENTS_API_KEY` (`.env`, default in `docker-compose.yml`): `migrate` imports
  it as an `agreements.subscribe` token and `make pwa` bakes it into the storefront. A changed value needs the service
  recreated (`make dev` or `make up`), `make migrate` and `make pwa`; the old token stays until it is revoked.
- The storefront's back-in-stock key is `STOCK_ALERTS_API_KEY` (`.env`, default in `docker-compose.yml`): the seed
  stores it as a `stock_alerts.subscribe` token (access imports only `AGREEMENTS_API_KEY` from settings) and `make pwa`
  bakes it into the storefront. The package's demo hook `30-stock-alerts.py` pins the token to the demo channel `sloik-pl` the
  storefront serves (`docs/e2e-shop.md` of the package); unset, it stores nothing and the storefront offers no form. A changed value needs the service recreated (`make dev`), `make seed`
  and `make pwa`. The `@stock-alerts` steps and the stock-alert e2e run the restock check in the service container
  (`make bdd` / `make e2e` pass `SERVICE_CONTAINER`); the alert links point at `STOREFRONT_BASE_URL` (the `PWA_PORT`)
  and the e-mail pictures at `EMAIL_MEDIA_BASE_URL` (the `SERVICE_PORT`). A storefront branch not on GitHub yet builds
  from the local clone's commits: `make pwa PWA_SRC=local PWA_BRANCH=<branch>`.
- `@access` and `@access-security` are re-runnable, not one-shot, but need a seed with those users.
- The CRM has two communicator mailboxes, created by the seed (overlay fixture `87-communicator.nk.yaml`, owners by the hook
  `76-crm.py`, on `sloik-eu`): `manager`'s
  (`sales1@greenmail.test`, the channel default, GreenMail login `sandbox`) and `editor`'s (`sales2@greenmail.test`,
  login `sales2`, a declared GreenMail user). Mail of a company leaves from its owner's mailbox, else the default one.
  Mailboxes always speak TLS, which GreenMail offers only on SMTPS 3465 with a self-signed certificate: the mailboxes
  point there and `docker/settings_local.py` sets `GreenMailBackend`, which skips certificate checks for the
  `greenmail` host only. The channel stays in sandbox mode, so every mail still lands in `sandbox@greenmail.test`.
- `COMMUNICATOR_UNSUBSCRIBE_BASE_URL` is the service of the stack (`http://localhost:${SERVICE_PORT}`, compose passes
  it): every outbound mail carries the one-click unsubscribe headers and link. Empty = no link, no headers.
- Reply classes come through communicator's development endpoint `test/ingest-reply/` (`intent`, `confidence`,
  `return_date`): the fake toolbox has no reply-class answer and no reply class profile is seeded, so `@crm` passes
  with `AI_TOOLBOX_ENABLED=0` as well.
- The seed leaves the follow-up sequence's `autostart` off: switched on for the whole channel it gives every first
  mail of the older features a follow-up sequence. The `@crm` scenarios switch it on and off themselves.
- The CMS shows the CRM screens only when munin reports leads and communicator at 0.5.0 or later
  (`isModuleAtLeast`); munin reads the installed package version (`__version__`), so a mounted clone that is not on
  `develop` (0.4.x) hides them.
- The beat does not run the back-in-stock check here (`docker/settings_local.py` leaves `stock-alerts-check` out): on a
  five-minute schedule it fired into SA-6 of `@stock-alerts` (alerts in waves) and sent the third wave early. The suite
  and the storefront e2e run the check themselves; after a restock by hand in the CMS run it once:
  `docker compose --profile infra --profile service exec service python manage.py shell -c "from django_stock_alerts.tasks.check import check; print(check())"`.
- Live sending exists only in production (`channel_service.live_allowed`), so the beat never runs communicator's
  automatic pause here; `@crm` runs the health check once in the service container on the channel set to live in
  memory.
- `api/schema/` is public in zeno only through `API_SCHEMA_PUBLIC = True` in `docker/settings_local.py`; the
  service default is staff-only. `DRF_NUM_PROXIES = 0` there (no proxy, `REMOTE_ADDR` only); unset fails `check --deploy` with `volkanos.E001`.
- A variable for one make run goes on the command line (`make build SERVICE_BRANCH=v4.1.0`): the Makefile includes
  `.env`, so `.env` wins over an environment variable (`SERVICE_BRANCH=v4.1.0 make build` builds `.env`'s branch).
- `make schema` refreshes `main/settings_local.py` in the service container when `docker/settings_local.py` changed;
  spectacular warnings are in `build/openapi/*.log`.
- Ten wrong passwords for one user on `api/token/` block that user from that address for 15 minutes — a probe
  with a stale password locks `admin` out of the CMS and BDD too. A seed keeps the counters (Redis): a BDD run
  that answers 429 on `api/token/` in every scenario met them — wait, or clear `auth:fail:*` in the service's cache.
- `make embed` GPU variant needs the GPU visible to Docker via CDI (`/etc/cdi/nvidia.yaml`,
  generated with `nvidia-ctk cdi generate`; regenerate after a driver update). Without the spec `make embed`
  falls back to CPU. First start downloads `EMBED_MODEL` (minutes) into the `hf_cache` volume — `make clean`
  deletes it; the healthcheck allows 5 min.

## Dev-runner

`scripts/dev-runner/` executes `todo/<topic>/dev-plans/` plan-by-plan with fresh `claude -p` roles in
`~/.claude-runner/<role>` profiles (model and effort per role in `scripts/dev-runner/.env`): `make runner-init` · `runner-test`
(mocks, zero tokens) · `runner-once` / `runner-loop` / `runner-status` / `runner-stop` (`PLANS=<dir>`).
Script-enforced: no push (hook), write scope = `REPOS:` of the plan, gitleaks before `ready`, per-role/plan/daily
budgets, watchdog. Local commits only — the operator pushes. Two loops can run at once (`STREAM=2`, plans with
`STREAM: 2` on a worktree + `make cms-dev-s2`). Runbook: `scripts/dev-runner/README.md`.

## Roadmap & Todo (local only)

`roadmap/` (functional analyses) and `todo/` (dev-plans, punch lists) are gitignored — operator's local
planning and execution layers, not part of the harness. Conventions live inside those folders.

## Development Standards

Two tiers, split by the knowledge contract — never duplicate a rule across them:

| Tier | Where | Holds |
|---|---|---|
| Public engineering canon | `repos/docs/entirius-docs/src/content/docs/handbook/` (`make clone-docs`, served by `make docs`) | how to write code: `django-module.md` (module layout: models/schemas/services/api), `api-v2/*`, `python-toolchain.md`, `git-flow.md`, `releases.md`, `repo-naming.md`, `makefile.md`, `ci-cd.md`, `language.md`, `licensing.md`, `secret-scanning.md`, `agents-md.md` |
| Internal additions | `~/kloczi_pc/coding/ecomhouse/standardy-rozwoju-oprogramowania/` — the canonical clone, **not** under `repos/`; every `.gitleaks.toml` symlink in this repo and in the module clones resolves into it | registries (`rejestr-*`), gitleaks blocklists + repo templates (`02-workflow/templates/`), agent working convention, migration/cutover procedures, `03-entirius-zeno/` (this harness's program folder), `04-kontrakt-wiedzy/` (the contract itself) |

A review of the open PRs of the org follows `02-workflow/procedura-review-pr.md` in the internal standards repo: idea
check, code review, fixes and tests, docs, merge, release, deploy and an up-to-date docs.entirius.com; `make pr-inventory`
starts and closes it. A platform release (every repo with unreleased changes, the service version as the platform version,
CMS, docs.entirius.com, deploy) follows `02-workflow/procedura-release-platformy.md` in the same repo; between releases
own fix branches merge straight into `develop`, without a PR.

Product architecture decisions are ADRs in `entirius-docs/src/content/docs/architecture/` — not in either list above.
The standards repo is Polish and private (client names); the handbook is English and public.

Never clone a second copy of the standards repo — the client-name blocklist it carries is security-critical
and a duplicate drifts silently. Procedures that reference it expect
`ECOMHOUSE_STANDARDS=~/kloczi_pc/coding/ecomhouse/standardy-rozwoju-oprogramowania` in the environment.

## Conventions

- English only: code, docs, commits, branches, PRs.
- MPL-2.0.
- Git flow: `master` (production) + `develop` (integration); changes land via PR.
- `.gitleaks.toml` is a local symlink to the canonical config (never committed);
  `make check` guards it.
- Default: do not commit — git is the user's call.

## Commit Message Format

**NEVER add `Co-Authored-By: Claude ...` (or any other Claude/Anthropic attribution) to commit messages.**

This overrides the default Claude Code behavior of appending a `Co-Authored-By` trailer. Commit messages MUST contain only the user's authored content — no robot footer, no "Generated with Claude Code" line, no co-author trailer.

Same rule applies to PR descriptions: no `Generated with [Claude Code]` footer.
