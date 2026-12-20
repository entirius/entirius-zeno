# Maintainer tooling and standards

For maintainers of the Entirius repositories: the loops and scripts that live in this harness, and where the rules
are written. Running or testing the stack needs none of it. Every command with its variables:
[commands.md](commands.md#maintainer-tooling).

## Dev-runner

`scripts/dev-runner/` executes `todo/<topic>/dev-plans/` plan-by-plan with fresh `claude -p` roles in
`~/.claude-runner/<role>` profiles (model and effort per role in `scripts/dev-runner/.env`): `make runner-init` ·
`runner-test` (mocks, zero tokens) · `runner-once` / `runner-loop` / `runner-status` / `runner-stop` (`PLANS=<dir>`).
Script-enforced: no push (hook), write scope = `REPOS:` of the plan, gitleaks before `ready`, per-role/plan/daily
budgets, watchdog. Local commits only: the operator pushes. Two loops can run at once (`STREAM=2`, plans with
`STREAM: 2` on a worktree + `make cms-dev-s2`). Runbook: `scripts/dev-runner/README.md`.

`make e2e-accept` runs the runner's `ux-tester` role against the CMS (after `make runner-init`); its scenarios are
`scripts/dev-runner/prompts/accept/*.md`.

## CMS hotfix agent

`make hotfix-agent` takes CMS bug reports from the internal tracker, fixes them through the dev-runner on the
worktree `repos/pwa/entirius-pwa-cms-hotfix` and releases a patch version on GitHub: one issue at a time, at most
3 releases a day, $25 an issue. Flow, limits and files: `scripts/hotfix-agent/README.md`.

## PR review and releases

- A review of the open PRs of the org runs in this order: idea check, code review, fixes and tests, docs, merge,
  release, deploy and an up-to-date docs.entirius.com. `make pr-inventory` starts and closes it;
  `scripts/pr-review/merge-train.py` merges the reviewed PRs.
- A platform release covers every repo with unreleased changes, the service version as the platform version, the
  CMS, docs.entirius.com and the deploy. `scripts/pr-review/release-module.sh` releases one Python package per
  Handbook `releases.md`.
- Between releases own fix branches merge straight into `develop`, without a PR:
  `scripts/pr-review/merge-direct.sh`.
- Specs for docs.entirius.com come from a stack built from the release tag (`make build SERVICE_BRANCH=vX.Y.Z`,
  `make up`, `make schema-check`), never from dev mounts.

## Standards

The engineering canon is the Handbook: `repos/docs/entirius-docs/src/content/docs/handbook/` (`make clone-docs`,
served by `make docs`). It says how to write code: `django-module.md` (module layout: models/schemas/services/api),
`build-a-module.md`, `api-v2/*`, `python-toolchain.md`, `git-flow.md`, `releases.md`, `repo-naming.md`,
`makefile.md`, `ci-cd.md`, `language.md`, `licensing.md`, `secret-scanning.md`, `agents-md.md`, `readme.md`.

Product architecture decisions are ADRs in `repos/docs/entirius-docs/src/content/docs/architecture/`, not in the
Handbook.

`.gitleaks.toml` is a local symlink (`readlink -f .gitleaks.toml` shows where); never clone a second copy of the
repo it links into: the name blocklist it carries is security-critical and a duplicate drifts silently.

## Local planning layers

`roadmap/` (functional analyses) and `todo/` (dev-plans, punch lists) are gitignored: the operator's local planning
and execution layers, not part of the harness. Conventions live inside those folders (`roadmap/AGENTS.md`,
`todo/README.md`).
