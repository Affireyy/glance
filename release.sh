#!/bin/bash
# One-command release: builds the DMG, commits, tags, pushes, and publishes a GitHub release.
#
#   bash release.sh --version 1.0.0 --message "Bug fixes"
#
# Options:
#   -v, --version X.Y.Z   required (a leading "v" is fine)
#   -m, --message TEXT    required; used for the commit and the release notes
#       --draft           create the release as a draft
#       --prerelease      mark the release as a pre-release
#       --dry-run         run all checks and show what would happen, change nothing
#
# Needs: git, the GitHub CLI (`brew install gh`, then `gh auth login`), and an `origin` remote.
set -euo pipefail
cd "$(dirname "$0")"

die() { echo "error: $*" >&2; exit 1; }
step() { STEP="$*"; echo "==> $*"; }
STEP="starting"

VERSION=""; MESSAGE=""; DRAFT=0; PRERELEASE=0; DRY=0
while [ $# -gt 0 ]; do
    case "$1" in
        -v|--version) [ $# -ge 2 ] || die "$1 needs a value"; VERSION="$2"; shift 2 ;;
        -m|--message) [ $# -ge 2 ] || die "$1 needs a value"; MESSAGE="$2"; shift 2 ;;
        --draft) DRAFT=1; shift ;;
        --prerelease) PRERELEASE=1; shift ;;
        --dry-run) DRY=1; shift ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "unknown option '$1' (try --help)" ;;
    esac
done

VERSION="${VERSION#v}"
[ -n "$VERSION" ] || die "missing --version (e.g. --version 1.0.0)"
[ -n "$MESSAGE" ] || die "missing --message (e.g. --message \"Bug fixes\")"
SEMVER='^[0-9]+\.[0-9]+\.[0-9]+([-+.][0-9A-Za-z.-]+)?$'
[[ $VERSION =~ $SEMVER ]] || die "version '$VERSION' isn't like 1.2.3"
TAG="v$VERSION"
DMG="build/Glance-$VERSION.dmg"
SHA="$DMG.sha256"

trap 'echo; echo "Release stopped during: $STEP" >&2; echo "Check \`git status\` and \`git log -1\` to see what already happened (see the notes at the end of README.md)." >&2' ERR

# ---- checks (nothing is changed yet) ----
step "Checking setup"
command -v git >/dev/null || die "git isn't installed"
command -v gh >/dev/null || die "GitHub CLI missing. Install it with: brew install gh"
gh auth status >/dev/null 2>&1 || die "GitHub CLI isn't signed in. Run: gh auth login"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "this folder isn't a git repository. First-time setup:
    git init -b main
    gh repo create glance --private --source=. --remote=origin"
git remote get-url origin >/dev/null 2>&1 || die "no 'origin' remote. Create one with:
    gh repo create glance --private --source=. --remote=origin"
BRANCH="$(git symbolic-ref --short -q HEAD || true)"
[ -n "$BRANCH" ] || die "you're on a detached HEAD; check out a branch first"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then die "tag $TAG already exists locally"; fi
if git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then die "tag $TAG already exists on origin"; fi

if [ "$DRY" = 1 ]; then
    echo
    echo "Dry run: would do the following on branch '$BRANCH':"
    echo "  1. build $DMG (version $VERSION)"
    echo "  2. write VERSION, commit everything: \"Release $TAG\" / \"$MESSAGE\""
    echo "  3. tag $TAG and push the branch and tag to origin"
    echo "  4. create the GitHub release \"Glance $VERSION\" with the DMG and its checksum"
    [ "$DRAFT" = 1 ] && echo "     (as a draft)"
    [ "$PRERELEASE" = 1 ] && echo "     (as a pre-release)"
    exit 0
fi

# ---- build first, so a failed build leaves the repo untouched ----
step "Building $DMG"
bash ./build.sh --version "$VERSION" --dmg
[ -f "$DMG" ] || die "expected $DMG but the build didn't produce it"
step "Writing checksum"
( cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$SHA")" )

# ---- commit, tag, push ----
step "Committing"
echo "$VERSION" > VERSION
git add -A
if git diff --cached --quiet; then
    echo "Nothing new to commit; releasing the current commit."
else
    git commit -q -m "Release $TAG" -m "$MESSAGE"
fi

step "Tagging $TAG"
git tag -a "$TAG" -m "$MESSAGE"

step "Pushing $BRANCH and $TAG"
git push -q -u origin "$BRANCH"
git push -q origin "$TAG"

# ---- GitHub release ----
step "Creating GitHub release"
NOTES="$MESSAGE

---
Download **Glance-$VERSION.dmg**, open it, and drag Glance to Applications.
If macOS blocks the first launch, right-click the app and choose Open (or run \`xattr -dr com.apple.quarantine /Applications/Glance.app\`).
Requires an Apple silicon Mac on macOS 26 or later with Apple Intelligence turned on."

set -- "$TAG" "$DMG" "$SHA" --title "Glance $VERSION" --notes "$NOTES" --verify-tag
if [ "$DRAFT" = 1 ]; then set -- "$@" --draft; fi
if [ "$PRERELEASE" = 1 ]; then set -- "$@" --prerelease; fi
gh release create "$@"

trap - ERR
echo
echo "Released $TAG: $(gh release view "$TAG" --json url -q .url)"
