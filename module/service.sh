#!/system/bin/sh
# late_start service: wait until Android reports boot completed (and network has
# had time to come up), then start the stack in the background when enabled.
MODDIR=${0%/*}
mkdir -p /data/adb/workbuddy/logs 2>/dev/null
(
  i=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 90 ]; do
    sleep 1
    i=$((i + 1))
  done
  sleep 5
  sh "$MODDIR/bin/wbctl" init >/dev/null 2>&1
  sh "$MODDIR/bin/wbctl" watcher-start >/dev/null 2>&1
  auto=$(sed -n 's/^AUTOSTART=//p' /data/adb/workbuddy/settings.env 2>/dev/null | head -n 1)
  if [ "$auto" != "0" ]; then
    sh "$MODDIR/bin/wbctl" service start all
  fi
) >> /data/adb/workbuddy/logs/service.log 2>&1 &
exit 0
