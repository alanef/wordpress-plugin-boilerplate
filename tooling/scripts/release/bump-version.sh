#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# Set the release version everywhere __PLUGIN_NAME__ keeps it, then prove they agree.
# Called by /tk-release X.Y.Z. Safe to run again: a place already at X.Y.Z is left alone.
#
#   scripts/release/bump-version.sh X.Y.Z           set, then read back
#   scripts/release/bump-version.sh --check X.Y.Z   read back only (used by /tk-deploy live)
#   scripts/release/bump-version.sh --pot           regenerate the .pot only, versions untouched.
#                                                   Freemius plugins: run and commit it before each alpha
#
#   plugin header Version:                } CI fails the build if these differ,
#   version constant ($CONST, if any)     } and release.yml if the tag differs
#   readme.txt Stable tag                 }
#   package.json version                    root and plugin dir, where the file has a "version" key
#   package-lock.json beside it             top-level "version" and packages[""].version
#   languages/__TEXT_DOMAIN__.pot           regenerated with wp i18n make-pot, then Project-Id-Version.
#                                           A Freemius plugin ships the code its alpha was signed off
#                                           on, so there a .pot missing strings is refused instead
#   changelog.txt                           "= Unreleased =" becomes "= X.Y.Z =", or the top
#                                           heading must already be X.Y.Z
set -euo pipefail

CHECK=0
POT_ONLY=0
if [ "${1:-}" = "--check" ]; then CHECK=1; shift; elif [ "${1:-}" = "--pot" ]; then POT_ONLY=1; shift; fi
V="${1:-}"

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
P="$ROOT/__PLUGIN_DIR__"
MAIN="$P/__MAIN_FILE__"
README="$P/readme.txt"
CHANGELOG="$P/changelog.txt"
CONST="__VERSION_CONSTANT__"
POT="$(find "$P" -maxdepth 3 -name '__TEXT_DOMAIN__.pot' -not -path '*/vendor/*' | head -1)"

make_pot() {
	wp i18n make-pot "$P" "$1" --domain="__TEXT_DOMAIN__" --skip-audit \
		--exclude="vendor,includes/vendor,node_modules" >/dev/null
}
if [ "$POT_ONLY" = 1 ]; then
	[ -n "$POT" ] || { echo "No __TEXT_DOMAIN__.pot in __PLUGIN_DIR__: nothing to regenerate."; exit 0; }
	command -v wp >/dev/null 2>&1 || { echo "wp-cli not found, so ${POT#"$ROOT"/} cannot be regenerated." >&2; exit 1; }
	make_pot "$POT"
	echo "Regenerated ${POT#"$ROOT"/}. Commit it before building the alpha."
	exit 0
fi

# A release is X.Y.Z. X.Y is accepted only where this plugin already uses two-part
# versions (a changelog heading or a tag), so a typo cannot slip through as "1.4".
two_part=0
if grep -qE '^= [0-9]+\.[0-9]+ =$' "$CHANGELOG" 2>/dev/null \
	|| grep -qE '^v?[0-9]+\.[0-9]+$' <<< "$(git -C "$ROOT" tag -l)"; then
	two_part=1
