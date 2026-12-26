#!/usr/bin/env bash
# Watch ithtelab/workbuddy-manager releases, adapt the module metadata and run
# the same cloud release pipeline. Safe to run from a cron/systemd timer or
# GitHub Actions schedule; logs to monitor-upstream.log and stderr.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

LOG_FILE=${MONITOR_LOG:-$ROOT/monitor-upstream.log}
UPSTREAM_REPO=${UPSTREAM_REPO:-ithtelab/workbuddy-manager}
REPO=${GITHUB_REPOSITORY:-}
FORCE_REVISION=${FORCE_REVISION:-0}
DRY_RUN=0
PREPARE_ONLY=0
NO_WAIT=0

usage() {
  cat <<'USAGE'
Usage: scripts/monitor-upstream.sh [--dry-run] [--prepare-only] [--no-wait] [--force-revision]
  --dry-run       只检测与校验，不修改文件、不推送、不发布
  --prepare-only  更新本地 upstream.json/version.json，不提交、不触发发布
  --no-wait       触发云端构建后不等待 Release 完成
  --force-revision 上游未更新时也把 revision +1 并发布一次
Environment: GH_TOKEN / GITHUB_TOKEN, GITHUB_REPOSITORY, FORCE_REVISION=1
USAGE
}
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1;;
    --prepare-only) PREPARE_ONLY=1;;
    --no-wait) NO_WAIT=1;;
    --force-revision) FORCE_REVISION=1;;
    -h|--help) usage; exit 0;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2;;
  esac
  shift
done
case "$FORCE_REVISION" in 1|true|TRUE|yes) FORCE_REVISION=1;; *) FORCE_REVISION=0;; esac

mkdir -p "$(dirname "$LOG_FILE")"
log() {
  local line
  line="$(date -Is) [monitor] $*"
  printf '%s\n' "$line"
  printf '%s\n' "$line" >> "$LOG_FILE"
}
fail() { log "FAILED: $*"; exit 1; }
on_err() { log "FAILED (exit $1) at line $2: $3"; }
trap 'on_err $? $LINENO "$BASH_COMMAND"' ERR

command -v gh >/dev/null || fail "gh CLI is required"
command -v jq >/dev/null || fail "jq is required"
command -v curl >/dev/null || fail "curl is required"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "not inside a git checkout"
if [ -z "$REPO" ]; then
  REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || true)
  [ -n "$REPO" ] || fail "cannot determine repository; set GITHUB_REPOSITORY"
fi
gh auth status >/dev/null 2>&1 || fail "gh is not authenticated"

log "start: repo=$REPO upstream=$UPSTREAM_REPO force_revision=$FORCE_REVISION"

REL_JSON=$(gh api "repos/$UPSTREAM_REPO/releases/latest") || fail "cannot query latest upstream release"
LATEST_TAG=$(jq -r '.tag_name // empty' <<<"$REL_JSON")
[ -n "$LATEST_TAG" ] || fail "latest release has no tag_name"
log "upstream latest release: $LATEST_TAG"

CURRENT_TAG=$(jq -r '.tag // empty' upstream.json 2>/dev/null || true)
CURRENT_REV=$(jq -r '.revision // 1' version.json 2>/dev/null || echo 1)
log "module currently pinned to: ${CURRENT_TAG:-<none>} (revision $CURRENT_REV)"

IS_NEWER=0
if [ "$LATEST_TAG" != "$CURRENT_TAG" ]; then
  if [ -z "$CURRENT_TAG" ] || [ "$(printf '%s\n%s\n' "$CURRENT_TAG" "$LATEST_TAG" | sort -V | tail -n 1)" = "$LATEST_TAG" ]; then
    IS_NEWER=1
  fi
fi

if [ "$IS_NEWER" = "0" ] && [ "$FORCE_REVISION" != "1" ]; then
  log "no upstream update (pinned=$CURRENT_TAG latest=$LATEST_TAG); nothing to do"
  exit 0
