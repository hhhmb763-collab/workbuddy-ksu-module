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
mkdir -p "$STATE/run" "$STATE/logs" 2>/dev/null
if [ -f "$PIDFILE" ]; then
  old=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
  if [ -n "$old" ] && [ "$old" != "$$" ] && kill -0 "$old" 2>/dev/null; then
    case "$(tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null)" in
      *wbwatch.sh*) exit 0 ;;
    esac
  fi
fi
echo "$$" > "$PIDFILE"

cleanup() {
  [ "$(cat "$PIDFILE" 2>/dev/null)" = "$$" ] && rm -f "$PIDFILE"
}
trap cleanup EXIT INT TERM

find_wbctl() {
  if [ -x "$ROOT/modules_update/$MODID/bin/wbctl" ]; then
    echo "$ROOT/modules_update/$MODID/bin/wbctl"
  else
    echo "$ROOT/modules/$MODID/bin/wbctl"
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
      if sh "$WB" service stop all; then was_disabled=1; else echo "[$(date '+%Y-%m-%d %H:%M:%S')] stop failed, will retry"; fi
    fi
  elif [ "$NOW" = "0" ] && [ "$was_disabled" = "1" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] module re-enabled: starting services (hot restart)"
    if [ -x "$WB" ]; then
      if sh "$WB" service start all; then was_disabled=0; else echo "[$(date '+%Y-%m-%d %H:%M:%S')] start failed, will retry"; fi
    fi
  fi
  sleep 1
done
