#!/system/bin/sh
# KernelSU Action button: start the services (idempotent) and print status.
MODDIR=${0%/*}
sh "$MODDIR/bin/wbctl" init >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" service start all
sh "$MODDIR/bin/wbctl" status