fi

TARGET_TAG="$CURRENT_TAG"
REV="$CURRENT_REV"
WORK=$(mktemp -d)
cleanup() { rm -rf "$WORK"; }
trap 'rc=$?; cleanup; if [ $rc -ne 0 ]; then log "FAILED (exit $rc) at line $LINENO: $BASH_COMMAND"; fi' EXIT

if [ "$IS_NEWER" = "1" ]; then
  TARGET_TAG="$LATEST_TAG"
  REV=1
  ASSET="workbuddy-manager-${TARGET_TAG}.tar.gz"
  URL=$(jq -r --arg name "$ASSET" '.assets[]? | select(.name == $name) | .browser_download_url' <<<"$REL_JSON" | head -n 1)
  [ -n "$URL" ] || fail "release $TARGET_TAG has no asset $ASSET"
  SHA=$(jq -r '.body // empty' <<<"$REL_JSON" | tr -d '\r' | awk -v asset="$ASSET" '$2 == asset { print $1; exit }')
  [ -n "$SHA" ] || fail "release $TARGET_TAG does not publish a sha256 for $ASSET"
  [[ "$SHA" =~ ^[0-9a-f]{64}$ ]] || fail "invalid sha256 in release notes: $SHA"
  log "new upstream detected: $TARGET_TAG (asset=$ASSET sha256=$SHA)"
  curl -fsSL "$URL" -o "$WORK/$ASSET" || fail "download failed: $URL"
  ACTUAL=$(sha256sum "$WORK/$ASSET" | awk '{print $1}')
  [ "$ACTUAL" = "$SHA" ] || fail "download sha256 mismatch: got $ACTUAL expected $SHA"
  log "download verified: $ASSET"
  tar -xzf "$WORK/$ASSET" -C "$WORK" || fail "cannot extract release asset"
  SRC="$WORK/workbuddy-manager-${TARGET_TAG}"
  for f in server/main.py server/requirements.txt web/out/index.html upstream/go.mod upstream/cmd/server/main.go; do
    [ -f "$SRC/$f" ] || fail "upstream release missing required file: $f"
  done
  UPSTREAM_ID=""
  [ -f "$SRC/upstream/.upstream-id" ] && UPSTREAM_ID=$(tr -d '\r\n' < "$SRC/upstream/.upstream-id")
  PUBLISHED_AT=$(jq -r '.published_at // empty' <<<"$REL_JSON")
  RELEASE_URL=$(jq -r '.html_url // empty' <<<"$REL_JSON")
  cp upstream.json "$WORK/upstream.json.bak"
  cp version.json "$WORK/version.json.bak"
  jq -n --arg tag "$TARGET_TAG" --arg asset "$ASSET" --arg url "$URL" --arg sha "$SHA" \
        --arg upstream_id "$UPSTREAM_ID" --arg published_at "$PUBLISHED_AT" --arg release_url "$RELEASE_URL" \
        '{tag:$tag, asset:$asset, url:$url, sha256:$sha, upstream_id:$upstream_id, published_at:$published_at, release_url:$release_url}' \
        > "$WORK/upstream.json.new"
  log "upstream release verified (source/web/upstream present, sha256 ok)"
else
  REV=$((CURRENT_REV + 1))
  log "no upstream change; forced revision bump: $CURRENT_REV -> $REV"
  cp upstream.json "$WORK/upstream.json.bak" 2>/dev/null || true
  cp version.json "$WORK/version.json.bak" 2>/dev/null || true
fi

BASE_TAG=${TARGET_TAG#v}
if [[ ! "$BASE_TAG" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+) ]]; then
  fail "unsupported upstream tag format: $TARGET_TAG"
fi
MAJOR=${BASH_REMATCH[1]}; MINOR=${BASH_REMATCH[2]}; PATCH=${BASH_REMATCH[3]}
VERSION="v${MAJOR}.${MINOR}.${PATCH}-r${REV}"
VERSION_CODE=$(( MAJOR * 1000000 + MINOR * 10000 + PATCH * 100 + REV ))
log "target module version: $VERSION (versionCode=$VERSION_CODE)"

