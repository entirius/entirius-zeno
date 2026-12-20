# Green baselines

The expected result of every gate of the harness. Read it before you judge a seed, BDD, e2e, mail-check, stranger-run
or lookup-eval result, and update it when you re-measure. Every number comes from a run, never from a calculation.
Commands: [commands.md](commands.md); what makes a run red for other reasons: [gotchas.md](gotchas.md).

## Measured on

Measured on the Słoik Chwil package (`entirius-test-package-1`, dev mode, modules on `develop`, AI toolbox 0.2.1 with fake
models): the seed and `make bdd` @ 1351d04 on an image of service 5.1.0; the two `make e2e` rows @ fb8bc6a; `TAGS=-@oneshot`, `@crm` and `@order-mail` @ 9deaaa1; the
other rows @ 2a03931 (before four scenarios that waited for module fixes were unblocked; a row says so where its number
depends on them). Every number comes from a run, never from a calculation; re-measure after a change to the package.

## Gates

| Gate | Expected | Takes |
|---|---|---|
| `make seed` (fresh stack, `worker` up, `make mail`) | `SEED OK`, 1 skipped (Simulated History), 0 warnings; `CONTENT OK`, `DEMO MODULES OK`, `OVERLAY OK`, `OVERLAY MODULES OK`, `SEED CHECK OK` (measured 2026-12-12, service 5.1.0) | ~15 min (914–928 s) |
| `make seed SIMULATE=1` (as above; adds the simulated history as the last step) | `SEED OK`, 0 skipped, 0 warnings, `SIMULATION OK`; `check-simulation` green, a full `RESET=1` reproduces the hashes (measured 2026-11-29) | ~17 min (1024 s; the simulation 164 s) |
| `make bdd` (dev mode or a baked image, fresh seed, `make mail`, toolbox up) | 1440 passed / 0 failed / 15 skipped (all `@spec-first`; measured 2026-12-12, the same in dev mode and on the 5.1.0 image; a seed with `SIMULATE=1` gave the same result as a plain seed on 2a03931, 1415 / 0 / 19, not re-measured) | ~7 min |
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
| `make stranger-run RECIPE=shop TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=release/5.1.0`) | `SEED OK`; BDD 1426 passed / 0 failed / 29 skipped (the toolbox is off there: `@needs-toolbox` skips); service alone: `migrate` and `runserver` ok (measured 2026-12-12, service 5.1.0, package 1351d04) | ~31 min (1840 s) |
| `make stranger-run RECIPE=catalog TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=release/5.0.1`) | `SEED OK` (70 skipped, 0 warnings); BDD 856 passed / 0 failed / 578 skipped: matrix 5.1.2 creates `pg_trgm`, so search answers without django-lookup (on 5.0.0 the same run had 19 search scenarios red); service alone ok (measured 2026-11-29, service 5.0.1) | ~16 min (934 s) |
| `make stranger-run RECIPE=pim TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=v5.0.0`) | `SEED OK`; BDD 697 passed / 0 failed / 737 skipped; service alone ok (measured 2026-11-29, service 5.0.0) | ~14 min |
| `make stranger-run RECIPE=website TESTS_FROM=local BDD=1` (isolated stack; `STRANGER_SERVICE_BRANCH=v5.0.0`) | `SEED OK` (98 skipped, 0 warnings); BDD 641 passed / 0 failed / 793 skipped: the recipe has no PIM channels (no `django_pim_csv`), so the package skips its PIM-channel files in the seed (`a90a95e`) and its `@needs-pim-channels` scenarios in BDD (`d323adc`); service alone ok (measured 2026-11-29, service 5.0.0) | ~8 min (479 s) |
| `make lookup-eval` (fresh seed, embed up) | 240 pairs (positives = match) · P/R @45 = 1.00/0.98 · @75 = 1.00/0.47 · auto-linked true pairs 38/59, wrongly auto-linked 0 · recall@50 name-leg 0.99 · recall@20 image-leg 0.63 (SigLIP so400m; measured 2026-11-29 on one fresh seed, after `make bdd`) | ~11 s |
| CMS clone: `npx playwright test` with `CMS_BASE_URL` = a build of the clone for the stack (live e2e; test data in the clone's `tests/fixtures/dataset.js`) | 231 passed / 3 failed / 10 skipped on the last full run (measured 2026-11-29); two of the three were a new case fixed afterwards (it passes alone), the third is the leads inbox opening a thread whose company a BDD run deleted; skips: the suppliers live specs and the voucher list. The pixel baselines (`npm run visual:screens`, 268 tests) are not recorded on this package | ~15 min |
| Storefront clone: `pnpm test:e2e` against a build of the clone for `sloik-pl` (`docs/testing.md` there; on a machine without Chrome a local Playwright config with bundled Chromium) | 200 passed / 0 failed / 22 skipped on a fresh seed (measured 2026-11-29 on `develop` = v0.1.0, bundled Chromium; the first run had 3 red, all the category order of a fill without `ORDER BY`, fixed in matrix 5.1.1); skips: blog posts, a second delivery country, form keys the build lacks, visual baselines | ~2-3 min |

## One-shot scenarios and the lookup numbers

`@oneshot` is the package's single rule for "can this run twice on one database": a scenario that carries it consumes a
seeded row (review, push, merge, accept, anonymise) and fails on a database a full run has used; everything else passes
again. Members: the scenarios of `@lookup-oneshot`, `@leads-oneshot` (incl. the whole `@funnel`), `@communicator-oneshot`
and `@toolbox-oneshot` (`@toolbox-down`), the review, push and re-queue scenarios of the suppliers features, the atlas
merge and push, and L-12 and L-14 of `leads_pipeline`. A full run needs a fresh `make seed`; `make bdd TAGS=-@oneshot` is the part that may be repeated (package
`AGENTS.md` § One-shot scenarios). The lookup numbers are measured, never derived: re-measure after any change to scoring,
fixtures or the embedding model, and keep the order `seed` → `bdd` → `lookup-eval` — the `@lookup-oneshot` scenario links one
fixture pair, so an eval run after BDD skips it by design.
