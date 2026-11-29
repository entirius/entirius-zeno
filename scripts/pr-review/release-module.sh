#!/usr/bin/env bash
# Release one Python package (Handbook releases.md), operator "tak" 2026-11-04.
#   release-module.sh <clone> <owner/repo> <version> [<dist> for PyPI check]
# chore: release on develop -> PR develop->master (merge --admin) -> tag -> gh release -> publish.yml -> PyPI.
#   PRE='<shell>'  runs in the worktree before the lock (floors, dropping [tool.uv.sources] git entries)
#   DISPATCH=1     repos whose workflows run only by workflow_dispatch: ci.yml on develop gates the PR,
#                  publish.yml is dispatched on the tag
set -euo pipefail
clone=$(realpath "$1") repo=$2 V=$3 dist=${4:-$(basename "$repo")}
D=$(date +%F) W=~/.cache/pr-review/release/$(basename "$repo") N=~/.cache/pr-review/release/notes-$(basename "$repo").md
mkdir -p ~/.cache/pr-review/release
git -C "$clone" fetch -q origin
git -C "$clone" worktree remove --force "$W" 2>/dev/null || true
git -C "$clone" worktree add -q --detach "$W" origin/develop
cd "$W"
[ -L "$clone/.gitleaks.toml" ] && ln -sf "$(readlink -f "$clone/.gitleaks.toml")" .gitleaks.toml
grep -qE '^## \[?Unreleased\]?' CHANGELOG.md || { echo "STOP: no ## Unreleased"; exit 1; }
h="## $V — $D"
grep -q '^## \[Unreleased\]' CHANGELOG.md && h="## [$V] - $D" # the Keep a Changelog heading of the older packages
sed -i "0,/^version = \".*\"/s//version = \"$V\"/" pyproject.toml
sed -i -E "0,/^## \[?Unreleased\]?.*/s//$h/" CHANGELOG.md
for f in src/*/__init__.py; do [ -f "$f" ] && sed -i -E "s/^__version__ = \".*\"/__version__ = \"$V\"/" "$f" || true; done
[ -n "${PRE:-}" ] && eval "$PRE"
awk -v h="$h" '$0==h{f=1;next} f&&/^## /{exit} f' CHANGELOG.md > "$N"
[ -s "$N" ] || { echo "STOP: empty notes"; exit 1; }
uv lock -q --no-cache
uv sync -q --all-extras
DATABASE_URL=${DATABASE_URL:-postgres://entirius:entirius-dev@localhost:5532/zr_release} .venv/bin/pytest -q -x 2>&1 | tail -1
git add -u
git -c user.name=klo-chi -c user.email=klo-chi@entirius.com commit -q -m "chore: release $V"
git push -q "https://github.com/$repo.git" HEAD:develop 2>&1 | grep -i "error\|rejected" && exit 1 || true
pr=$(gh pr create -R "$repo" --base master --head develop --title "release: $V" --body-file "$N" | grep -o '[0-9]*$')
echo "PR #$pr"
if [ -n "${DISPATCH:-}" ]; then
  sha=$(git rev-parse HEAD)
  gh workflow run ci.yml -R "$repo" --ref develop
  sleep 20
  for i in $(seq 60); do
    run=$(gh run list -R "$repo" --workflow ci.yml --commit "$sha" --limit 1 --json status,conclusion -q '.[0]|"\(.status) \(.conclusion)"')
    case "$run" in "completed success") break ;; completed*) echo "STOP: ci.yml $run"; exit 1 ;; esac; sleep 20
  done
  [ "$run" = "completed success" ] || { echo "STOP: ci.yml did not finish"; exit 1; }
fi
sleep 30
for i in $(seq 60); do
  [ -n "${DISPATCH:-}" ] && break
  rc=0; gh pr checks "$pr" -R "$repo" >/dev/null 2>&1 || rc=$?
  c=$(gh pr checks "$pr" -R "$repo" 2>/dev/null || true)
  [ $rc -eq 0 ] && echo "$c" | grep -qP "^lint\tpass" && echo "$c" | grep -qP "^test\tpass" && break
  [ $rc -eq 0 ] || [ $rc -eq 8 ] || { echo "STOP: checks red on #$pr"; exit 1; }; sleep 20
done
[ -n "${DISPATCH:-}" ] || { c=$(gh pr checks "$pr" -R "$repo"); echo "$c" | grep -qP "^lint\tpass" && echo "$c" | grep -qP "^test\tpass"; } || { echo "STOP: lint/test missing on #$pr"; exit 1; }
for i in 1 2 3 4; do
  [ "$(gh pr view "$pr" -R "$repo" --json state -q .state)" = MERGED ] && break
  gh pr merge "$pr" -R "$repo" --merge --admin >/dev/null 2>&1 || sleep 20
done
[ "$(gh pr view "$pr" -R "$repo" --json state -q .state)" = MERGED ] || { echo "STOP: #$pr not merged"; exit 1; }
git fetch -q origin
git show origin/master:pyproject.toml | grep -q "^version = \"$V\"" || { echo "STOP: master version"; exit 1; }
git tag -a "v$V" -m "v$V" origin/master
git push -q "https://github.com/$repo.git" "v$V"
gh release create "v$V" -R "$repo" --verify-tag --title "v$V" --notes-file "$N" >/dev/null
[ -n "${DISPATCH:-}" ] && gh workflow run publish.yml -R "$repo" --ref "v$V"
echo "released v$V, waiting for PyPI $dist"
for i in $(seq 40); do
  [ "$(curl -s "https://pypi.org/pypi/$dist/json" | python3 -c 'import sys,json; print(json.load(sys.stdin)["info"]["version"])' 2>/dev/null)" = "$V" ] && { echo "PyPI $dist $V"; break; }
  sleep 15
done
cd "$clone"; git worktree remove --force "$W"
