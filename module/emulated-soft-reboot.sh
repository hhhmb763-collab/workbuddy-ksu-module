#!/system/bin/sh
MODDIR=${0%/*}
sh "$MODDIR/bin/wbctl" service stop all >/dev/null 2>&1
exit 0
