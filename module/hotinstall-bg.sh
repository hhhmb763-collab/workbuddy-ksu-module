#!/system/bin/sh
# Detached worker for hotinstall.sh. Runs in its own session (setsid) so the
# KernelSU installer never waits for it and the service restart survives the
# installer's stdio/process-group cleanup.
MODDIR=${0%/*}
LOGDIR=/data/adb/workbuddy/logs
for fd in 3 4 5 6 7 8 9 10; do
  [ -e "/proc/self/fd/$fd" ] && eval "exec $fd>&-" 2>/dev/null
done
WB=$(sh "$MODDIR/bin/wbctl" status 2>/dev/null)
was_running=0
case "$WB" in
  *'"upstream_running":true'*|*'"manager_running":true'*) was_running=1 ;;
esac
auto=$(sed -n 's/^AUTOSTART=//p' /data/adb/workbuddy/settings.env 2>/dev/null | head -n 1)
sh "$MODDIR/bin/wbctl" watcher-stop >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" watcher-start >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" service stop all
if [ "$was_running" = "1" ] || [ "$auto" != "0" ]; then
  sh "$MODDIR/bin/wbctl" service start all
fi
