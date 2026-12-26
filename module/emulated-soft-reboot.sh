#!/system/bin/sh
# This KernelSU hook has a ~5 second budget: stop fast and in parallel-safe order.
MODDIR=${0%/*}
WB_LOCK_WAIT=1 WB_STOP_WAIT=1 sh "$MODDIR/bin/wbctl" service stop all >/dev/null 2>&1
exit 0
