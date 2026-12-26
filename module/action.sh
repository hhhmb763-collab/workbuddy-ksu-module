#!/system/bin/sh
# KernelSU Action button: start services (idempotent) and print a friendly hint.
MODDIR=${0%/*}
sh "$MODDIR/bin/wbctl" init >/dev/null 2>&1
sh "$MODDIR/bin/wbctl" service start all
PORT=$(sh "$MODDIR/bin/wbctl" status 2>/dev/null | sed -n 's/.*"manager_port":\([0-9][0-9]*\).*/\1/p')
echo "服务已启动。面板地址：http://127.0.0.1:${PORT:-7864}/"
echo "请打开 KernelSU 管理器里的模块 WebUI 查看状态、日志和端口设置。"
