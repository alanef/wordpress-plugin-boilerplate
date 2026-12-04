#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# wp-env afterStart hook (.wp-env.json lifecycleScripts). Under rootless Docker, wp-env runs
# Apache and the cli container as the host uid, but container uids map to the subuid range, so
# that uid cannot write the bind-mounted docroot (owned by the real host user): uploads/ cannot
# be created and integration tests that touch uploads error. Grant it write on wp-content via
# ACLs. No-op under rootful Docker (CI, Docker Desktop). Runs on every start because
# `wp-env destroy` or a clean re-download drops the ACLs.
set -euo pipefail
docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q 'name=rootless' || exit 0
command -v setfacl >/dev/null || { echo "wp-env-rootless-acl: setfacl not found (apt install acl)" >&2; exit 1; }
u=$(id -u); n=$(id -un)
start=$(awk -F: -v n="$n" -v u="$u" '$1==n || $1==u {print $2; exit}' /etc/subuid)
[ -n "$start" ] || { echo "wp-env-rootless-acl: no /etc/subuid range for $n" >&2; exit 1; }
W=$(( start + u - 1 ))   # host uid that container uid $u maps to
P=$(npx --no-install wp-env install-path 2>/dev/null | tail -1)
[ -d "$P" ] || { echo "wp-env-rootless-acl: cannot resolve wp-env install path" >&2; exit 1; }
for d in WordPress tests-WordPress; do
  [ -d "$P/$d/wp-content" ] || continue
  setfacl -R -m "u:$W:rwX,d:u:$W:rwX,d:u:$u:rwX,m::rwX,d:m::rwX" "$P/$d/wp-content"
done
echo "wp-env-rootless-acl: wp-content writable for container uid $u (host $W)"
