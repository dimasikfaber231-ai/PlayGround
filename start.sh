#!/usr/bin/env bash
set -euo pipefail

cd "$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PORT="${PORT:-3000}"
PROJECT_DIR="$PWD"
DIST_DIR="$PROJECT_DIR/dist"
WEB_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"

started_at=$SECONDS
printf 'START start.sh project=%s port=%s\n' "$PROJECT_DIR" "$PORT"

mkdir -p "$DIST_DIR" "$WEB_DIR"
cp -f "$PROJECT_DIR/index.html" "$DIST_DIR/index.html"
if [[ -d "$PROJECT_DIR/screenshots" ]]; then
  cp -R "$PROJECT_DIR/screenshots" "$DIST_DIR/screenshots"
fi

python3 - "$PROJECT_DIR" "$DIST_DIR" "$WEB_DIR" <<'PY'
import json, os, sys
project, dist, web = sys.argv[1:4]
os.makedirs(web, exist_ok=True)
with open(os.path.join(web, "deployment-output.json"), "w", encoding="utf-8") as f:
    json.dump({"project": project, "directory": dist}, f)
PY

printf 'Built static directory: %s (start.sh timed: %ss)\n' "$DIST_DIR" "$((SECONDS-started_at))"
exec python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIST_DIR"
