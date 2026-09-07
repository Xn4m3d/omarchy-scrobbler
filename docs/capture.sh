#!/bin/bash
# Capture README assets on a real Omarchy session: empty workspace, no
# personal bar widgets, no Last.fm username. Restores shell.json, the
# scrobbler session, and the active workspace on the way out.

set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCS="$REPO/docs"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/scrobbler-capture.XXXXXX")"
PLUGIN_ID="xn4m3d.scrobbler"
STAGE_WS="${SCROBBLER_CAPTURE_WS:-8}"
FPS="${SCROBBLER_CAPTURE_FPS:-10}"

hypr() { hyprctl dispatch "$1" >/dev/null 2>&1; }
focus_ws() { hypr "hl.dsp.focus({ workspace = \"$1\" })"; }

_saved_ws=""
_saved_awake=""
_saved_shell=""
_saved_scrobbler=""

stage_enter() {
  mkdir -p "$DOCS" "$WORK"
  _saved_ws=$(hyprctl activeworkspace -j | jq -r '.id')
  _saved_awake=$([[ -f $HOME/.local/state/omarchy/indicators/stay-awake ]] && echo on || echo off)
  omarchy-toggle-idle stay-awake >/dev/null 2>&1 || true

  _saved_shell="$WORK/shell.json"
  cp "$HOME/.config/omarchy/shell.json" "$_saved_shell"

  _saved_scrobbler="$WORK/scrobbler.json"
  if [[ -f $HOME/.config/omarchy/scrobbler.json ]]; then
    cp "$HOME/.config/omarchy/scrobbler.json" "$_saved_scrobbler"
    chmod 600 "$_saved_scrobbler"
  fi

  python3 - "$_saved_shell" "$HOME/.config/omarchy/shell.json" <<'PY'
import json, sys
src, dest = sys.argv[1], sys.argv[2]
cfg = json.loads(open(src).read())
cfg["bar"]["layout"] = {
    "left": [{"id": "omarchy.menu"}, {"id": "omarchy.workspaces"}],
    "center": [{
        "id": "omarchy.clock",
        "format": "HH:mm",
        "formatAlt": "d MMMM yyyy",
        "verticalFormat": "HH\n—\nmm",
    }],
    "right": [
        {"id": "omarchy.media"},
        {"id": "xn4m3d.scrobbler", "showInBar": True},
        {"id": "omarchy.audio"},
    ],
}
open(dest, "w").write(json.dumps(cfg, indent=2) + "\n")
PY

  focus_ws "$STAGE_WS"
  sleep 0.9
}

write_scrobbler() {
  python3 - "$HOME/.config/omarchy/scrobbler.json" "$@" <<'PY'
import json, os, sys
path = sys.argv[1]
mode = sys.argv[2]
cfg = {
    "apiKey": "",
    "apiSecret": "",
    "sessionKey": "",
    "username": "",
    "requirePlaybackStream": True,
    "ignoreBrowsers": True,
    "scrobbleEnabled": True,
}
if mode == "demo":
    cfg.update(apiKey="demo", apiSecret="demo", sessionKey="demo", username="demo")
os.makedirs(os.path.dirname(path), exist_ok=True)
open(path, "w").write(json.dumps(cfg, indent=2) + "\n")
os.chmod(path, 0o600)
PY
  sleep 0.4
}

panel_open() {
  omarchy-shell shell summon "$PLUGIN_ID" >/dev/null 2>&1 || true
  sleep 0.7
}

panel_close() {
  omarchy-shell shell hide "$PLUGIN_ID" >/dev/null 2>&1 || true
  sleep 0.3
}

shot() {
  local dest="$1"
  grim "$WORK/full.png"
  magick "$WORK/full.png" "$dest"
}

crop_panel() {
  local src="$1"
  local dest="$2"
  python3 - "$src" "$dest" <<'PY'
import json, subprocess, sys
src, dest = sys.argv[1], sys.argv[2]
layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"]))
scale = 1.0
try:
    mons = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
    if mons:
        scale = float(mons[0].get("scale") or 1)
except Exception:
    pass
geom = None
for data in layers.values():
    for items in (data.get("levels") or {}).values():
        for it in items:
            ns = str(it.get("namespace") or "")
            if ns in ("omarchy-bar", "omarchy-background"):
                continue
            w, h = int(it.get("w") or 0), int(it.get("h") or 0)
            if w >= 240 and h >= 120:
                geom = it
x = int(round((geom["x"] if geom else 900) * scale))
y = int(round((geom["y"] if geom else 0) * scale))
w = int(round((geom["w"] if geom else 420) * scale))
h = int(round((geom["h"] if geom else 480) * scale))
pad = int(round(18 * scale))
x = max(0, x - pad)
y = max(0, y - pad)
w += pad * 2
h += pad * 2
subprocess.check_call(["magick", src, "-crop", f"{w}x{h}+{x}+{y}", "+repage", dest])
PY
}

