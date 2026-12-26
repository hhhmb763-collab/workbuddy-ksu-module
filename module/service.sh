#!/system/bin/sh
# late_start service: start the stack in the background after boot when enabled.
MODDIR=${0%/*}
mkdir -p /data/adb/workbuddy/logs 2>/dev/null
(
  sleep 8
  sh "$MODDIR/bin/wbctl" init >/dev/null 2>&1
  auto=$(sed -n 's/^AUTOSTART=//p' /data/adb/workbuddy/settings.env 2>/dev/null | head -n 1)
  if [ "$auto" != "0" ]; then
    sh "$MODDIR/bin/wbctl" service start all
  fi
) >> /data/adb/workbuddy/logs/service.log 2>&1 &
exit 0
