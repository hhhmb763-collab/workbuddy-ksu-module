#!/system/bin/sh
# KernelSU module installer. Data under /data/adb/workbuddy survives upgrades.
ui_print "========================================"
ui_print " WorkBuddy 面板与网关"
ui_print "========================================"

if [ "$ARCH" != "arm64" ]; then
  abort "仅支持 arm64 设备（当前: $ARCH）"
fi

ui_print "- 解压 Python 运行环境（首次安装约需几十秒）…"
TAR=tar
if ! command -v tar >/dev/null 2>&1; then
  if [ -x /data/adb/ksu/bin/busybox ]; then
    TAR="/data/adb/ksu/bin/busybox tar"
  else
    abort "找不到 tar，无法解压 rootfs"
  fi
fi
mkdir -p "$MODPATH/rootfs"
if ! $TAR -xzf "$MODPATH/rootfs.tar.gz" -C "$MODPATH/rootfs"; then
  abort "解压 rootfs 失败，请确认模块 zip 完整"
fi
rm -f "$MODPATH/rootfs.tar.gz"
rm -rf "$MODPATH/rootfs/app"

ui_print "- 设置脚本权限…"
chmod 755 "$MODPATH/bin/proot" "$MODPATH/bin/wbctl" \
  "$MODPATH/service.sh" "$MODPATH/action.sh" "$MODPATH/uninstall.sh" \
  "$MODPATH/emulated-soft-reboot.sh" 2>/dev/null
chmod 755 "$MODPATH"/payload/run/*.sh 2>/dev/null

if [ -x "$MODPATH/bin/proot" ]; then
  set_perm "$MODPATH/bin/proot" 0 0 0755
fi
set_perm "$MODPATH/bin/wbctl" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/emulated-soft-reboot.sh" 0 0 0755

if [ -d "$MODPATH/rootfs/etc" ]; then
  [ -f "$MODPATH/rootfs/etc/resolv.conf" ] || : > "$MODPATH/rootfs/etc/resolv.conf"
  [ -f "$MODPATH/rootfs/etc/hosts" ] || : > "$MODPATH/rootfs/etc/hosts"
fi

ui_print "- 初始化数据目录（保留已有配置与账号）…"
if ! WB_MODDIR="$MODPATH" sh "$MODPATH/bin/wbctl" init; then
  abort "数据目录初始化失败"
fi

ui_print "- 安装完成"
ui_print "  数据目录：/data/adb/workbuddy"
ui_print "  网页控制台：打开 KernelSU 管理器的模块 WebUI"
ui_print "  认证信息仅保存在本机数据目录，不写入模块日志"
