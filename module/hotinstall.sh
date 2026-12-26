#!/system/bin/sh
# KernelSU hot-install hook (MODULE_HOT_RUN_SCRIPT). Runs from the NEW module
# directory after the installer swaps it in. Detach from the installer's stdio
# and hot-restart the services in the background so the install dialog never
# waits on the services (installer limit is 30 seconds).
MODDIR=${0%/*}
LOGDIR=/data/adb/workbuddy/logs
mkdir -p "$LOGDIR" 2>/dev/null
(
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
) >> "$LOGDIR/hotinstall.log" 2>&1 < /dev/null &
echo "WorkBuddy 热安装：服务将在后台用新文件热重启，无需重启设备"
exit 0
