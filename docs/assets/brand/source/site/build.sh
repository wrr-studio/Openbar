#!/bin/bash
# Renders the README's pictures from openbar.run's own pages into the places README.md reads them from.
#   bash docs/assets/brand/source/site/build.sh [all|hero|buttons|grids|demo]
# Needs a checkout of openbar-site with its packages installed (SITE_DIR, by default next to this
# repository), Node, Google Chrome, gifski, and Python 3 with Pillow and NumPy. It uses the site's
# dev server: one already running for that checkout, or one it starts and stops (SITE_URL skips both).
set -euo pipefail
C="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$C/../../../../.." && pwd)"
PART="${1:-all}"
case "$PART" in all | hero | buttons | grids | demo) ;; *)
  echo "usage: build.sh [all|hero|buttons|grids|demo]" >&2
  exit 2
  ;;
esac
SITE_DIR="${SITE_DIR:-$(cd "$REPO/.." && pwd)/openbar-site}"
[ -d "$SITE_DIR" ] && SITE_DIR="$(cd "$SITE_DIR" && pwd)"
BRAND="$REPO/docs/assets/brand"
READ="$REPO/docs/assets/readme"
HERO_MAX=$((13 * 1024 * 1024 / 2))
DEMO_MAX=$((8 * 1024 * 1024 + 400 * 1024))
TMP="$(mktemp -d)"
SERVER=""
cleanup() {
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null || true; fi
  rm -rf "$TMP"
}
trap cleanup EXIT
want() { [ "$PART" = all ] || [ "$PART" = "$1" ]; }

[ -f "$SITE_DIR/package.json" ] || {
  echo "no openbar-site checkout at $SITE_DIR (set SITE_DIR)" >&2
  exit 1
}
[ -d "$SITE_DIR/node_modules/playwright-core" ] || {
  echo "run bun install in $SITE_DIR first" >&2
  exit 1
}

# Everything the slow parts need, checked before anything renders.
if want hero || want demo; then
  command -v gifski >/dev/null || {
    echo "gifski is missing (brew install gifski)" >&2
    exit 1
  }
fi
python3 -c 'import PIL, numpy' 2>/dev/null || {
  echo "Python 3 needs Pillow and NumPy (pip3 install pillow numpy)" >&2
  exit 1
}

# The site's dev server: its demo screen exposes the controls the hero needs only in dev.
if [ -z "${SITE_URL:-}" ]; then
  ASTRO="$SITE_DIR/node_modules/.bin/astro"
  SITE_URL="$(cd "$SITE_DIR" && "$ASTRO" dev status 2>/dev/null | grep -o 'http://localhost:[0-9]*' | head -1 || true)"
  if [ -z "$SITE_URL" ]; then
    PORT=4399
    # Astro moves to another port when this one is taken, and the pages there may be anything.
    if curl -s -o /dev/null "http://localhost:$PORT/"; then
      echo "port $PORT is taken; free it or start the site's dev server yourself" >&2
      exit 1
    fi
    (cd "$SITE_DIR" && node scripts/vendor.mjs >/dev/null)
    # In the foreground: under a coding agent, Astro would otherwise detach the server, and it
    # would keep running after this script.
    (cd "$SITE_DIR" && ASTRO_DEV_BACKGROUND=0 exec "$ASTRO" dev --port "$PORT" >"$TMP/dev.log" 2>&1) &
    SERVER=$!
    SITE_URL="http://localhost:$PORT"
    for _ in $(seq 1 90); do
      curl -fs -o /dev/null "$SITE_URL/" && break
      kill -0 "$SERVER" 2>/dev/null || break
      sleep 1
    done
    curl -fs -o /dev/null "$SITE_URL/" || {
      cat "$TMP/dev.log" >&2
      echo "the site's dev server did not start" >&2
      exit 1
    }
  fi
fi
export SITE_URL SITE_DIR
echo "  site: $SITE_URL ($SITE_DIR)"
R() { node "$C/render.mjs" "$@"; }
size() { stat -f%z "$1" 2>/dev/null || stat -c%s "$1"; }

