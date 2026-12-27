#!/usr/bin/env bash
# Assemble the KernelSU module from a pinned upstream release.
# Required env:
#   UPSTREAM_TARBALL, UPSTREAM_SHA256, UPSTREAM_TAG, VERSION, VERSION_CODE,
#   ROOTFS_TARBALL, REPO (owner/name)
# Optional: WORK_DIR, OUT_DIR (default: dist)
set -euo pipefail

: "${UPSTREAM_TARBALL:?}" "${UPSTREAM_SHA256:?}" "${UPSTREAM_TAG:?}" \
  "${VERSION:?}" "${VERSION_CODE:?}" "${ROOTFS_TARBALL:?}" "${REPO:?}" "${CLOUDFLARED_BIN:?}"

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
abspath() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s\n' "$PWD/$1" ;;
  esac
}
OUT_DIR=$(abspath "${OUT_DIR:-$ROOT/dist}")
if [ -n "${WORK_DIR:-}" ]; then WORK=$(abspath "$WORK_DIR"); else WORK=$(mktemp -d); fi
UPSTREAM_TARBALL=$(abspath "$UPSTREAM_TARBALL")
ROOTFS_TARBALL=$(abspath "$ROOTFS_TARBALL")
CLOUDFLARED_BIN=$(abspath "$CLOUDFLARED_BIN")
[ -f "$CLOUDFLARED_BIN" ] || { echo "cloudflared binary missing: $CLOUDFLARED_BIN" >&2; exit 1; }
mkdir -p "$WORK" "$OUT_DIR"

cleanup() { [ -n "${KEEP_WORK:-}" ] || rm -rf "$WORK"; }
trap cleanup EXIT

echo "[build] verify upstream tarball"
ACTUAL=$(sha256sum "$UPSTREAM_TARBALL" | awk '{print $1}')
if [ "$ACTUAL" != "$UPSTREAM_SHA256" ]; then
  echo "[build] sha256 mismatch: got $ACTUAL expected $UPSTREAM_SHA256" >&2
  exit 1
fi

mkdir -p "$WORK/src"
tar -xzf "$UPSTREAM_TARBALL" -C "$WORK/src"
SRC=$(find "$WORK/src" -mindepth 1 -maxdepth 1 -type d | head -n 1)
[ -n "$SRC" ] || { echo "[build] empty upstream archive" >&2; exit 1; }
for f in server/main.py server/requirements.txt web/out/index.html upstream/go.mod upstream/cmd/server/main.go; do
  [ -f "$SRC/$f" ] || { echo "[build] upstream archive missing $f" >&2; exit 1; }
done
echo "[build] upstream root: $SRC"

echo "[build] build arm64 binaries"
BIN_OUT="$WORK/bin"
mkdir -p "$BIN_OUT"
(
  cd "$SRC/upstream"
  export CGO_ENABLED=0 GOOS=linux GOARCH=arm64
  go build -trimpath -ldflags="-s -w" -o "$BIN_OUT/wb2api" ./cmd/server
  go build -trimpath -ldflags="-s -w" -o "$BIN_OUT/signin_bin" ./cmd/signin
  go build -trimpath -ldflags="-s -w" -o "$BIN_OUT/login" ./cmd/login
  go build -trimpath -ldflags="-s -w" -o "$BIN_OUT/credit" ./cmd/credit
  go build -trimpath -ldflags="-s -w" -o "$BIN_OUT/trial_bin" ./cmd/trial
  go build -trimpath -ldflags="-s -w" -o "$BIN_OUT/activity_bin" ./cmd/activity
)

echo "[build] assemble module"
MROOT="$WORK/module-root"
rm -rf "$MROOT"
mkdir -p "$MROOT"
cp -a "$ROOT/module/." "$MROOT/"
rm -f "$MROOT/module.prop.in"
rm -rf "$MROOT/run" "$MROOT/defaults"

