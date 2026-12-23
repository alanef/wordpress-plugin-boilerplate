#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# Start this plugin's wp-env on PHP 7.4 for the lowest-PHP gate. wp-env's PHP 7.4 images are
# Debian bullseye, whose security and updates suites left deb.debian.org, so its generated
# Dockerfiles fail at apt-get (404). This points them at archive.debian.org and builds.
# (Folded in from QPP's 6.1.1 gate/patch74.sh, 9 Dec 2026.)
#
#   scripts/release/wp-env-php74.sh        run from the plugin repo root, with
#                                          .wp-env.override.json setting "phpVersion": "7.4"
#
# wp-env regenerates its Dockerfiles on every `wp-env start`, so run this instead of
# `wp-env start` while on 7.4, and `wp-env start --update` again after going back to 8.x.
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
cd "$ROOT"
grep -qs '"phpVersion"[[:space:]]*:[[:space:]]*"7.4"' .wp-env.override.json .wp-env.json \
	|| { echo "Add \"phpVersion\": \"7.4\" to .wp-env.override.json first. Edit the file, don't replace it: it may hold other settings (pro plugins, mappings)." >&2; exit 1; }

# Let wp-env generate the files; on 7.4 its build fails at apt, which is expected here.
npx --no-install wp-env start >/dev/null 2>&1 || true
# Newer wp-env has no install-path subcommand (it prints nothing); its status output carries the path.
P="$(npx --no-install wp-env status 2>/dev/null | sed -n 's/^ *- install path: //p' | tail -1)"
[ -d "$P" ] || P="$(npx --no-install wp-env install-path 2>/dev/null | tail -1)"
[ -d "$P" ] || { echo "wp-env install path not found." >&2; exit 1; }

FIX='RUN for f in /etc/apt/sources.list /etc/apt/sources.list.d/debian.sources; do [ -f "$f" ] \&\& sed -i -e "s|deb.debian.org/debian-security|archive.debian.org/debian-security|g" -e "s|security.debian.org/debian-security|archive.debian.org/debian-security|g" -e "s|deb.debian.org/debian|archive.debian.org/debian|g" -e "/bullseye-updates/d" "$f"; done; true'
for f in WordPress.Dockerfile Tests-WordPress.Dockerfile CLI.Dockerfile Tests-CLI.Dockerfile; do
	[ -f "$P/$f" ] || continue
	# Skip only files this script already patched. wp-env's own generated lines can mention
	# archive.debian.org too, so that is not a safe marker.
	grep -qF '/bullseye-updates/d' "$P/$f" && continue
	# Right after the first FROM, before any apt-get.
	sed -i "0,/^FROM /{/^FROM /a\\
$FIX
}" "$P/$f"
done

# One retry on up: after the failed first start, a one-off port clash on a database container can occur.
(cd "$P" && docker compose build >/dev/null && { docker compose up -d >/dev/null 2>&1 || { sleep 3; docker compose up -d >/dev/null; }; })
v=$(npx --no-install wp-env run tests-cli php -r 'echo PHP_VERSION;' 2>/dev/null | tail -1)
case "$v" in 7.4.*) echo "wp-env up on PHP $v" ;; *) echo "wp-env came up on PHP '$v', not 7.4." >&2; exit 1 ;; esac
