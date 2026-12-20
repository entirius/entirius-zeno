# Gotchas

Traps of the harness, by area. The ones every session needs are in [AGENTS.md](../AGENTS.md#gotchas); read the area
you are about to touch, or the one a failing run points at. Commands: [commands.md](commands.md); expected results:
[baselines.md](baselines.md); symptom tables: [howto-test.md](howto-test.md#troubleshooting),
[howto-develop.md](howto-develop.md#troubleshooting).

## Where errors hide

- `make dev` exits 0 even when the service failed to start — truth is in `docker compose logs service`.
- Seed names its failed phase at the end of output: `SEED FAILED (exit N) during: <step>`. Its checks print `SEED CHECK OK`,
  `OVERLAY OK`, `OVERLAY MODULES OK`, `DEMO MODULES OK`, `CONTENT OK`; a difference is one `<NAME> MISMATCH …` line (`SEED CHECK`,
  `OVERLAY`, `OVERLAY MODULES`, `DEMO MODULES`, `CONTENT`). A `skipped:` line is a named skip, counted in the `SEED OK` summary.
- Right after a dev start the dashboard may report baked mode — venv still syncing; rerun `make dashboard`.

## Stack and dev mode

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
- Edit `docker/settings_local.py`, never `main/settings_local.py` in the clone — the
  entrypoint overwrites it on every dev start.
- `make dev` leaves running containers alone when compose sees no change: after editing `docker/settings_local.py`
  run `docker restart` on service, worker, worker-bulk and beat, so the entrypoint copies the file again.
- Mounts and env values are fixed when a container is created: the test package, `recipes/`, `ACCESS_GATE_MODE`.
  After a pull that adds a mount, or after changing such a value, run `make dev` (`make up` for the baked stack); a
  restart keeps the old ones. A container created before the `recipes/` mount existed logs
  `WARNING: /entirius/recipes is not mounted` and keeps the settings it has.
- The dev-mode workers run your mounts, but Celery has no autoreload — restart `worker` and
  `worker-bulk` after module changes that affect tasks.
- Scripted `docker compose` here MUST pass profiles — without them `ps -q` resolves
  nothing (services depend on `db` from the `infra` profile).
- `make clone-tests` before `make up` — the test-package checkout is bind-mounted into
  three containers.
- A variable for one make run goes on the command line (`make build SERVICE_BRANCH=v4.1.0`): the Makefile includes
  `.env`, so `.env` wins over an environment variable (`SERVICE_BRANCH=v4.1.0 make build` builds `.env`'s branch).
- The operator's `.env` beats the defaults of a new tree: a `.env` made from an older `.env.example` keeps its
  old `PWA_CHANNEL`, and the storefront and CMS then serve a channel the seed does not create. Compare it
  with `.env.example` after a pull.
- A recipe is chosen at `make init` and lives in `.env`; measure recipes on an isolated stack
  (`make stranger-run RECIPE=…`), never by switching the main stack.
- An isolated stack is a separate checkout: `ZENO_STACK=s2 make init` there, never a second `.env` here. A checkout
  without its own `.env` resolves to the main project name — `make down` / `clean` there would hit the main stack.
- Postgres is `pgvector/pgvector:pg16`: it ships `vector`, `pg_trgm`, `unaccent`; module migrations create them.
  A data volume created by the `postgres:16-alpine` image still opens (same major), but the collation changed from
  musl to glibc: run `REINDEX DATABASE entirius` once on such a volume.
- Ten wrong passwords for one user on `api/token/` block that user from that address for 15 minutes — a probe
  with a stale password locks `admin` out of the CMS and BDD too. A seed keeps the counters (Redis): a BDD run
  that answers 429 on `api/token/` in every scenario met them — wait, or clear `auth:fail:*` in the service's cache.
- `api/schema/` is public in zeno only through `API_SCHEMA_PUBLIC = True` in `docker/settings_local.py`; the
  service default is staff-only. `DRF_NUM_PROXIES = 0` there (no proxy, `REMOTE_ADDR` only); unset fails `check --deploy` with `volkanos.E001`.
- `make schema` refreshes `main/settings_local.py` in the service container when `docker/settings_local.py` changed;
  spectacular warnings are in `build/openapi/*.log`.

## Test package and seed

- The test package is `TEST_PACKAGE` (`.env`, default `entirius-test-package-1`), a directory under `repos/tests/`. The mounts
  of the service, worker and `fixtures` containers follow it, and a mount is fixed when the container is created: a changed
  value needs `make dev` (`make up` for the baked stack), and `docker restart` of `beat`, which mounts no package but reads
  `settings_local.py`. The seed refuses a stack that mounts another package (identity probe, before anything is dropped).
  `make clone-tests` clones `github.com/entirius/$TEST_PACKAGE` over https; the repository is private, so it needs
  credentials, and `make stranger-run` (no credentials by design) needs `TESTS_FROM=local`.
- Layers: `make seed` loads `PACKAGE_LAYERS`, default `demo,test-overlay`; `DEMO_ONLY=1` is `demo` alone, the shop without
  the BDD edge data. The BDD suite needs both layers and stops on a demo-only seed. `SIMULATE=1` adds the simulated history.
- The seed's warehouse backfill runs with QMS's Matrix receiver (`qms.matrix_enqueue`) disconnected: connected, it would queue
  one read-model fill per product (about 500, half an hour); the seed check rebuilds the read model once anyway. The seed
  stops when the receiver is not there.
- Feed URLs pointing at the `fixtures` container need the SSRF escape hatches in
  `docker/settings_local.py` (`SUPPLIER_BLOCK_PRIVATE_HOSTS` / `ATLAS_BLOCK_PRIVATE_HOSTS`). The demo market's feeds are read from
  `DEMO_FEEDS_BASE_URL` (a variable of the `make seed` environment, default the `fixtures` host); when the first feed does not answer,
  the seed prints one `skipped: demo market (…)` line for the whole market and goes on.
- Seed creates the staff role users `viewer`, `editor`, `manager`, `accessadmin` (Administrator) and `norole` (staff,
  no role), password `<username>123` (dev defaults), and imports the legacy fixture API keys as access tokens
  (`access_import_legacy_keys --report`, then `--check`). `norole` is role-less only on a seeded DB — migration 0002
  grants Manager to staff that exist at migrate time.
- `@access` and `@access-security` are re-runnable, not one-shot, but need a seed with those users.
- First `make e2e` needs `uv run --extra e2e playwright install chromium` in the
  test-package clone (`repos/tests/$TEST_PACKAGE`, host side).

## Channels

- Channels: the frontends serve the demo channel `sloik-pl` (`PWA_CHANNEL`); the BDD suite runs on `sloik-eu` (role
  `bdd_channel`) and the hidden `sloik-bdd`; the CRM panels of the CMS follow `CMS_LEADS_CHANNEL` (`sloik-firmy`, the demo CRM
  of role `crm_channel`; the suite's CRM test data is on `sloik-eu`, so `crm-walk-data.sh` and `make e2e-accept ACCEPT=leads-*`
  need `make cms-dev CMS_LEADS_CHANNEL=$(make -s dataset-role ROLE=bdd_channel)`, and `make cms-dev` alone takes you back). The CMS e2e select their channel themselves (`select_cms_channel`, `E2E_CMS_CHANNEL`); the
  storefront e2e use the one the storefront is built for. `ZENO_CHANNELS` in `docker/settings_local.py` lists every channel
  with a mail configuration and stock-alert links; a package with a channel not listed there needs it added.
- A v2 cart carries a language (`language_code`): the storefront sends the page language with every cart write, and checkout
  stores it only when the checkout channel's `languages` list has it (the default language always counts), else the channel
  default. A package with a storefront language missing from that list gets method names in the default language.

## Storefront and checkout

- Storefront config is baked at image build: a changed `SERVICE_PORT`, `PWA_CHANNEL`, `CHECKOUT_API_KEY` or any
  `PWA_*` (`PWA_LANGUAGES`, `PWA_DEFAULT_LANGUAGE`, `PWA_CURRENCIES`, `PWA_DEFAULT_CURRENCY`, `PWA_MENU_URL_KEYS`) needs
  `make pwa` again. The defaults are the Słoik Chwil demo shop; another package needs its own channel, checkout key
  and menu `url_key`s.
- The storefront is built with two country profiles (`docker/Dockerfile.pwa`), both on the one channel `PWA_CHANNEL`:
  `default` (no prefix; languages `PWA_LANGUAGES` = `pl,en`, default `pl` picked by the `lg` cookie; PLN only) and `pl`
  (addresses under `/pl/`, Polish, PLN), so the Polish pages have addresses of their own with hreflang and sitemap
  entries. A storefront unit or e2e test that names another profile (`uk`) or another currency does not hold here.
- The same `AGREEMENTS_API_KEY` is baked as the storefront's agreements key (`API_AGREEMENTS_KEY`): without it the
  agreements a guest accepts at checkout and at registration are not recorded.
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
- Sign-ups and password resets are throttled at 200 an hour per address here (`docker/settings_local.py`; the service
  default is 10): one storefront e2e run signs up about six accounts.
- `SHOW_INVALID_GRATIS = True` (`docker/settings_local.py`; off by default in checkout): a cart below a gift rule's tier lists the
  rule as not yet available with the amount missing, which the storefront shows as "add PLN … more to get a gift". The demo gift
  (`PREZENT150`) is offered from 150 PLN measured after codes; a gift rule needs a code and is never automatic.
- Three `@order-mail` scenarios (online payment unpaid, confirmed by an admin, canceled unpaid) pay by checkout's test gateway
  (provider `test_gateway`: counts as an online gateway, never calls a payment provider, moves no money). Checkout allows it only
  with `CHECKOUT_TEST_GATEWAY = True` (`docker/settings_local.py`) and `ENVIRONMENT` one of `development`, `local`, `test`; the
  package seeds one such method on the hidden `sloik-bdd` channel and its overlay check fails the seed if another channel has one.

## Mail

- Mailpit is for looking only: the stack sends to GreenMail and BDD reads GreenMail; Mailpit gets copies from
  `make mail-look` and is emptied by every copy.
- GreenMail is purged by seed, not by scenarios — a scenario that needs an empty mailbox purges in its own
  `Background` (`Given the sandbox mailbox is empty`); never rely on scenario order.
- The CRM has two communicator mailboxes, created by the seed (overlay fixture `87-communicator.nk.yaml`, owners by the hook
  `76-crm.py`, on `sloik-eu`): `manager`'s
  (`sales1@greenmail.test`, the channel default, GreenMail login `sandbox`) and `editor`'s (`sales2@greenmail.test`,
  login `sales2`, a declared GreenMail user). Mail of a company leaves from its owner's mailbox, else the default one.
  Mailboxes always speak TLS, which GreenMail offers only on SMTPS 3465 with a self-signed certificate: the mailboxes
  point there and `docker/settings_local.py` sets `GreenMailBackend`, which skips certificate checks for the
  `greenmail` host only. The channel stays in sandbox mode, so every mail still lands in `sandbox@greenmail.test`.
- `COMMUNICATOR_UNSUBSCRIBE_BASE_URL` is the service of the stack (`http://localhost:${SERVICE_PORT}`, compose passes
  it): every outbound mail carries the one-click unsubscribe headers and link. Empty = no link, no headers.

## AI toolbox

- With the toolbox enabled it must be up before seed (`make toolbox-check` green); with `AI_TOOLBOX_ENABLED=0` seed
  and BDD run without it and skip `@needs-toolbox`. It runs outside zeno (its own repo,
  `runserver 0.0.0.0:8300`), containers reach it as `host.docker.internal`.
- The toolbox client `zeno-test` needs the tools `django_ai_completion`, `django_ai_translator` and `django_ai_tracker`
  and the translator fixture (toolbox `docs/deploy-notes.md`). Without them `make toolbox-check` stays green, but every
  CMS page logs a 503 from `usage/month/` and the translation screens a 502, which fails the CMS e2e error collector. `make e2e` passes `TOOLBOX_URL` (from `AI_TOOLBOX_BASE_URL`, `host.docker.internal` read as
  `localhost`) to the AI Studio browser tests; on toolbox 0.2.1 nine of them fail (the fake provider answers text to a JSON schema,
  no `/api/ai-media/`) and two skip (no `/api/ai-seo/`), `docs/e2e-ai-studio.md` of the package. Toolbox 0.5 is expected to pass them.
- `@toolbox-down` simulates an outage with communicator `test/toolbox-outage/` (`AI_TOOLBOX_TEST_SWITCH` in
  `docker/settings_local.py`); the switch lives in Redis and expires after 15 min — a stack whose AI calls all fail
  with `ToolboxConnectionError` while the toolbox is up has the switch on. Beat retries transiently failed drafts and
  intel analyses every 10 min once the toolbox answers.
- Pointing the stack at a real (paid) toolbox: swap `AI_TOOLBOX_BASE_URL` / `AI_TOOLBOX_API_KEY` in `.env` and
  `make dev`; `make toolbox-check` is red by design then (a real model is enabled), and e2e/BDD runs cost money —
  switch back to the fake toolbox for them.

## CRM and leads

- Reply classes come through communicator's development endpoint `test/ingest-reply/` (`intent`, `confidence`,
  `return_date`): the fake toolbox has no reply-class answer and no reply class profile is seeded, so `@crm` passes
  with `AI_TOOLBOX_ENABLED=0` as well.
- The seed leaves the follow-up sequence's `autostart` off: switched on for the whole channel it gives every first
  mail of the older features a follow-up sequence. The `@crm` scenarios switch it on and off themselves.
- The CMS shows the CRM screens only when munin reports leads and communicator at 0.5.0 or later
  (`isModuleAtLeast`); munin reads the installed package version (`__version__`), so a mounted clone that is not on
  `develop` (0.4.x) hides them.
- Live sending exists only in production (`channel_service.live_allowed`), so the beat never runs communicator's
  automatic pause here; `@crm` runs the health check once in the service container on the channel set to live in
  memory.

## Beat and queues

- The beat does not run the back-in-stock check here (`docker/settings_local.py` leaves `stock-alerts-check` out): on a
  five-minute schedule it fired into SA-6 of `@stock-alerts` (alerts in waves) and sent the third wave early. The suite
  and the storefront e2e run the check themselves; after a restock by hand in the CMS run it once:
  `docker compose --profile infra --profile service exec service python manage.py shell -c "from django_stock_alerts.tasks.check import check; print(check())"`.
- Enrichment runs go through a work queue: a run is planned into units (`enrichment.plan_task`), workers claim them
  with a lease (`enrichment.consume`), and beat runs `enrichment.reap` every minute (expired leases back to the queue,
  stale-queue and failure alerts). A run spawned while `worker` / `worker-bulk` are down waits in RabbitMQ and runs
  once they are up. Logs: `docker compose logs worker worker-bulk | grep event=`.

## Access gate

- The access gate runs in the baked stack and in dev mode: access ships in the service lock since service 4.0.0.
  In dev mode `django_access` is on in `enforce`; the mode comes from `.env` `ACCESS_GATE_MODE` (`enforce` |
  `observe` | `off`) through compose — a changed value needs `make dev` (a restart keeps the old env). Staff see it
  as `gate_mode` in `GET api/access/v2/me/`.

## Lookup and embeddings

- The lookup image layer MUST point at Infinity's `/embeddings_image`, never `/embeddings`
  (`LOOKUP_EMBEDDING` in `docker/settings_local.py`). Both exist and both answer 200; the text route embeds an image
  data URL as a *string*, and since every photo shares the `data:image/jpeg;base64,` prefix they
  all collapse onto one vector: image blocking dies silently, with nothing in the logs. Symptoms: the image leg's
  `recall@20` falls to about a third of its baseline, and its results look random (identical vectors leave the search
  resolving ties by traversal order). With real vectors the leg is deterministic: fresh seeds return the same number.
  `manage.py lookup_doctor` is the handshake that catches it; the measurement behind the rule is in the comment above
  `LOOKUP_EMBEDDING`.
- `make embed` GPU variant needs the GPU visible to Docker via CDI (`/etc/cdi/nvidia.yaml`,
  generated with `nvidia-ctk cdi generate`; regenerate after a driver update). Without the spec `make embed`
  falls back to CPU. First start downloads `EMBED_MODEL` (minutes) into the `hf_cache` volume — `make clean`
  deletes it; the healthcheck allows 5 min.
