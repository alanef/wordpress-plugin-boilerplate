#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# Set "Tested up to" on wordpress.org for a version that is already released, without a release.
#
#   scripts/release/update-tested-up-to.sh <X.Y> [--commit]
#
# Changes that one line in trunk/readme.txt and in tags/<stable tag>/readme.txt, and nothing
# else. Without --commit it only shows the difference. Run it through the "Update tested up to"
# workflow, which holds the wordpress.org login. Test the RELEASED code on X.Y first, and make
# the same change to readme.txt in this repo, or the next release puts the old number back.
#
# Environment: SVN_SLUG; SVN_USERNAME and SVN_PASSWORD with --commit; SVN_ROOT and WP_CURRENT
# are for testing the script only.
set -euo pipefail

die() { echo "::error::$*" >&2; exit 1; }

NEW="${1:-}"
MODE="${2:-}"
[[ "$NEW" =~ ^[0-9]+\.[0-9]+$ ]] || die "Give the WordPress version as X.Y, for example 7.2 (got \"$NEW\")."
[[ "$MODE" = "" || "$MODE" = "--commit" ]] || die "Unknown option \"$MODE\"."
[ -n "${SVN_SLUG:-}" ] || die "SVN_SLUG is not set."
SVN_ROOT="${SVN_ROOT:-https://plugins.svn.wordpress.org/$SVN_SLUG}"

# WordPress.org ignores a number above the current release, so refuse one.
CURRENT="${WP_CURRENT:-$(curl -fsSL --retry 3 https://api.wordpress.org/core/version-check/1.7/ \
  | grep -oE '"current":"[0-9.]+"' | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1)}"
[ -n "$CURRENT" ] || die "Could not read the current WordPress version."
[ "$(printf '%s\n%s\n' "$NEW" "$CURRENT" | sort -V | tail -1)" = "$CURRENT" ] \
  || die "WordPress $NEW is not released yet (current: $CURRENT)."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
svn checkout -q --non-interactive --depth empty "$SVN_ROOT/" "$WORK/svn"
cd "$WORK/svn"
svn update -q --non-interactive --depth empty trunk tags
svn update -q --non-interactive trunk/readme.txt
[ -f trunk/readme.txt ] || die "trunk/readme.txt not found for $SVN_SLUG."

header() { grep -m1 -iE "^[[:space:]*]*$1:" "$2" | sed -E 's/^[^:]*:[[:space:]]*//' | tr -d ' \r'; }

STABLE="$(header 'Stable tag' trunk/readme.txt || true)"
[[ "$STABLE" =~ ^[0-9][0-9A-Za-z.]*$ ]] || die "No usable stable tag in trunk/readme.txt (got \"$STABLE\")."
svn update -q --non-interactive --depth empty "tags/$STABLE"
[ -d "tags/$STABLE" ] || die "Stable tag $STABLE has no folder under tags/."
svn update -q --non-interactive "tags/$STABLE/readme.txt"
[ -f "tags/$STABLE/readme.txt" ] || die "tags/$STABLE/readme.txt not found."

for f in trunk/readme.txt "tags/$STABLE/readme.txt"; do
  OLD="$(header 'Tested up to' "$f" || true)"
  [[ "$OLD" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "No \"Tested up to\" number in $f."
  if [ "$(printf '%s\n%s\n' "$OLD" "$NEW" | sort -V | tail -1)" = "$OLD" ]; then
    echo "$f already says $OLD: left alone."
    continue
  fi
  # First match only; spacing and line endings are kept.
  LINE="$(grep -n -m1 -iE '^[[:space:]*]*Tested up to:' "$f" | cut -d: -f1)"
  sed -i -E "${LINE}s/^([^:]*:[[:space:]]*)[0-9.]+/\\1$NEW/" "$f"
  [ "$(header 'Tested up to' "$f")" = "$NEW" ] || die "Could not change $f."
done

CHANGED="$(svn status -q)"
if [ -z "$CHANGED" ]; then
  echo "Nothing to change."
  exit 0
fi

svn diff
# One line out and one line in for each file, or stop.
FILES="$(printf '%s\n' "$CHANGED" | grep -c .)"
OUT="$(svn diff | grep -cE '^-([^-]|$)' || true)"
IN="$(svn diff | grep -cE '^\+([^+]|$)' || true)"
[ "$OUT" = "$FILES" ] && [ "$IN" = "$FILES" ] || die "More than the \"Tested up to\" line would change."

if [ "$MODE" != "--commit" ]; then
  echo "Dry run: nothing was sent to WordPress.org."
  exit 0
fi

AUTH=()
if [ -n "${SVN_USERNAME:-}" ] && [ -n "${SVN_PASSWORD:-}" ]; then
  AUTH=(--username "$SVN_USERNAME" --password-from-stdin --no-auth-cache)
elif [[ "$SVN_ROOT" != file://* ]]; then
  die "SVN_USERNAME / SVN_PASSWORD are not set."
fi
printf '%s' "${SVN_PASSWORD:-}" | svn commit --non-interactive ${AUTH[@]+"${AUTH[@]}"} -m "Tested up to WordPress $NEW"
echo "WordPress.org now says tested up to $NEW for $SVN_SLUG $STABLE."
