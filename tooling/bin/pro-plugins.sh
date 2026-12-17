#!/usr/bin/env bash
# Managed by wordpress-plugin-boilerplate/tooling - fix there first, then run bin/sync-tooling.sh
#
# Use licensed premium plugins (for example ACF Pro or Gravity Forms) in wp-env.
#
# Opt in with "pro_plugins": ["advanced-custom-fields-pro", "gravityforms"] in .tooling.json.
# The plugins are copied from a local WordPress container that holds them licensed and keeps
# them updated (PRO_PLUGINS_CONTAINER, default pro-plugins-wordpress-1) into .pro-plugins/
# (gitignored), and .wp-env.override.json (gitignored) points wp-env at the copies. A free
# plugin the premium one replaces (free ACF for ACF Pro) is dropped from the list.
#
# No licence key is read or stored here. Without the container (CI, contributors) nothing
# changes and the plugins in .wp-env.json are used, so tests that need a premium plugin must
# skip when it is absent.
#
# Exit 0: nothing to do, or already current. Exit 10: the plugin list in
# .wp-env.override.json changed, so a running wp-env must be restarted (`npx wp-env start`).
set -euo pipefail
cd "$(dirname "$0")/.."
C=${PRO_PLUGINS_CONTAINER:-pro-plugins-wordpress-1}

[ -f .tooling.json ] || exit 0
mapfile -t SLUGS < <(python3 -c 'import json; print("\n".join(json.load(open(".tooling.json")).get("pro_plugins", [])))')
[ -n "${SLUGS[0]:-}" ] || exit 0

if ! docker inspect -f '{{.State.Running}}' "$C" 2>/dev/null | grep -qx true; then
    echo "pro-plugins: container $C is not running; using the plugins in .wp-env.json" >&2
    exit 0
fi

mkdir -p .pro-plugins
for s in "${SLUGS[@]}"; do
    [[ "$s" =~ ^[a-z0-9-]+$ ]] || { echo "pro-plugins: invalid slug '$s' in .tooling.json" >&2; exit 1; }
    rm -rf ".pro-plugins/$s.new"
    if ! docker cp "$C:/var/www/html/wp-content/plugins/$s" ".pro-plugins/$s.new" >/dev/null; then
        echo "pro-plugins: $s is not installed in $C" >&2
        exit 1
    fi
    # Update in place: a running wp-env bind-mounts this directory, and replacing it would
    # leave the containers looking at the deleted copy (an empty plugin folder).
    mkdir -p ".pro-plugins/$s"
    if command -v rsync >/dev/null; then
        rsync -a --delete ".pro-plugins/$s.new/" ".pro-plugins/$s/"
    else
        find ".pro-plugins/$s" -mindepth 1 -delete
        cp -a ".pro-plugins/$s.new/." ".pro-plugins/$s/"
    fi
    rm -rf ".pro-plugins/$s.new"
    v=$(grep -m1 -i '^[ *]*Version:' ".pro-plugins/$s"/*.php 2>/dev/null | sed 's/.*Version:[[:space:]]*//' | tr -d '\r' || true)
    echo "pro-plugins: $s ${v:-?}"
done

python3 - "${SLUGS[@]}" <<'PY'
import json, os, sys
slugs = sys.argv[1:]
# Free plugins a premium one replaces: wp-env would otherwise load both.
REPLACES = {"advanced-custom-fields-pro": "advanced-custom-fields"}
base = json.load(open(".wp-env.json")) if os.path.exists(".wp-env.json") else {}
ov = json.load(open(".wp-env.override.json")) if os.path.exists(".wp-env.override.json") else {}
before = ov.get("plugins")
plugins = list(before if before is not None else base.get("plugins", []))
plugins = [p for p in plugins if not p.startswith("./.pro-plugins/")]
def is_free(p, free):
    name = p.rstrip("/").split("/")[-1].split("?")[0]
    return name == free or name.startswith(free + ".") or name == free + ".zip"
for s in slugs:
    free = REPLACES.get(s)
    if free:
        plugins = [p for p in plugins if not is_free(p, free)]
plugins = ["./.pro-plugins/" + s for s in slugs] + plugins
if plugins == before:
    sys.exit(0)
ov["plugins"] = plugins
with open(".wp-env.override.json", "w") as f:
    json.dump(ov, f, indent=2)
    f.write("\n")
print("pro-plugins: .wp-env.override.json updated")
sys.exit(10)
PY
