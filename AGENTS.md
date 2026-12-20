# AGENTS.md

entirius-zeno: the Docker harness of the Entirius platform. It runs the backend service with PostgreSQL, Redis,
RabbitMQ, Celery and a mail sandbox, plus the storefront and the admin CMS, seeded with the Słoik Chwil demo shop
(`repos/tests/entirius-test-package-1`, selected by `TEST_PACKAGE`). No application code lives here: compose files,
a Makefile, Dockerfiles and scripts. Interface: `make` (`make help` lists every target).

## Commands

| Command | Meaning |
|---|---|
| `make setup` | bare checkout to a seeded baked stack; `DEV=1` = clones, dev mounts, CMS hot reload (`REFS=release\|develop\|<branches>`); `SEED=0`, `EMBED=1` |
| `make init` / `clone` / `clone-tests` | `.env` + `repos/` layout (`RECIPE=<name>`); https clone of the service; of the test package (private) |
| `make clone-repos` / `refresh-repos` | every org repo into its `repos/` group (`CLONE_REF=lock\|develop\|<ref>`, default `master`; needs `gh`); existing clones to the service lock |
| `make build` / `up` / `down` | build the service image from GitHub (`SERVICE_BRANCH`), start / stop the baked stack |
| `make dev` / `link` / `resume` | dev mode: `repos/` mounted, module clones editable-installed; re-link without a restart; back to the `setup DEV=1` state after a Docker restart |
| `make migrate` / `test` / `smoke` / `health` | migrations; service suite on PostgreSQL + migration drift; boot proof; stack health |
| `make module-test MODULE=entirius-django-x` | a mounted module's own pytest suite inside the service container |
| `make seed` / `bdd` / `e2e` | seed the selected test package (`DEMO_ONLY=1`, `SIMULATE=1`); behave suite (`TAGS=@tag`); Playwright e2e (`E2E_ARGS=…`) |
| `make dataset-role ROLE=bdd_channel` | print one dataset role of the package; scripts that need a channel read it this way |
| `make mail` / `mail-look` / `mail-check` | GreenMail sandbox + Mailpit viewer; copy the newest mail into Mailpit; HTML check of every mail type |
| `make toolbox-check` | the AI toolbox answers and exposes only `fake` models (disabled = exit 0) |
| `make pwa` / `cms` / `frontends` / `cms-dev` | storefront (:3100) and admin CMS (:8180) built from GitHub; `cms-dev` = the CMS from the local clone, hot reload |
| `make embed` / `lookup-eval` | image-embedding service (:8097) for lookup; its precision/recall gate |
| `make docs` / `www` | docs portal (:4421) and marketing site (:3200) from their private clones (URLs `DOCS_REPO`, `WWW_REPO` in `.env`) |
| `make schema` / `schema-check` | public OpenAPI specs into `build/openapi/`; diff against the docs clone |
| `make recipe-check` / `recipe-probe` / `stranger-run` | validate a recipe; boot its app set read-only; first run from zero on an isolated second stack |
| `make urls` / `dashboard` / `status` / `logs` / `shell` | live ports and URLs; the Zeno Suite page; debugging |
| `make check` / `clean` | `.gitleaks.toml` link guard; remove containers and volumes (database, model cache) |

Every target with its variables, and the operator scripts (`scripts/crm-walk-data.sh`, PR review, hotfix agent,
dev-runner): `doc/commands.md`. CI (`.github/workflows/ci.yml`) runs
`docker compose -f docker-compose.yml -f docker-compose.dev.yml config -q`, shellcheck, `uvx ruff check docker/`, then
`make init`, `build`, `up`, `migrate`, `health`, and gitleaks.

## Conventions

- English only: code, docs, commits, branches, PRs. MPL-2.0.
- Git flow: `master` (production) + `develop` (integration); changes land via PR.
- Default: do not commit. Git is the user's call.
- No AI attribution in commits or PR descriptions: no `Co-Authored-By` trailer for an agent, no "Generated with" footer.
- `.gitleaks.toml` is a local symlink to the canonical config (never committed); `make check` guards it. Never clone
  a second copy of the repo it links into: its name blocklist is security-critical and a duplicate drifts.
- This repo is public: no client names anywhere; no private hosts, internal plan ids or numbers that drift in
  `AGENTS.md` (Handbook `agents-md.md`).
- Setup, seed and test scripts run on a clean Mac: bash 3.2, Python 3.9, make 3.81, no GNU-only `date` options
  (README § Requirements). `scripts/dev-runner/` and `scripts/pr-review/` may assume GNU sed.
- `.env` is read by make and by compose: plain values, no `$`, no quotes, no spaces around `=`, no inline comments.
- Engineering canon: the Handbook in `repos/docs/entirius-docs/src/content/docs/handbook/` (`make clone-docs`).

## Architecture

