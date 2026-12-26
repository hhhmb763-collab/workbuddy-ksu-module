#!/system/bin/sh
# late_start service: wait until Android reports boot completed (and network has
# had time to come up), then start the stack in the background when enabled.
MODDIR=${0%/*}
STATE=${WB_DATA_DIR:-/data/adb/workbuddy}
mkdir -p "$STATE/logs" 2>/dev/null
(
  i=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 90 ]; do
    sleep 1
    i=$((i + 1))
  done
  sleep 5
  sh "$MODDIR/bin/wbctl" init >/dev/null 2>&1
  sh "$MODDIR/bin/wbctl" watcher-start >/dev/null 2>&1
  sh "$MODDIR/bin/wbctl" agent-start >/dev/null 2>&1
  auto=$(sed -n 's/^AUTOSTART=//p' "$STATE/settings.env" 2>/dev/null | head -n 1)
  if [ "$auto" != "0" ]; then
    sh "$MODDIR/bin/wbctl" service start all
  fi
) >> "$STATE/logs/service.log" 2>&1 &
exit 0
