#!/usr/bin/env bash
# Assemble the KernelSU module from a pinned upstream release.
# Required env:
#   UPSTREAM_TARBALL, UPSTREAM_SHA256, UPSTREAM_TAG, VERSION, VERSION_CODE,
#   ROOTFS_TARBALL, REPO (owner/name)
# Optional: WORK_DIR, OUT_DIR (default: dist)
set -euo pipefail

: "${UPSTREAM_TARBALL:?}" "${UPSTREAM_SHA256:?}" "${UPSTREAM_TAG:?}" \
  "${VERSION:?}" "${VERSION_CODE:?}" "${ROOTFS_TARBALL:?}" "${REPO:?}"

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT_DIR=${OUT_DIR:-$ROOT/dist}
WORK=${WORK_DIR:-$(mktemp -d)}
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

mkdir -p "$MROOT/defaults" "$MROOT/payload/manager" "$MROOT/payload/upstream" "$MROOT/payload/run"
cp -a "$ROOT/module/run/." "$MROOT/payload/run/"
chmod 755 "$MROOT/payload/run"/*.sh

# Manager panel: server + built static web UI. Tests and bytecode are not runtime.
rsync -a --exclude='tests' --exclude='__pycache__' --exclude='*.pyc' \
  "$SRC/server/" "$MROOT/payload/manager/server/"
mkdir -p "$MROOT/payload/manager/web"
cp -a "$SRC/web/out" "$MROOT/payload/manager/web/out"

# Upstream gateway: binaries at /app/upstream (matching its container image layout).
for b in wb2api signin_bin login credit trial_bin activity_bin; do
  cp "$BIN_OUT/$b" "$MROOT/payload/upstream/$b"
  chmod 755 "$MROOT/payload/upstream/$b"
done
for f in "$SRC/upstream/"*.sh; do
  [ -f "$f" ] && cp "$f" "$MROOT/payload/upstream/"
done
for f in config.example.json .upstream-id UPSTREAM-SRC.txt LICENSE README.md; do
  [ -f "$SRC/upstream/$f" ] && cp "$SRC/upstream/$f" "$MROOT/payload/upstream/"
done
cp -a "$SRC/upstream/scripts" "$MROOT/payload/upstream/scripts"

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

cp "$ROOTFS_TARBALL" "$MROOT/rootfs.tar.gz"

sed -e "s|@VERSION@|$VERSION|g" -e "s|@VERSION_CODE@|$VERSION_CODE|g" -e "s|@REPO@|$REPO|g" \
  "$ROOT/module/module.prop.in" > "$MROOT/module.prop"

chmod 644 "$MROOT/module.prop"
find "$MROOT/rootfs.tar.gz" "$MROOT/bin" "$MROOT/lib" -maxdepth 1 -type f -exec chmod 755 {} + 2>/dev/null || true

ZIP="workbuddy_ksu-${VERSION}.zip"
rm -f "$OUT_DIR/$ZIP"
( cd "$MROOT" && zip -qr9 "$OUT_DIR/$ZIP" . )
echo "[build] wrote $OUT_DIR/$ZIP ($(du -h "$OUT_DIR/$ZIP" | awk '{print $1}'))"

cat > "$OUT_DIR/module-meta.json" <<EOF
{
  "version": "$VERSION",
  "versionCode": $VERSION_CODE,
  "upstream": "$UPSTREAM_TAG",
  "upstream_sha256": "$UPSTREAM_SHA256",
  "zip": "$ZIP"
}
EOF