mkdir -p "$MROOT/defaults" "$MROOT/payload/manager" "$MROOT/payload/upstream" "$MROOT/payload/run" "$MROOT/payload/cloudflared"
cp -a "$ROOT/module/run/." "$MROOT/payload/run/"
chmod 755 "$MROOT/payload/run"/*.sh

# Manager panel: server + built static web UI. Tests and bytecode are not runtime.
rsync -a --exclude='tests' --exclude='__pycache__' --exclude='*.pyc' --exclude='deploy' \
  "$SRC/server/" "$MROOT/payload/manager/server/"
mkdir -p "$MROOT/payload/manager/web"
cp -a "$SRC/web/out" "$MROOT/payload/manager/web/out"

# Upstream gateway: binaries at /app/upstream (matching its container image layout).
for b in wb2api signin_bin login credit trial_bin activity_bin; do
  cp "$BIN_OUT/$b" "$MROOT/payload/upstream/$b"
  chmod 755 "$MROOT/payload/upstream/$b"
done
for f in login.sh signin.sh credit.sh trial.sh; do
  [ -f "$SRC/upstream/$f" ] && cp "$SRC/upstream/$f" "$MROOT/payload/upstream/"
done
for f in config.example.json .upstream-id UPSTREAM-SRC.txt LICENSE README.md; do
  [ -f "$SRC/upstream/$f" ] && cp "$SRC/upstream/$f" "$MROOT/payload/upstream/"
done
mkdir -p "$MROOT/payload/upstream/scripts"
for f in global_region.py task_common.py task_runner.py school_open_day_2026.py; do
  [ -f "$SRC/upstream/scripts/$f" ] && cp "$SRC/upstream/scripts/$f" "$MROOT/payload/upstream/scripts/"
done

# Default upstream config: paths point into the persistent /data mount; the API
# key placeholder is replaced with a random key on first boot by wbctl.
python3 - "$SRC/upstream/config.example.json" "$MROOT/defaults/upstream-config.json" <<'PY'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
cfg = json.load(open(src, encoding='utf-8'))
cfg['listen'] = '127.0.0.1:7863'
cfg['auth_dir'] = '/data/auths'
cfg['state_file'] = '/data/state/state.json'
cfg['api_key'] = '__WB_API_KEY__'
cfg.setdefault('admin', {})['enabled'] = True
json.dump(cfg, open(dst, 'w', encoding='utf-8'), ensure_ascii=False, indent=2)
open(dst, 'a', encoding='utf-8').write('\n')
PY

mkdir -p "$MROOT/payload/cloudflared"
cp "$CLOUDFLARED_BIN" "$MROOT/payload/cloudflared/cloudflared"
chmod 755 "$MROOT/payload/cloudflared/cloudflared"

cp "$ROOTFS_TARBALL" "$MROOT/rootfs.tar.gz"

sed -e "s|@VERSION@|$VERSION|g" -e "s|@VERSION_CODE@|$VERSION_CODE|g" -e "s|@REPO@|$REPO|g" \
  "$ROOT/module/module.prop.in" > "$MROOT/module.prop"

chmod 644 "$MROOT/module.prop"
if [ -d "$ROOT/licenses" ]; then mkdir -p "$MROOT/licenses" && cp -a "$ROOT/licenses/." "$MROOT/licenses/"; fi
[ -f "$ROOT/THIRD_PARTY.md" ] && cp "$ROOT/THIRD_PARTY.md" "$MROOT/"
[ -f "$ROOT/LICENSE" ] && cp "$ROOT/LICENSE" "$MROOT/LICENSE"
find "$MROOT/rootfs.tar.gz" "$MROOT/bin" "$MROOT/lib" "$MROOT/libexec" -type f -exec chmod 755 {} + 2>/dev/null || true
chmod 755 "$MROOT"/bin/wbwatch.sh "$MROOT"/bin/wbhostd.sh 2>/dev/null || true
chmod 755 "$MROOT"/payload/run/*.sh \
  "$MROOT"/payload/upstream/wb2api "$MROOT"/payload/upstream/signin_bin \
  "$MROOT"/payload/upstream/login "$MROOT"/payload/upstream/credit \
  "$MROOT"/payload/upstream/trial_bin "$MROOT"/payload/upstream/activity_bin \
  "$MROOT"/payload/upstream/*.sh "$MROOT"/payload/upstream/scripts/*.py 2>/dev/null || true
chmod 755 "$MROOT"/service.sh "$MROOT"/action.sh "$MROOT"/uninstall.sh \
  "$MROOT"/emulated-soft-reboot.sh "$MROOT"/hotinstall.sh "$MROOT"/hotinstall-bg.sh "$MROOT"/customize.sh 2>/dev/null || true

ZIP="workbuddy_ksu-${VERSION}.zip"
rm -f "$OUT_DIR/$ZIP"
python3 "$ROOT/scripts/pack-module.py" "$MROOT" "$OUT_DIR/$ZIP"
echo "[build] wrote $OUT_DIR/$ZIP ($(du -h "$OUT_DIR/$ZIP" | awk '{print $1}'))"

ZIP_SHA256=$(sha256sum "$OUT_DIR/$ZIP" | awk '{print $1}')
cat > "$OUT_DIR/module-meta.json" <<EOF
{
  "version": "$VERSION",
  "versionCode": $VERSION_CODE,
  "upstream": "$UPSTREAM_TAG",
  "upstream_sha256": "$UPSTREAM_SHA256",
  "zip": "$ZIP",
  "zip_sha256": "$ZIP_SHA256"
}
EOF
