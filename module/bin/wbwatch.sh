#!/system/bin/sh
# Hot disable/enable watcher for the KernelSU module.
# KernelSU "停用模块" writes /data/adb/modules/workbuddy_ksu/disable and
# "启用模块" removes it without rebooting. This watcher (copied to the
# persistent data dir so module updates cannot remove it) stops services on
# disable and hot-starts them on re-enable. A "remove" marker stops services
# and exits.
MODID=workbuddy_ksu
ROOT=${WB_MODULES_ROOT:-/data/adb}
STATE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PIDFILE="$STATE/run/watcher.pid"
LOCKDIR="$STATE/run/watcher.lock"
mkdir -p "$STATE/run" "$STATE/logs" 2>/dev/null
# Singleton lock: a PID file alone can be overwritten by a newer watcher while
# an older instance is still running.
i=0
while ! mkdir "$LOCKDIR" 2>/dev/null; do
  owner=$(cat "$LOCKDIR/pid" 2>/dev/null)
  if [ -z "$owner" ]; then
    # The winner may have created the directory but not written its PID yet.
    sleep 0.2
    owner=$(cat "$LOCKDIR/pid" 2>/dev/null)
  fi
  if [ -n "$owner" ] && kill -0 "$owner" 2>/dev/null; then
    case "$(tr '\0' ' ' < "/proc/$owner/cmdline" 2>/dev/null)" in
      *wbwatch.sh*) exit 0 ;;
    esac
  fi
  stale="$LOCKDIR.stale.$$"
  if mv "$LOCKDIR" "$stale" 2>/dev/null; then rm -rf "$stale"; fi
  i=$((i + 1))
  [ "$i" -ge 10 ] && exit 1
  sleep 0.2
done
echo "$$" > "$LOCKDIR/pid"
echo "$$" > "$PIDFILE"

cleanup() {
  [ "$(cat "$PIDFILE" 2>/dev/null)" = "$$" ] && rm -f "$PIDFILE"
  [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$$" ] && rm -rf "$LOCKDIR"
}
trap cleanup EXIT
trap 'exit 143' INT TERM

find_wbctl() {
  # Prefer the live module. A staged modules_update copy may be waiting for a
  # reboot (hot install fallback) and must not be activated early.
  if [ -x "$ROOT/modules/$MODID/bin/wbctl" ]; then
    echo "$ROOT/modules/$MODID/bin/wbctl"
  else
    echo "$ROOT/modules_update/$MODID/bin/wbctl"
  fi
}

marker_state() {
  # 0 enabled, 1 disabled, 2 remove requested
  _r=0; _d=0
  for _base in "$ROOT/modules" "$ROOT/modules_update"; do
    [ -f "$_base/$MODID/remove" ] && _r=1
    [ -f "$_base/$MODID/disable" ] && _d=1
  done
  if [ "$_r" = "1" ]; then echo 2; elif [ "$_d" = "1" ]; then echo 1; else echo 0; fi
}

WB=$(find_wbctl)
was_disabled=0
# A watcher should normally start while the module is enabled; if a disable
# marker already exists (for example a race during hot install), stop once.
INIT=$(marker_state)
if [ "$INIT" = "1" ]; then
  was_disabled=1
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] watcher start: module already disabled, stopping services"
  [ -x "$WB" ] && sh "$WB" service stop all
elif [ "$INIT" = "2" ]; then
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] watcher start: remove requested"
  [ -x "$WB" ] && sh "$WB" service stop all
  exit 0
else
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] watcher start: running (pid $$)"
fi

while true; do
  WB=$(find_wbctl)
  NOW=$(marker_state)
  if [ "$NOW" = "2" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] module remove marker: stopping services"
    [ -x "$WB" ] && sh "$WB" service stop all
    exit 0
  fi
  if [ "$NOW" = "1" ] && [ "$was_disabled" = "0" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] module disabled: stopping services (hot disable)"
    if [ -x "$WB" ]; then
      STATUS=$(sh "$WB" status 2>/dev/null)
      WAS=0
      case "$STATUS" in
        *'"upstream_running":true'*|*'"manager_running":true'*) WAS=1 ;;
      esac
      printf '%s\n' "$WAS" > "$STATE/run/hot_was_running" 2>/dev/null
      if sh "$WB" service stop all; then was_disabled=1; else echo "[$(date '+%Y-%m-%d %H:%M:%S')] stop failed, will retry"; fi
    fi
  elif [ "$NOW" = "0" ] && [ "$was_disabled" = "1" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] module re-enabled (hot restart check)"
    WANT=0
    if [ -f "$STATE/run/hot_was_running" ]; then
      [ "$(cat "$STATE/run/hot_was_running" 2>/dev/null)" = "1" ] && WANT=1
    else
      AUTO=$(sed -n 's/^AUTOSTART=//p' "$STATE/settings.env" 2>/dev/null | head -n 1)
      [ "$AUTO" != "0" ] && WANT=1
    fi
    if [ "$WANT" = "1" ] && [ -x "$WB" ]; then
      if sh "$WB" service start all; then was_disabled=0; rm -f "$STATE/run/hot_was_running"; else echo "[$(date '+%Y-%m-%d %H:%M:%S')] start failed, will retry"; fi
    else
      echo "[$(date '+%Y-%m-%d %H:%M:%S')] services were not running before disable (or autostart off); leaving stopped"
      was_disabled=0
      rm -f "$STATE/run/hot_was_running"
    fi
  fi
  sleep 3
done
