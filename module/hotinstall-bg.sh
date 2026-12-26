#!/system/bin/sh
# Detached worker for hotinstall.sh. Runs in its own session (setsid) so the
# KernelSU installer never waits for it and the service restart survives the
# installer's stdio/process-group cleanup.
MODDIR=${0%/*}
STATE=${WB_DATA_DIR:-/data/adb/workbuddy}
LOGDIR="$STATE/logs"
# Close inherited installer descriptors, but never fd 10: BusyBox ash and dash
# keep the running script itself on fd 10, and closing it aborts this worker.
for fd in 3 4 5 6 7 8 9 11 12 13 14 15; do
  [ -e "/proc/self/fd/$fd" ] && eval "exec $fd>&-" 2>/dev/null
done
WB=$(sh "$MODDIR/bin/wbctl" status 2>/dev/null)
was_running=0
case "$WB" in
  *'"upstream_running":true'*|*'"manager_running":true'*) was_running=1 ;;
esac
auto=$(sed -n 's/^AUTOSTART=//p' "$STATE/settings.env" 2>/dev/null | head -n 1)
disabled=0
ROOT=${WB_MODULES_ROOT:-/data/adb}
for base in "$ROOT/modules" "$ROOT/modules_update" "$MODDIR"; do
  [ -f "$base/workbuddy_ksu/disable" ] && disabled=1
  [ -f "$base/workbuddy_ksu/remove" ] && disabled=1
done
sh "$MODDIR/bin/wbctl" agent-stop >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" watcher-stop >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" agent-start >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" watcher-start >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" service stop all
if [ "$disabled" = "0" ] && { [ "$was_running" = "1" ] || [ "$auto" != "0" ]; }; then
  sh "$MODDIR/bin/wbctl" service start all
fi
