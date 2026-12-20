# Command reference

Every `make` target and operator script of the harness, with its variables. `make help` prints the one-line version;
the everyday subset is in [AGENTS.md](../AGENTS.md#commands). First steps: [howto-test.md](howto-test.md) and
[howto-develop.md](howto-develop.md).

A variable for one run goes on the command line (`make build SERVICE_BRANCH=v4.1.0`): the Makefile includes `.env`,
so `.env` wins over an environment variable.

## Setup and clones

| Command | Meaning |
|---|---|
| `make setup` | one command to a seeded baked stack: prerequisites, test package, build, up, mail, frontends, toolbox check (disabled = fine, enabled and broken = DEGRADED, never fatal), seed; `DEV=1` = clones + dev mounts + CMS hot reload (`REFS=release\|develop\|<feature branches>`, `SETUP_DRY=1`); `EMBED=1`, `SEED=0`; `RECIPE=<name>` on a fresh checkout picks the recipe (without `django_matrix` only the CMS is started); `--dry-run` on `scripts/setup.py` prints the steps |
| `make init` / `clone` | bootstrap `.env` (`RECIPE=<name>` is written into a new one) + https clone of the service under test; `ZENO_STACK=s2 make init` in a separate checkout writes the `.env` of an isolated second stack (project `entirius-zeno-s2`, every host port +`ZENO_PORT_OFFSET`, default 1000) |
| `make clone-repos` | https clones of every repo of the `entirius` org into the `repos/` groups (`gh` lists the org); existing clones are left alone. Default ref: `master`. `CLONE_REF=lock` checks the modules out at the version tags of the service `uv.lock` (what `make setup DEV=1` uses), `CLONE_REF=develop` or `CLONE_REF=<ref>` puts every repo on that ref |
| `make refresh-repos` | update existing clones: the service to `SERVICE_BRANCH`, the modules to the `uv.lock` tags (detached HEAD); dirty clones are skipped; in dev mode restart the service afterwards |
| `make clone-tests` | clone the selected test package (`TEST_PACKAGE`, default `entirius-test-package-1`) into `repos/tests/`; the repository is private, so https needs credentials |

## Stack

| Command | Meaning |
|---|---|
| `make build` / `up` / `down` | build image (`BUILD_ARGS="--no-cache --pull"` = cold build; also on `pwa` / `cms`), start/stop the stack (service, worker, beat) |
| `make up-infra` | infrastructure only (postgres, redis, rabbitmq) |
| `make dev` / `link` | dev mode: mount `repos/`, editable-install module clones; `link` re-links in service and workers without a restart |
| `make resume` | after a Docker restart, back to the state of `make setup DEV=1`: `dev`, `mail`, `cms-dev`, storefront from its container ("no container" and "failed to start" are told apart), `embed` when its container exists, toolbox checked only (says how to start it), `health`; the data stays |
| `make migrate` / `test` / `health` | migrations, service test suite (postgres) with the migration drift check, stack health |
| `make smoke` | boot proof: migrations, system check, admin + API over HTTP, session login with the dev-only superuser `zeno-admin` |
| `make module-test MODULE=x` | a mounted module's own pytest suite (`repos/django/x`) inside the service container; installs the module's `test` extra first (the next `make dev` sync drops it) |
| `make urls` / `dashboard` | ports/URLs of running services from live containers (auto after `up`/`dev`); regenerate the Zeno Suite page |
| `make shell` / `logs` / `status` | debugging |
| `make check` | guard: the canonical `.gitleaks.toml` is linked here and in every clone under `repos/` that gitignores it |
| `make clean` | remove containers and volumes |

## Seed and test suites

| Command | Meaning |
|---|---|
| `make seed` | seed the DB with the selected test package (needs the `worker` container up). `DEMO_ONLY=1` (= `PACKAGE_LAYERS=demo`, no BDD overlay; default `demo,test-overlay`), `PACKAGE_LAYERS=<list>` and `SIMULATE=1` (18 months of simulated history as the last step: the shop, and phases `leads`, `consents`, `notifications`, `market`; package README § Simulated history) |
| `make bdd` | behave suite of the package against the running service (`TAGS=@tag`; `TAGS=-@oneshot` = the re-runnable part) |
| `make e2e` | Playwright e2e of the package (storefront + CMS) against the running frontends; `E2E_ARGS=<pytest targets>` (default `e2e/`), `E2E_DEVICE="iPhone 14"`; passes `TOOLBOX_URL` (from `AI_TOOLBOX_BASE_URL`, `host.docker.internal` read as `localhost`) and `SERVICE_CONTAINER` |
| `make dataset-role ROLE=<role>` | prints one dataset role of the selected package (`ROLE=bdd_channel` = `sloik-eu`; a list is comma-joined); the scripts that need a channel (`crm-walk-data.sh`, `dev-runner/accept.sh`) read it this way, `CHANNEL=<idx>` overrides |
| `make e2e-funnel` / `e2e-accept` | leads funnel e2e twice (`E2E_DEVICE="iPhone 14"`, then desktop); AI-tester acceptance run (ux-tester role, needs `make runner-init`; report in `.runner/accept/<ts>/`; `ACCEPT=leads-funnel`, `leads-crm` (phone), `leads-crm-desktop`, `leads-crm-admin`, `ai-studio`) |
| `scripts/crm-walk-data.sh` | data for a walk through the CRM: fresh seed, one `@crm` run, six tasks for `manager`, send window open all day (`SEED=0` keeps the database); runs on the package's `bdd_channel` (`sloik-eu`; start the CMS on it: `make cms-dev CMS_LEADS_CHANNEL=$(make -s dataset-role ROLE=bdd_channel)`), the tasks go to the seeded companies `Example Shop 2` to `4`; stops first when the toolbox is enabled but not answering, warns when it is disabled (no drafts for part A); the walk itself is `doc/howto-test-leads-crm.md` |
| `make lookup-eval` | precision/recall of the lookup engine on the test package's labelled pairs (needs a fresh `make seed`) |
| `make scale-catalog` / `search-bench` | a PIM channel `sloik-scale` shaped like a large production catalogue (default 8000 products, 14 languages, 168 000 attribute rows, ~1.7 GB of text; invented brands, `SCALE_PRODUCTS`, `SCALE_LANGS`, `SCALE_TEXT_MB`, `SCALE_RESET=1` rebuilds, `SCALE_PRODUCTS=0 SCALE_RESET=1` removes), and the timing of the CMS product search on it (wall, queries, COUNT time, EXPLAIN ANALYZE of the slowest query; `BENCH_TERMS`, `BENCH_RUNS`, `BENCH_EXPLAIN=0`); both run the test package's `devtools/` in the service container, so dev mode measures the mounted PIM clone; written with bulk inserts (no signals, Matrix, lookup or gaps); a `make seed` drops it with the database, remove it before a BDD run on the same one |
| `make stranger-run` | the first run from zero on an isolated second stack, every step timed into one JSON: a clone of this tree in `.runner/stranger/`, no SSH, no `gh`, no `uv`, cold `make setup`, checks, cached re-run, teardown, then the service alone with `uv` (`ZENO_STACK=s2`, `ZENO_PORT_OFFSET=1000`, `STRANGER_BRANCH`, `BUILD_ARGS`, `RECIPE`, `TESTS_FROM=local` = this tree's test-package clone instead of GitHub, `BDD=1` = `make bdd` after the checks, never fatal, `KEEP=1`, `SERVICE_ONLY=0`, `STRANGER_SERVICE_BRANCH=release/X.Y.Z` = build that service branch's lock, `OUT`, `STRANGER_DIR`); built from the service lock (access included since service 4.0.0) |
| `make recipe-check` / `recipe-probe` | a recipe (`RECIPE=shop`) against the service's `modules.yaml`: known apps, requirements present and in order, core modules, queues, seed profile; `recipe-probe` boots that app set inside the running service container (system check, URL conf, every module imported), read-only |

## Mail, toolbox, embeddings

| Command | Meaning |
|---|---|
| `make mail` | GreenMail mail sandbox (SMTP :3125, IMAP :3243, REST :8380), where every mail of the stack lands, and the Mailpit viewer next to it (UI + API :8125, SMTP :1125, loopback only); waits for both |
| `make mail-look` / `mail-check` | copy the newest GreenMail messages (`MAIL_LOOK_LIMIT`, 50) into an emptied Mailpit and print its URL; `mail-check` sends one sample of every `django_email` type in every language to its own mailbox and checks only that one (`MAIL_CHECK_SEND=0` = no samples, the newest messages of every mailbox), red when Mailpit's HTML check finds a feature some mail client does not support for a message whose subject matches `MAIL_CHECK_SUBJECT` (regex, default every message), unless `scripts/mail-check-allowlist.txt` names it with a reason |
| `make toolbox-check` | AI toolbox (outside zeno, `AI_TOOLBOX_*` in `.env`) answers for the test channel and exposes only `fake` models; red on any real model; `AI_TOOLBOX_ENABLED=0` → reports disabled, exit 0 |
| `make embed` | image-embedding service (Infinity, :8097, loopback only) for the lookup module; GPU auto-detected, `EMBED_GPU=0/1` forces; `make dev` keeps it in the stack when it is up |

## Frontends, docs, site

| Command | Meaning |
|---|---|
| `make pwa` / `cms` / `frontends` | storefront (:3100) and admin CMS (:8180), each built from its GitHub repo (`PWA_BRANCH`, `CMS_BRANCH`, default `develop`); `make pwa PWA_SRC=local PWA_BRANCH=<branch>` builds the commits of `repos/pwa/entirius-pwa-storefront` |
| `make cms-dev` | admin CMS served from `repos/pwa/entirius-pwa-cms` with hot reload |
| `make cms-dev-s2` | second CMS dev server (:8181) from the worktree `repos/pwa/entirius-pwa-cms-s2` (dev-runner stream 2) |
| `make docs` / `clone-docs` | docs portal (:4421, Astro hot reload) from `repos/docs/entirius-docs`, a private clone (URL: `DOCS_REPO` in `.env`; empty and no clone = stops with one line), not built from GitHub; `make docs-alt DOCS_ALT_BRANCH=x` runs a second branch on :4422 |
| `make docs-screens` | CMS screenshots for the docs how-tos, captured from the dev CMS (English, dark, 1280 × 800) by the CMS clone's `tests/docs/` project into `DOCS_SCREENS_REPO` (a docs checkout, default `repos/docs/entirius-docs`) `src/assets/screens/<guide>/`; `GUIDE=<name>` runs one guide, `DOCS_SCREENS_OUT` overrides the folder; needs `make cms-dev`; captures write to the live database |
| `make www WWW_BRANCH=x` | marketing site entirius.com (:3200, Next.js hot reload) from `repos/www/entirius-react-www-<branch>`, a private clone (URL: `WWW_REPO` in `.env`; empty and no clone = stops with one line) |

## API schema

| Command | Meaning |
|---|---|
| `make schema` / `schema-check` | public OpenAPI specs from the running service into `build/openapi/` (admin / storefront, v2 only, tag groups; `schema-admin` and `schema-storefront` write one each); `schema-check` diffs them against the docs clone (`SCHEMA_DOCS`, default `repos/docs/entirius-docs/public/openapi`), exit 1 on drift or when the published `info.version` is not `service` in the docs' `platform.json`. Specs for docs.entirius.com come from a stack built from the release tag (`make build SERVICE_BRANCH=vX.Y.Z`, `make up`), never from dev mounts |

## Maintainer tooling

Process and limits: [maintainers.md](maintainers.md).

| Command | Meaning |
|---|---|
| `make pr-inventory` | PR review inventory: main clones off their upstream, every open PR of the `entirius` org (author team/external/bot, base, size, CI, mergeable, age), public docs drift (docs.entirius.com spec and demo-api `info.version`, latest service and CMS releases against the docs' `platform.json`); `SYNC=1` first puts every clean clone on `develop` level with origin, leaves dirty ones, ones with commits origin lacks and ones whose origin has no `develop` (the clone keeps its branch), never touches worktrees |
| `scripts/pr-review/merge-train.py <clone> <owner/repo> <pr>[:team] …` | phase 6 of a PR review: merges reviewed PRs into `develop` one by one (merge `develop` into the PR head, CHANGELOG conflicts joined under one heading, any other conflict stops it; push over https, wait until the PR head is the pushed commit and its checks are green, approve `:team` PRs, merge commit); worktrees in `~/.cache/pr-review/train/`, never `/tmp` |
| `scripts/pr-review/merge-direct.sh <clone> <owner/repo> "<summary>" <branch> …` | own fix branches straight into `develop`, no PR (worktree from `origin/develop`, `--no-ff` merge with the summary in the body, CHANGELOG-only conflicts joined by section, module suite when develop moved, push, check `origin/develop`); `PUSH_URL=git@github.com:entirius/<repo>.git` for a commit that touches `.github/workflows` |
| `scripts/pr-review/release-module.sh <clone> <owner/repo> <version> [<dist>]` | one Python package release per Handbook `releases.md`: `chore: release` on develop (version, `__version__`, CHANGELOG heading, `uv lock --no-cache`, the module suite), PR to master after `lint` + `test` pass, merge, tag, GitHub release from the CHANGELOG section, wait for PyPI; `PRE='<shell>'` runs in the release worktree before the lock (floors, dropping `[tool.uv.sources]` git entries); `DISPATCH=1` for repos whose workflows run only by `workflow_dispatch` (communicator, leads, siteintel, notifications, googlechat, todo): `ci.yml` on develop gates the PR, `publish.yml` is dispatched on the tag; a repo without `master` needs it created first (Handbook) |
| `make hotfix-agent` / `hotfix-once` / `hotfix-status` / `hotfix-stop` | CMS hotfix agent: takes issues from the internal tracker (New/To Do, unassigned or ours), fixes them through the dev-runner on a `hotfix/<issue>` worktree (`repos/pwa/entirius-pwa-cms-hotfix`, from `origin/master`) and releases the next patch version on GitHub; max 3 releases/day, $25/issue; `hotfix-once` = one tick in the foreground; runbook `scripts/hotfix-agent/README.md` |
| `make runner-init` / `runner-test` / `runner-dry` / `runner-once` / `runner-loop` / `runner-status` / `runner-stop` | the dev-runner over `PLANS=<dir>` (required, no default; `STREAM=2` for a second loop): role profiles, mock suite (zero tokens), dry pick, one tick, loop, status, stop; runbook `scripts/dev-runner/README.md` |