record_gif() {
  local dest="$1"
  local frames="$WORK/frames"
  rm -rf "$frames"
  mkdir -p "$frames"
  local i=0
  local n=$((FPS * 3))
  while (( i < n )); do
    grim "$frames/$(printf '%03d' "$i").png"
    i=$((i + 1))
    sleep "$(python3 -c "print(1/$FPS)")"
  done
  ffmpeg -y -loglevel error -framerate "$FPS" -i "$frames/%03d.png" \
    -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" -pix_fmt yuv420p "$WORK/clip.mp4"
  ffmpeg -y -loglevel error -i "$WORK/clip.mp4" -vf "fps=$FPS,scale=800:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse" "$dest"
}

stage_leave() {
  panel_close || true
  [[ -n $_saved_ws ]] && focus_ws "$_saved_ws"
  [[ $_saved_awake == "off" ]] && omarchy-toggle-idle allow-idle >/dev/null 2>&1 || true
  [[ -n $_saved_shell && -f $_saved_shell ]] && cp "$_saved_shell" "$HOME/.config/omarchy/shell.json"
  if [[ -n $_saved_scrobbler && -f $_saved_scrobbler ]]; then
    cp "$_saved_scrobbler" "$HOME/.config/omarchy/scrobbler.json"
    chmod 600 "$HOME/.config/omarchy/scrobbler.json"
  fi
  rm -rf "$WORK"
}

trap stage_leave EXIT

stage_enter
panel_close

# 1. Empty desktop + bar
write_scrobbler empty
sleep 0.5
shot "$DOCS/bar.png"

# 2. Setup panel (disconnected, no keys)
panel_open
shot "$WORK/setup-full.png"
crop_panel "$WORK/setup-full.png" "$DOCS/setup.png"
panel_close

# 3. Connected panel (demo user, no personal account)
write_scrobbler demo
sleep 0.5
panel_open
shot "$WORK/panel-full.png"
crop_panel "$WORK/panel-full.png" "$DOCS/panel.png"
cp "$DOCS/panel.png" "$REPO/preview.png"

# 4. Short GIF: panel already open on the empty desktop
record_gif "$WORK/raw.gif"
crop_panel "$WORK/frames/000.png" "$WORK/gif-ref.png" || true
# Rebuild gif from cropped frames if we can locate the panel crop.
python3 - "$WORK/frames" "$DOCS/scrobbling.gif" "$FPS" <<'PY'
import json, os, subprocess, sys, glob
frames_dir, dest, fps = sys.argv[1], sys.argv[2], sys.argv[3]
layers = json.loads(subprocess.check_output(["hyprctl", "layers", "-j"]))
scale = 1.0
try:
    mons = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"]))
    if mons:
        scale = float(mons[0].get("scale") or 1)
except Exception:
    pass
geom = None
for data in layers.values():
    for items in (data.get("levels") or {}).values():
        for it in items:
            ns = str(it.get("namespace") or "")
            if ns in ("omarchy-bar", "omarchy-background"):
                continue
            w, h = int(it.get("w") or 0), int(it.get("h") or 0)
            if w >= 240 and h >= 120:
                geom = it
if not geom:
    subprocess.check_call(["cp", os.path.join(os.path.dirname(frames_dir), "raw.gif"), dest])
    raise SystemExit(0)
pad = int(round(18 * scale))
x = max(0, int(round(geom["x"] * scale)) - pad)
y = max(0, int(round(geom["y"] * scale)) - pad)
w = int(round(geom["w"] * scale)) + pad * 2
h = int(round(geom["h"] * scale)) + pad * 2
out = os.path.join(os.path.dirname(frames_dir), "cropped")
os.makedirs(out, exist_ok=True)
files = sorted(glob.glob(os.path.join(frames_dir, "*.png")))
for i, f in enumerate(files):
    subprocess.check_call(["magick", f, "-crop", f"{w}x{h}+{x}+{y}", "+repage", os.path.join(out, f"{i:03d}.png")])
subprocess.check_call([
    "ffmpeg", "-y", "-loglevel", "error", "-framerate", fps,
    "-i", os.path.join(out, "%03d.png"),
    "-vf", f"fps={fps},scale=720:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
    dest,
])
PY

echo "wrote:"
ls -l "$DOCS"/*.png "$DOCS"/*.gif "$REPO/preview.png"
