#!/usr/bin/env bash
# Re-copy /workspace/gr8-order-app/site/ into this repo, keep GitHub Pages
# subpath-safe relative paths, then commit and push to main.
set -euo pipefail
SRC="/workspace/gr8-order-app/site"
DEST="$(cd "$(dirname "$0")" && pwd)"

# Safety: never publish a build whose direct-send WEBAPP_URL is still the placeholder
if grep -q 'PASTE_DEPLOYMENT_ID_HERE' "$SRC/index.html"; then
  echo "REFUSING to publish: WEBAPP_URL is not set in /workspace/gr8-order-app/tools/client_config.json (rebuild after setting it)." >&2; exit 1
fi

if [[ ! -d "$SRC" ]]; then
  echo "Source not found: $SRC" >&2
  exit 1
fi

# Copy site assets only (do not wipe republish.sh, .git, or .nojekyll)
for f in "$SRC"/*; do
  cp -a "$f" "$DEST/"
done
touch "$DEST/.nojekyll"

# Path fixes for hosting under https://gr8gelsystems.github.io/<repo>/
# Use relative paths so the PWA works on the /<repo>/ subpath.
# Currently the source already uses ./ paths; this re-applies the same
# conversions if a later site/ build introduces absolute roots.
export DEST
python3 - << 'PY'
from pathlib import Path
import re, json
dest = Path(__import__("os").environ["DEST"])

def fix_text(s: str) -> str:
    # service worker register('/sw.js') -> './sw.js'
    s = re.sub(r'''(serviceWorker\.register\(\s*['"])/([^'"]+)(['"])''', r"\1./\2\3", s)
    # href="/foo" or src="/foo" (not //cdn)
    s = re.sub(r'''(\b(?:href|src)=['"])/(?!/)([^'"]*)(['"])''', r"\1./\2\3", s)
    return s

for name in ("index.html", "sw.js"):
    p = dest / name
    if p.is_file():
        old = p.read_text(encoding="utf-8")
        new = fix_text(old)
        if new != old:
            p.write_text(new, encoding="utf-8")
            print(f"fixed paths in {name}")

man = dest / "manifest.webmanifest"
if man.is_file():
    raw = man.read_text(encoding="utf-8")
    try:
        data = json.loads(raw)
        changed = False
        for key in ("start_url", "scope"):
            if data.get(key) == "/":
                data[key] = "./"
                changed = True
        for icon in data.get("icons") or []:
            src = icon.get("src")
            if isinstance(src, str) and src.startswith("/") and not src.startswith("//"):
                icon["src"] = "./" + src.lstrip("/")
                changed = True
        if changed:
            man.write_text(json.dumps(data, indent=1) + "\n", encoding="utf-8")
            print("fixed paths in manifest.webmanifest")
    except json.JSONDecodeError:
        new = fix_text(raw)
        new = new.replace('"start_url": "/"', '"start_url": "./"').replace('"scope": "/"', '"scope": "./"')
        if new != raw:
            man.write_text(new, encoding="utf-8")
            print("fixed paths in manifest.webmanifest (text)")
PY

cd "$DEST"
if [[ ! -d .git ]]; then
  echo "Not a git repo: $DEST" >&2
  exit 1
fi
git add -A
if git diff --cached --quiet; then
  echo "No changes to publish."
  exit 0
fi
git commit -m "Update GR8 GEL order app from site/"
git push origin main
echo "Pushed. Live URL: https://gr8gelsystems.github.io/gr8-order/"
