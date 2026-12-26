#!/system/bin/sh
# Stop the services on uninstall. User data under /data/adb/workbuddy is kept
# on purpose so a reinstall or module update never loses accounts or settings.
MODDIR=${0%/*}
sh "$MODDIR/bin/wbctl" service stop all >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" watcher-stop >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" agent-stop >/dev/null 2>&1
exit 0
