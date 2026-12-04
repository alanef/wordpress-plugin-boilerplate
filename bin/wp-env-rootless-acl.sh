#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# wp-env afterStart hook (.wp-env.json lifecycleScripts). Under rootless Docker, wp-env runs
# Apache and the cli container as the host uid, but container uids map to the subuid range, so
# that uid cannot write the bind-mounted docroot (owned by the real host user): uploads/ cannot
# be created and integration tests that touch uploads error. Grant it write on wp-content via
# ACLs. No-op under rootful Docker (CI, Docker Desktop). Problems are warnings, never a
# failed start. Runs on every start because
# `wp-env destroy` or a clean re-download drops the ACLs.
set -euo pipefail
docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q 'name=rootless' || exit 0
command -v setfacl >/dev/null || { echo "WARNING wp-env-rootless-acl: setfacl not found (apt install acl)" >&2; exit 0; }
u=$(id -u); n=$(id -un)
start=$(awk -F: -v n="$n" -v u="$u" '$1==n || $1==u {print $2; exit}' /etc/subuid)
[ -n "$start" ] || { echo "WARNING wp-env-rootless-acl: no /etc/subuid range for $n" >&2; exit 0; }
W=$(( start + u - 1 ))   # host uid that container uid $u maps to
# The wp-env install path: `install-path` (wp-env 10), else the "install path:" line of
# `status` (wp-env 11 has no install-path), else the compose working dir of a running
# container that bind-mounts this project (any version; afterStart runs with them up).
P=$(npx --no-install wp-env install-path 2>/dev/null | tail -1 || true)
if [ ! -d "$P" ]; then
  P=$(npx --no-install wp-env status 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | sed -n 's/^.*[Ii]nstall [Pp]ath:[[:space:]]*//p' | head -1 || true)
fi
if [ ! -d "$P" ]; then
  for c in $(docker ps -q); do
    if docker inspect -f '{{range .Mounts}}{{.Source}}{{"\n"}}{{end}}' "$c" | grep -qx "$PWD\(/.*\)\?"; then
      P=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$c")
      [ -d "$P" ] && break
    fi
  done
fi
[ -d "$P" ] || { echo "WARNING wp-env-rootless-acl: cannot resolve wp-env install path" >&2; exit 0; }
for d in WordPress tests-WordPress; do
  [ -d "$P/$d/wp-content" ] || continue
  # Only entries we own: files the containers wrote (uploads) belong to $W, already writable
  # by it, and setfacl on them fails with "Operation not permitted". The default ACL entries
  # give us (uid $u) access to whatever the containers create.
  find "$P/$d/wp-content" -user "$u" -type d -exec setfacl -m "u:$W:rwx,d:u:$W:rwx,d:u:$u:rwx,m::rwx,d:m::rwx" {} + || echo "WARNING wp-env-rootless-acl: some ACLs not set" >&2
  find "$P/$d/wp-content" -user "$u" ! -type d ! -type l -exec setfacl -m "u:$W:rwX,m::rwX" {} + || echo "WARNING wp-env-rootless-acl: some ACLs not set" >&2
done
echo "wp-env-rootless-acl: wp-content writable for container uid $u (host $W)"
