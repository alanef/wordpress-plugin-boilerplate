#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# Every release is tested on the WordPress customers run (Alan, 8 Dec 2026: "Test to WP 7.2
# as that is live"). wp-env with no "core" pin keeps the WordPress it first installed, so an
# old test site passes quietly (QPP's suite was on 7.1.5 with 7.2 live, and failed on 7.2).
#
#   scripts/release/check-wp-version.sh          readme "Tested up to" and, when wp-env is
#                                                running, its tests site must equal the current
#                                                release (major.minor) from api.wordpress.org
#   scripts/release/check-wp-version.sh --readme-only
#
# Prints one marker row on stdout ("| WordPress version | tests site X; current WordPress release Y; Tested
# up to Z |"; Y is WordPress's latest public release, never the version on one of our own sites),
# for run-tests-and-mark.sh, the plugin's own marker script, or /tk-deploy live. Exits 1 on a
# mismatch, including the WordPress copy an install-wp-tests.sh suite loads
# (${WP_CORE_DIR:-/tmp/wordpress}). If api.wordpress.org can't be reached it warns and exits 0: check by hand.
set -uo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
README="$ROOT/__PLUGIN_DIR__/readme.txt"
READ_ONLY=0
[ "${1:-}" = "--readme-only" ] && READ_ONLY=1

mm() { grep -oE '^[0-9]+\.[0-9]+' <<< "$1"; }
LIVE=$(curl -fsS --max-time 15 https://api.wordpress.org/core/version-check/1.7/ 2>/dev/null \
	| grep -oE '"current":"[0-9.]+"' | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
TESTED=$(grep -m1 -oiP '^Tested up to:\s*\K[0-9.]+' "$README" 2>/dev/null)
SITE="not checked"
if [ "$READ_ONLY" = 0 ] && npx --no-install wp-env run tests-cli true > /dev/null 2>&1; then
	SITE=$(npx --no-install wp-env run tests-cli wp core version 2>/dev/null | grep -oE '^[0-9][0-9.]*' | head -1)
	SITE=${SITE:-unknown}
fi
# A suite installed by install-wp-tests.sh (AS) loads its own WordPress copy, not wp-env's.
SUITE=""
if [ -f "$ROOT/bin/install-wp-tests.sh" ] || [ -f "$ROOT/tests/bin/install-wp-tests.sh" ]; then
	SUITE=$(grep -oP "^\\\$wp_version = '\K[0-9.]+" "${WP_CORE_DIR:-/tmp/wordpress}/wp-includes/version.php" 2>/dev/null)
	SUITE=${SUITE:-missing}
fi
row() { echo "| WordPress version | tests site $SITE; current WordPress release ${LIVE:-UNKNOWN}; Tested up to ${TESTED:-none}${SUITE:+; integration suite $SUITE} |"; }

if [ -z "$LIVE" ]; then
	echo "WARNING: could not read the current WordPress release from api.wordpress.org; check by hand." >&2
	row
	exit 0
fi

fail=0
if [ "$(mm "$TESTED")" != "$LIVE" ]; then
	echo "readme.txt says Tested up to: ${TESTED:-none}, but the current WordPress release is $LIVE. Set it to $LIVE and test on it." >&2
	fail=1
fi
if [ "$SITE" != "not checked" ] && [ "$(mm "$SITE")" != "$LIVE" ]; then
	echo "The wp-env tests site runs WordPress $SITE, but the current release is $LIVE. Update it: npx wp-env start --update (then wp core update-db in cli and tests-cli if asked), and test again. Don't use wp core update inside the container: wp-env's core cache is a git checkout, and the next start then fails with 'local changes would be overwritten by checkout' (see the boilerplate CLAUDE.md)." >&2
	fail=1
fi
if [ -n "$SUITE" ] && [ "$READ_ONLY" = 0 ] && [ "$(mm "$SUITE")" != "$LIVE" ]; then
	echo "The install-wp-tests.sh suite (${WP_CORE_DIR:-/tmp/wordpress}) runs WordPress $SUITE, but the current release is $LIVE. Reinstall it for $LIVE (bin/install-wp-tests.sh ... $LIVE true) and test again." >&2
	fail=1
fi
row
exit $fail