```
entirius-zeno/
├── Makefile                 # the interface; includes .env
├── docker-compose.yml       # profiles: infra, service, pwa, cms, docs, www, mail
├── docker-compose.dev.yml   # dev mode: repos/ bind mounts, venv volumes; profiles cms-s2, embed
├── docker-compose.gpu.yml   # GPU (CDI) variant of embed
├── docker/                  # Dockerfile.{service,pwa,cms,docs,www}, entrypoint-dev.sh, settings_local.py, dashboard/
├── recipes/<name>/          # shop (default), catalog, pim, website: apps.txt, queues.txt, seed-profile; resolve.sh
├── scripts/                 # setup.py, clone and refresh, smoke, stranger-run, mail, recipe, schema, toolbox checks
│   └── dev-runner/  hotfix-agent/  pr-review/    # maintainer tooling
├── doc/                     # how-tos and the reference files listed at the end
├── .env.example             # every configurable value; .env is local
├── repos/                   # gitignored clones: py/ django/ services/ tests/ pwa/ docs/ www/
└── roadmap/  todo/          # gitignored local planning and execution layers; conventions inside
```

| Compose service | Host port | Profile | Role |
|---|---|---|---|
| `db`, `redis`, `rabbitmq` | 5532, 6479, 5772 (UI 15772) | infra | `pgvector/pgvector:pg16`, Redis 7, RabbitMQ 3 |
| `service` | 8100 | service | the Django service under test (`SERVICE`), `runserver` |
| `worker`, `worker-bulk`, `beat` | none | service | Celery: the recipe's `queues.txt`; its `bulk-queues.txt` with `-c 1` (exits 0 without one); `CELERY_BEAT_SCHEDULE` |
| `fixtures`, `dashboard` | none, 8200 | service | static HTTP of the test package (in-network); the Zeno Suite page |
| `greenmail`, `mailpit` | 3125 SMTP, 3243 IMAP, 8380 REST; 8125 | service, mail | mail sandbox of the stack; viewer (loopback only) |
| `pwa`, `cms`, `cms-s2` | 3100, 8180, 8181 | pwa, cms, cms-s2 | storefront, admin CMS, second CMS dev server |
| `docs`, `docs-alt`, `www` | 4421, 4422, 3200 | docs, www | docs portal, a second docs branch, marketing site |
| `embed` | 8097 (loopback) | embed | Infinity image embeddings for the lookup module |

- The service refuses to boot without `main/settings_local.py`. Zeno's is `docker/settings_local.py`: baked into the
  image at build, copied into the mounted clone on every dev-mode start. It bridges compose env vars to Django
  settings.
- `make up` runs the image built from GitHub (`SERVICE`, `SERVICE_BRANCH`). `make dev` bind-mounts `repos/` over it;
  named volumes shadow each `.venv`; the entrypoint runs `uv sync --frozen` and editable-installs every clone in
  `repos/py/` and `repos/django/`.
- A recipe names the modules the stack enables (`LOCAL_APPS`), the worker queues and the seed profile.
  `recipes/resolve.sh` reads it for compose, settings and scripts. Unset `RECIPE` = `shop`, every module.
- The test package is bind-mounted read-only at `/entirius/test-package` in `service`, the workers and `fixtures`;
  `make seed`, `bdd` and `e2e` run its scripts.
- Frontend images build from GitHub; only `make cms-dev` (mount) and `make pwa PWA_SRC=local` use `repos/pwa/`.
- The AI toolbox runs outside zeno (`host.docker.internal:8300`) and is off by default.
- Host ports are the standard ones + 100, so local instances on the standard ports keep running.

## Settings

| `.env` variable | Default | Meaning |
|---|---|---|
| `SERVICE` / `SERVICE_BRANCH` | `entirius-service-volkanos` / `develop` | service repo; branch or tag baked into the image |
| `RECIPE` | unset = `shop` | written once by `make init RECIPE=<name>` |
| `TEST_PACKAGE` | `entirius-test-package-1` | directory under `repos/tests/` used by seed, bdd, e2e and the mounts |
| `PWA_CHANNEL` / `CMS_LEADS_CHANNEL` | `sloik-pl` / `sloik-firmy` | channel of the storefront and the CMS; channel of the CMS CRM panels |
| `AI_TOOLBOX_ENABLED` | `0` | `1` plus the `AI_TOOLBOX_*` values switch the AI features on |
| `ACCESS_GATE_MODE` | `enforce` | access gate of the service: `enforce` \| `observe` \| `off` |

All values: `.env.example`. Dev logins (public defaults, local stack only): `admin` / `admin123` (Django admin,
CMS); staff role users `viewer`, `editor`, `manager`, `accessadmin`, `norole` with `<username>123`; PostgreSQL
`entirius` / `entirius-dev`; RabbitMQ `guest` / `guest`; GreenMail `sandbox` / `sandbox`.

## Testing gates

- Canonical run: `make seed`, then `make bdd`, on a fresh database. The seed needs `worker` up and `make mail`;
  with the toolbox enabled, `make toolbox-check` green first.