fi
if [[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { [ "$two_part" = 1 ] && [[ "$V" =~ ^[0-9]+\.[0-9]+$ ]]; }; then
	:
else
	echo "Usage: $0 [--check] X.Y.Z  (no v prefix, no prerelease suffix: this is a release)" >&2
	[[ "$V" == *-* ]] && echo "Refusing prerelease version '$V': drop the suffix to release." >&2
	exit 1
fi

# Every earlier release must be in this one. A release branch that never had the last
# release merged back (develop still at 1.7.9 after 1.7.10 shipped from main) would
# otherwise ship without that release's fixes, and nothing else would notice.
# A first release has no tags: grep finding nothing must not end the script under pipefail.
PREV_TAG="$(git -C "$ROOT" tag -l | { grep -E '^v?[0-9]+(\.[0-9]+)+$' || true; } | awk '{t=$0; sub(/^v/,"",t); print t" "$0}' | sort -V | awk -v v="$V" '$1!=v' | tail -1 | cut -d' ' -f2)"
if [ -n "$PREV_TAG" ] && ! git -C "$ROOT" merge-base --is-ancestor "$PREV_TAG" HEAD; then
	echo "The last release, $PREV_TAG, is not in HEAD: its commits would be dropped from $V. Merge it in first (git merge $PREV_TAG, or merge the release branch it was tagged on)." >&2
	exit 1
fi

# First match only, flexible whitespace. Q is the version quoted for a perl regex.
Q="${V//./\\.}"
set_first() { perl -0pi -e "$1" "$2"; }
# A package.json without a "version" key (a private dev project) carries no version to keep in step.
has_version() { [ -f "$1" ] && grep -qE '"version"[[:space:]]*:' "$1"; }
# npm copies package.json's version into its lock twice: top level (the first "version" key,
# after "name") and packages[""] (lockfile v2+). Only a lock beside a versioned package.json counts.
LOCK_ROOT='("packages"\s*:\s*\{\s*""\s*:\s*\{[^{}]*?"version"\s*:\s*")'
lock_root_version() { perl -0ne "print \$2 if /$LOCK_ROOT([^\"]*)\"/" "$1"; }

# Refuse before changing anything if the .pot can't be regenerated.
if [ "$CHECK" = 0 ] && [ -n "$POT" ] && ! command -v wp >/dev/null 2>&1 && [ "${SKIP_POT:-0}" != 1 ]; then
	echo "wp-cli not found, so ${POT#"$ROOT"/} cannot be regenerated. Install wp-cli, or set SKIP_POT=1 to release the committed .pot as it is." >&2
	exit 1
fi

# A Freemius release may differ from its signed-off alpha only in version strings, so new
# strings can't be added to the .pot here. Compare as the alpha sign-off gate does (_alpha_signoff.md).
if [ "$CHECK" = 0 ] && [ -n "$POT" ] && [ "${SKIP_POT:-0}" != 1 ] && grep -rqF --include='*.php' 'fs_dynamic_init(' "$P"; then
	pot_tmp="$(mktemp -d)"
	trap 'rm -rf "$pot_tmp"' EXIT
	make_pot "$pot_tmp/new.pot"
	pot_body() { grep -vE '^#: |^"(POT-Creation-Date|Project-Id-Version): ' "$1" || true; }
	if ! diff -U0 <(pot_body "$POT") <(pot_body "$pot_tmp/new.pot") > "$pot_tmp/diff"; then
		echo "${POT#"$ROOT"/} is out of date with the source:" >&2
		grep -E '^[+-]' "$pot_tmp/diff" | grep -vE '^(\+\+\+|---) |^[+-]$' | head -20 >&2 || true
		echo "Regenerating it now would change plugin code after the alpha sign-off. Nothing has been changed. Either run '$0 --pot', commit, and build a new alpha, or set SKIP_POT=1 to release the alpha's .pot with only its version line changed (translators miss the strings above until the next release)." >&2
		exit 1
	fi
fi

if [ "$CHECK" = 0 ]; then
	set_first "s/^([ \t]*\*?[ \t]*Version:[ \t]*)\S+/\${1}$V/m" "$MAIN"
	if [ -n "$CONST" ]; then
		set_first "s/(define\(\s*['\"]$CONST['\"]\s*,\s*['\"])[^'\"]*(['\"])/\${1}$V\${2}/" "$MAIN"
	fi
	set_first "s/^(Stable tag:[ \t]*)\S+/\${1}$V/m" "$README"
	for pj in "$ROOT/package.json" "$P/package.json"; do
		has_version "$pj" || continue
		set_first "s/(\"version\"\s*:\s*\")[^\"]*\"/\${1}$V\"/" "$pj"
		lock="${pj%package.json}package-lock.json"
		[ -f "$lock" ] || continue
		set_first "s/(\"version\"\s*:\s*\")[^\"]*\"/\${1}$V\"/" "$lock"
		set_first "s/$LOCK_ROOT[^\"]*\"/\${1}$V\"/" "$lock"
	done
	if [ -n "$POT" ]; then
		# Regenerate the .pot from the source, after the header bump so it carries X.Y.Z.
		# Nothing else rebuilds it: release.yml ships whatever .pot is committed, and a
		# plugin once shipped one months older than its strings.
		if [ "${SKIP_POT:-0}" != 1 ]; then
			make_pot "$POT"
			echo "Regenerated ${POT#"$ROOT"/}"
		fi
		set_first "s/(\"Project-Id-Version: [^\"\\\\]*? )[0-9][0-9A-Za-z.+-]*(\\\\n\")/\${1}$V\${2}/" "$POT"
	fi
	if [ -f "$CHANGELOG" ]; then
		top="$(grep -m1 -E '^= .+ =$' "$CHANGELOG" || true)"
		if [ "$top" = "= Unreleased =" ]; then
			set_first "s/^= Unreleased =\$/= $V =/m" "$CHANGELOG"
		fi
	fi
fi

# Read every place back. A substitution that matched nothing changes nothing silently,
# so the only proof is what the files now say.
declare -A found=(
	[header]="$(grep -m1 -oP '^[ \t]*\*?[ \t]*Version:[ \t]*\K\S+' "$MAIN" || true)"
	[stable_tag]="$(grep -m1 -oP '^Stable tag:[ \t]*\K\S+' "$README" || true)"
	[changelog]="$(grep -m1 -oP '^= \K.+(?= =$)' "$CHANGELOG" 2>/dev/null || echo 'missing changelog.txt')"
)
if [ -n "$CONST" ]; then
	found[constant]="$(grep -m1 -oP "define\(\s*['\"]$CONST['\"]\s*,\s*['\"]\K[^'\"]*" "$MAIN" || true)"
fi
for pj in "$ROOT/package.json" "$P/package.json"; do
	has_version "$pj" || continue
	found["package_json:${pj#"$ROOT"/}"]="$(grep -m1 -oP '"version"\s*:\s*"\K[^"]*' "$pj")"
	lock="${pj%package.json}package-lock.json"
	[ -f "$lock" ] || continue
	found["package_lock:${lock#"$ROOT"/}"]="$(grep -m1 -oP '"version"\s*:\s*"\K[^"]*' "$lock" || true)"
	# lockfile v1 has no "packages" block; v2 and v3 must carry the version there too
	if grep -qE '"packages"[[:space:]]*:' "$lock"; then
		found["package_lock_root:${lock#"$ROOT"/}"]="$(lock_root_version "$lock")"
	fi
done
if [ -n "$POT" ]; then
	pot_v="$(grep -m1 -oP '"Project-Id-Version: [^"\\]*? \K[0-9][0-9A-Za-z.+-]*(?=\\n")' "$POT" || true)"
	if [ -n "$pot_v" ]; then
		found[pot]="$pot_v"
	else
		echo "WARNING ${POT#"$ROOT"/} Project-Id-Version carries no version; regenerate it with 'composer run make-pot'." >&2
	fi
fi

fail=0
for k in "${!found[@]}"; do
	if [ "${found[$k]}" != "$V" ]; then
		echo "MISMATCH $k: '${found[$k]}' (want $V)" >&2
		fail=1
	fi
done

if grep -q '^= Unreleased =$' "$CHANGELOG" 2>/dev/null; then
	echo "MISMATCH changelog: an '= Unreleased =' heading is still there" >&2
	fail=1
fi
# The release section must say something: a version nobody can read the reason for is not done.
if [ -f "$CHANGELOG" ] && ! awk -v h="= $V =" '$0==h{s=1;next} /^= .+ =$/{s=0} s&&/^\*/{n++} END{exit n?0:1}' "$CHANGELOG"; then
	echo "MISMATCH changelog: '= $V =' has no '* Type: ...' entries" >&2
	fail=1
fi

[ "$fail" = 0 ] || exit 1

# Upgrade notices are written, not generated. Warn rather than invent one.
if grep -q '^== Upgrade Notice ==' "$README" && ! grep -q "^= $Q =$" <<< "$(sed -n '/^== Upgrade Notice ==/,$p' "$README")"; then
	echo "WARNING readme.txt has no '= $V =' upgrade notice. Write one if this release needs it." >&2
fi

if [ "$CHECK" = 1 ]; then
	echo "Version $V agrees in: $(printf '%s ' "${!found[@]}" | tr ' ' '\n' | sort | xargs)."
else
	echo "Version $V set and read back in: $(printf '%s ' "${!found[@]}" | tr ' ' '\n' | sort | xargs)."
fi