# gif <frames dir> <fps> <width> <out.gif> <max bytes>: the best quality that fits, never lossy
# (gifski's lossy mode leaves ghosts of faded parts), then checked against its frames.
gif() {
  local dir="$1" fps="$2" w="$3" out="$4" max="$5" q s=0 tmp="$TMP/$(basename "$4")"
  for q in 90 85 80 75 70 65 60; do
    gifski --quiet --fps "$fps" --width "$w" --quality "$q" --motion-quality 100 --lossy-quality 100 -o "$tmp" "$dir"/f*.png
    s=$(size "$tmp")
    if [ "$s" -le "$max" ]; then
      echo "  $(basename "$out"): ${w}px q$q ${fps} fps $((s / 1024)) KB"
      python3 "$C/frames.py" check "$tmp" "$dir" "$fps"
      cp "$tmp" "$out"
      return 0
    fi
  done
  echo "  $(basename "$out") is still $((s / 1024)) KB, over $((max / 1024)) KB; left as it was" >&2
  return 1
}

if want buttons; then
  plist() { /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$1" 2>/dev/null ||
    python3 -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["CFBundleShortVersionString"])' "$1"; }
  json() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$1"; }
  VERSIONS="{\"mac\":\"$(plist "$REPO/Resources/Info.plist")\",\"windows\":\"$(json "$REPO/windows/src-tauri/tauri.conf.json")\",\"linux\":\"$(json "$REPO/windows/src-tauri/tauri.linux.conf.json")\"}"
  export VERSIONS
  echo "  versions: $VERSIONS"
  R buttons "$TMP/buttons" >"$TMP/buttons.json"
  mkdir -p "$READ/download" "$READ/social"
  for os in mac windows linux; do cp "$TMP/buttons/$os.png" "$READ/download/$os.png"; done
  cp "$TMP/buttons/x.png" "$READ/social/x.png"
  echo "  buttons done; their sizes in CSS pixels, for the widths in README.md: $(cat "$TMP/buttons.json")"
fi

if want grids; then
  R grids "$TMP/grids" >/dev/null
  mkdir -p "$READ/agents" "$READ/terminals"
  cp "$TMP/grids/agents.png" "$READ/agents/agents.png"
  cp "$TMP/grids/terminals.png" "$READ/terminals/terminals.png"
  echo "  grids done"
fi

if want hero; then
  R hero "$TMP/hero" >"$TMP/hero.json"
  read -r FPS LOOP BLEND STILL < <(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["fps"], d["loop"], d["blend"], d["still"])' "$TMP/hero.json")
  python3 "$C/frames.py" stack "$TMP/hero" "$TMP/hero-full" "$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["layers"]))' "$TMP/hero.json")"
  python3 "$C/frames.py" loop "$TMP/hero-full" "$TMP/hero-loop" "$LOOP" "$BLEND"
  # The README shows it about 1000 px wide.
  gif "$TMP/hero-loop" "$FPS" 1280 "$BRAND/openbar-hero.gif" "$HERO_MAX"
  # A still with the islands open, and the repository's social preview: its top half, 1280 x 640.
  python3 - "$TMP/hero-loop/f$(printf %05d "$STILL").png" "$BRAND/openbar-hero.png" "$BRAND/social-preview.png" <<'PY'
import sys
from PIL import Image
still = Image.open(sys.argv[1]).convert("RGB")
still.save(sys.argv[2], optimize=True)
w = still.width
top = still.crop((0, 0, w, w // 2)).resize((1280, 640), Image.LANCZOS)
top.save(sys.argv[3], optimize=True)
PY
  echo "  hero done"
fi

if want demo; then
  R demo "$TMP/demo" >"$TMP/demo.json"
  FPS="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["fps"])' "$TMP/demo.json")"
  python3 "$C/frames.py" fadeout "$TMP/demo" "$TMP/demo-end" "$((FPS * 6 / 10))"
  gif "$TMP/demo-end" "$FPS" 1200 "$READ/openbar-demo.gif" "$DEMO_MAX"
  echo "  demo done: $(cat "$TMP/demo.json")"
fi
