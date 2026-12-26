#!/system/bin/sh
# KernelSU hot-install hook (MODULE_HOT_RUN_SCRIPT). Runs from the NEW module
# directory after the installer swaps it in. Detach with setsid and redirect
# all stdio so the installer (30 second limit) is never blocked by service
# startup; the detached worker hot-restarts the services.
MODDIR=${0%/*}
STATE=${WB_DATA_DIR:-/data/adb/workbuddy}
LOGDIR="$STATE/logs"
mkdir -p "$LOGDIR" 2>/dev/null
if command -v setsid >/dev/null 2>&1; then
  setsid sh "$MODDIR/hotinstall-bg.sh" >> "$LOGDIR/hotinstall.log" 2>&1 < /dev/null &
else
  sh "$MODDIR/hotinstall-bg.sh" >> "$LOGDIR/hotinstall.log" 2>&1 < /dev/null &
fi
echo "WorkBuddy 热安装：服务将在后台用新文件热重启，无需重启设备"
exit 0