if [ "$DRY_RUN" = "1" ]; then
  log "dry-run: would publish $VERSION; metadata not modified"
  exit 0
fi

if [ -f "$WORK/upstream.json.new" ]; then
  mv "$WORK/upstream.json.new" upstream.json
  log "upstream.json updated"
fi

jq -n --arg version "$VERSION" --argjson code "$VERSION_CODE" --arg upstream "$TARGET_TAG" --argjson revision "$REV" \
   '{version:$version, versionCode:$code, upstream:$upstream, revision:$revision}' > version.json.tmp
mv version.json.tmp version.json
log "version.json updated"

if [ "$PREPARE_ONLY" = "1" ]; then
  log "prepare-only: stopping before git commit"
  exit 0
fi

git config user.name "workbuddy-ksu-bot"
git config user.email "workbuddy-ksu-bot@users.noreply.github.com"
git add upstream.json version.json
if git diff --cached --quiet; then
  fail "metadata did not change"
fi
git commit -m "chore(release): ${VERSION} (upstream ${TARGET_TAG})" >/dev/null
COMMIT=$(git rev-parse HEAD)
log "committed $COMMIT"
git push origin HEAD:main || fail "git push to main failed"
log "pushed metadata to main"

if [ "$NO_WAIT" = "1" ]; then
  log "dispatching release workflow (no wait)"
fi
gh workflow run release.yml --repo "$REPO" --ref main || fail "cannot dispatch release.yml"
log "release workflow dispatched"

[ "$NO_WAIT" = "1" ] && { log "done (no-wait); release URL: https://github.com/$REPO/actions/workflows/release.yml"; exit 0; }

RUN_ID=""
for _ in $(seq 1 60); do
  sleep 10
  RUNS=$(gh run list --repo "$REPO" --workflow release.yml --event workflow_dispatch --limit 20 \
          --json databaseId,headSha,status,conclusion 2>/dev/null || true)
  RUN_ID=$(jq -r --arg sha "$COMMIT" '.[] | select(.headSha == $sha) | .databaseId' <<<"$RUNS" 2>/dev/null | head -n 1 || true)
  [ -n "$RUN_ID" ] && break
done
[ -n "$RUN_ID" ] || fail "release workflow did not appear for commit $COMMIT"
log "release workflow run: https://github.com/$REPO/actions/runs/$RUN_ID"

for i in $(seq 1 240); do
  STATUS_JSON=$(gh run view "$RUN_ID" --repo "$REPO" --json status,conclusion 2>/dev/null || true)
  STATUS=$(jq -r '.status // empty' <<<"$STATUS_JSON" 2>/dev/null || true)
  CONCLUSION=$(jq -r '.conclusion // empty' <<<"$STATUS_JSON" 2>/dev/null || true)
  if [ "$STATUS" = "completed" ]; then
    if [ "$CONCLUSION" != "success" ]; then
      fail "release workflow failed (conclusion=$CONCLUSION): https://github.com/$REPO/actions/runs/$RUN_ID"
    fi
    log "release workflow completed successfully"
    break
  fi
  [ "$i" = "240" ] && fail "timed out waiting for release workflow: https://github.com/$REPO/actions/runs/$RUN_ID"
  sleep 15
done

for _ in $(seq 1 30); do
  if gh release view "$VERSION" --repo "$REPO" >/dev/null 2>&1; then
    ASSETS=$(gh release view "$VERSION" --repo "$REPO" --json url,assets --jq '.url + " " + ([.assets[].name] | join(","))' 2>/dev/null || true)
    log "release published: $ASSETS"
    log "SUCCESS: upstream=$TARGET_TAG module=$VERSION"
    exit 0
  fi
  sleep 10
done
fail "release $VERSION was not found after workflow completion"