- A scenario tagged `@oneshot` consumes a seeded row and fails on a database a full run has used.
  `make bdd TAGS=-@oneshot` is the part that may be repeated.
- Expected result of every gate: `doc/baselines.md`. A number comes from a run, never from a calculation;
  re-measure after a change to the package and update that file. Lookup order: `seed` → `bdd` → `lookup-eval`.

## Fix ownership

Zeno is the harness. Most bugs found here are fixed elsewhere:

| Symptom | Fix in |
|---|---|
| Storefront behavior/UI | `entirius-pwa-storefront` |
| Admin CMS behavior/UI | `entirius-pwa-cms` |
| API/service behavior | the module repo (`entirius-django-*`, `entirius-py-*`) or the service repo (`SERVICE`) |
| BDD steps, fixtures, e2e, seed, the demo dataset | `entirius-test-package-1` |
| Makefile, compose, images, docs | here |

Each clone under `repos/` is its own git repository with its own `AGENTS.md`: read it before changing that repo.

## Gotchas

- `make dev` exits 0 even when the service failed to start. The truth is in `docker compose logs service`.
- The seed names its failed phase on the last line: `SEED FAILED (exit N) during: <step>`.
- Edit `docker/settings_local.py`, never `main/settings_local.py` in the clone (overwritten on every dev start).
  Then `docker restart` service, worker, worker-bulk and beat: `make dev` leaves unchanged containers alone.
- Mounts and env values are fixed when a container is created. A changed `TEST_PACKAGE`, `ACCESS_GATE_MODE` or a
  new mount (`recipes/`) needs `make dev` (`make up` for the baked stack); a restart keeps the old ones.
- Celery has no autoreload: restart `worker` and `worker-bulk` after a change to task code.
- Scripted `docker compose` MUST pass `--profile infra --profile service`: without profiles `ps -q` resolves nothing.
- A variable for one run goes on the command line (`make build SERVICE_BRANCH=v4.1.0`). The Makefile includes
  `.env`, so `.env` beats an environment variable.
- After a pull compare `.env` with `.env.example`: an old `.env` keeps values the new tree no longer seeds
  (`PWA_CHANNEL`).
- An isolated stack is a separate checkout (`ZENO_STACK=s2 make init` there), never a second `.env` here. A checkout
  without its own `.env` resolves to the main project: `make down` or `clean` there hits the main stack.
- Never switch `RECIPE` on the main stack. Measure a recipe with `make stranger-run RECIPE=…`.
- Storefront config is baked at image build: a changed `SERVICE_PORT`, `PWA_*`, `CHECKOUT_API_KEY`,
  `AGREEMENTS_API_KEY` or `STOCK_ALERTS_API_KEY` needs `make pwa` again.
- Channels: the frontends serve `sloik-pl`; BDD runs on `sloik-eu` (role `bdd_channel`) and the hidden `sloik-bdd`;
  the CMS CRM panels follow `CMS_LEADS_CHANNEL`. A CRM walk or `make e2e-accept` needs
  `make cms-dev CMS_LEADS_CHANNEL=$(make -s dataset-role ROLE=bdd_channel)`.
- The stack sends mail to GreenMail and BDD reads GreenMail. Mailpit only gets copies (`make mail-look`) and is
  emptied by every copy.
- A stack pointed at a real toolbox spends money on every BDD and e2e run. `make toolbox-check` is red by design
  then; switch back to the fake models first.
- Ten wrong passwords for one user on `api/token/` block that user from that address for 15 minutes. A probe with a
  stale password locks `admin` out of the CMS and BDD; a seed keeps the counters.
- The lookup image layer MUST point at Infinity's `/embeddings_image`, never `/embeddings`: the text route answers
  200 and collapses every photo onto one vector. `manage.py lookup_doctor` catches it.

The rest, by area (seed and package, storefront and checkout, mail, toolbox, CRM, beat and queues, access, lookup):
`doc/gotchas.md`.

## Reference docs

| File | Read it when |
|---|---|
| `doc/commands.md` | you need a target's variables, or a target or script not listed above |
| `doc/gotchas.md` | you touch one of its areas, or a run fails in a way the list above does not explain |
| `doc/baselines.md` | you judge or re-measure a seed, BDD, e2e, mail-check, stranger-run or lookup-eval result |
| `doc/maintainers.md` | you run the dev-runner or the hotfix agent, review PRs, release, or look for the standards |
| `doc/howto-develop.md` | you change a module or the service with the stack around it |
| `doc/howto-test.md` | you verify the platform: first run, seed, BDD, lookup, mail, troubleshooting table |
| `doc/howto-test-leads-crm.md` | you guide a test round of the CRM |
| `scripts/dev-runner/README.md`, `scripts/hotfix-agent/README.md` | you operate those loops (runbooks) |
| `recipes/<name>/README.md` | you need to know what a recipe enables |
