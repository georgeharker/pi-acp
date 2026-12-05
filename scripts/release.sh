#!/bin/sh
# Cut a release: checks, version bump, commit, tag, push.
#
# Usage: scripts/release.sh <patch|minor|major> [--dry-run|--yes]
#
# - Runs typecheck, lint and tests
# - Bumps version in package.json and package-lock.json
# - Commits "release: v<ver>", tags v<ver>, pushes main + that tag only
# - The tag push triggers CI: npm-publish.yml (OIDC) and github-release.yml
#
# Only the new tag is pushed, never --tags: `git fetch upstream` pulls upstream's
# v0.0.x tags into the local repo and they must not land on origin.

set -eu

SCRIPT_DIR=$( # shellcheck disable=SC1007
  CDPATH= cd -- "$(dirname -- "$0")" && pwd
)
ROOT="$SCRIPT_DIR/.."
REMOTE=origin

BUMP="${1:-patch}"
shift 2>/dev/null || shift $# 2>/dev/null || true
DRY_RUN=0
ASSUME_YES=0
for arg in "$@"; do
  case "$arg" in
  --dry-run) DRY_RUN=1 ;;
  --yes | -y) ASSUME_YES=1 ;;
  *)
    echo "unknown flag: $arg" >&2
    exit 2
    ;;
  esac
done

case "$BUMP" in
patch | minor | major) ;;
*)
  echo "usage: scripts/release.sh <patch|minor|major> [--dry-run|--yes]" >&2
  exit 2
  ;;
esac

cd "$ROOT"

VERSION_NOW=$(node -p "require('./package.json').version")
VERSION_NEW=$(node -e "
const [a, b, c] = process.argv[1].split('.').map(Number)
const k = process.argv[2]
console.log(k === 'major' ? (a + 1) + '.0.0' : k === 'minor' ? a + '.' + (b + 1) + '.0' : a + '.' + b + '.' + (c + 1))
" "$VERSION_NOW" "$BUMP")
TAG="v$VERSION_NEW"

echo "Release plan ($BUMP):"
echo "  $VERSION_NOW -> $VERSION_NEW   tag $TAG   push to $REMOTE"

if git status --porcelain | grep -qv '^??'; then
  echo "ERROR: uncommitted changes — commit or stash first." >&2
  exit 1
fi
BRANCH=$(git rev-parse --abbrev-ref HEAD)
if [ "$BRANCH" != main ]; then
  echo "ERROR: on branch '$BRANCH' — cut releases from main." >&2
  exit 1
fi
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "ERROR: tag $TAG already exists." >&2
  exit 1
fi

if [ "$DRY_RUN" = 1 ]; then
  echo "dry run — no changes made."
  exit 0
fi

if [ "$ASSUME_YES" != 1 ]; then
  printf "Proceed? [y/N] "
  read -r ANSWER
  case "$ANSWER" in
  y | Y | yes | YES) ;;
  *)
    echo "aborted."
    exit 1
    ;;
  esac
fi

npm run typecheck
npm run lint
npm test

npm version "$VERSION_NEW" --no-git-tag-version >/dev/null
git add package.json package-lock.json
git commit -m "release: $TAG" >/dev/null
git tag -a "$TAG" -m "Release $TAG"
echo "cut $TAG"

echo "pushing main + $TAG to $REMOTE"
git push "$REMOTE" main "refs/tags/$TAG"
echo ""
echo "Pushed $TAG. CI publishes to npm and creates the GitHub release."
echo "Watch: gh run list --limit 4"
