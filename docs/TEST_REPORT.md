# 本地验证记录

验证环境：Linux aarch64（proot 内的 Ubuntu 24.04，root）。由于真实 KernelSU 需要 arm64 真机，本记录用真实 Ubuntu arm64 rootfs + 真实 Python/Go 进程验证控制逻辑，用 jsdom 模拟 KernelSU WebView 的 `ksu.exec` 验证 WebUI。

## 1. 脚本与构建

| 检查 | 结果 |
|---|---|
| `sh -n module/bin/wbctl` 与各 `.sh` | 通过 |
| `bash -n scripts/build-module.sh` / `monitor-upstream.sh` | 通过 |
| `node --check module/webroot/app.js` | 通过 |
| Go 1.22.5 交叉编译（arm64）6 个二进制 | 通过，`wb2api` 为 ARM aarch64 静态 ELF |
| 本地组装模块 zip（v2.12.11-r1） | 通过，约 85 MB |
| zip 结构（module.prop、rootfs.tar.gz、webroot、payload、proot） | 通过 |
| `defaults/upstream-config.json` 路径与占位符 | 通过 |
| 上游包 sha256 校验 | 通过（与 Release 正文一致） |

## 2. wbctl（真实进程）

以 `WB_RUNNER=chroot` 在真实 arm64 rootfs 中启动真实 `wbapi` 与 `uvicorn server.main:app`（初始端口 7863/7864 被本机生产实例占用，因此首轮用 18863/18864 测试）：

- `wbctl init` 生成 `settings.env`、带随机 32 位 hex `api_key` 的 `upstream/config.json`、目录与权限；
- `wbctl service start all`：网关与面板 PID 写入、端口连接检查成功；
- 面板 `GET /` 返回 200；网关 `GET /v1/models`（带 key）返回 200；
- 面板首次启动生成管理员密码；`wbctl admin-info` 显示 `username=admin`、`source=initial`、密码长度 32；
- 初始密码未出现在 `manager.log` 或 `module.log`（`grep -c` 为 0）；
- `set-autostart off/on` 写入 `settings.env` 且 `status` 立即反映（修复了 shell 变量串扰）；
- `set-ports 18863 18864` → `set-ports 19863 19864`：写入 settings、更新 `upstream/config.json` 的 `listen`，重启后新端口真实监听（面板 HTTP 200），旧端口关闭；
- `service restart all` 后端口仍为 19863/19864（持久化生效）；
- 失败回滚路径：保存端口时预检占用并回滚设置/配置的代码已实现（见 `cmd_set_ports`、`rollback_ports`）。

## 3. WebUI（jsdom + 真实 wbctl）

把 `module/webroot/index.html` + `app.js` 加载进 jsdom，`window.__WB_TEST_EXEC` 将页面发出的 `sh .../wbctl <args>` 命令转给上面的真实 wbctl：

| 操作 | 结果 |
|---|---|
| 初始状态渲染 | 网关/面板「端口 + PID」、绿灯、版本 v2.12.12-r1（测试用 module.prop） |
| 自启动开关 | 关闭→`settings.env AUTOSTART=0`；开启→`AUTOSTART=1` |
| 管理员账号 | 点击「显示」→用户名 admin、密码 32 位；点击「隐藏」→回到圆点、DOM 中清除文本 |
| 保存端口 | 输入 19863/19864 → 设置保存、`config.json listen` 更新、新端口 manager HTTP 200 |
| 日志标签 | 切换到面板日志能看到 `Uvicorn running` / `Started server process` |
| 服务操作 | 在 UI 点「停止」→面板未监听；点「启动」→重新监听且 HTTP 200 |

> jsdom 只模拟 DOM 与 WebView 桥，不模拟真实 WebView 的视觉与 `ksu.exec` 原生实现；真实设备上请在 KernelSU Manager 打开 WebUI 复核外观。

## 4. 云端与上游监控

- `ci.yml` 在 PR 上执行静态检查 + arm64 rootfs 构建 + 模块 zip 组装并上传 artifact。
- `release.yml` 在合并后通过 `workflow_dispatch` 执行同一构建并创建/更新 Release、`update.json`，再把 `update.json` 同步回 `main`。
- `monitor-upstream.yml` cron `23 */6 * * *` + 手动 `workflow_dispatch`，脚本检测上游最新 Release、校验 sha256、适配 `upstream.json`/`version.json`、提交 main、触发 release 工作流并等待其成功。
- 由于本次交付遵循「只提交 PR、不直接写 main」的约束，Release 与监控工作流的端到端运行需在 PR 合并后进行；监控脚本的检测/校验可通过 `scripts/monitor-upstream.sh --dry-run` 预演。

## 5. 已知限制

- 需要 arm64 设备；未在 x86_64 或 arm 32 位设备上测试。
- 真实 KernelSU 设备的刷入、热重启与 WebView 视觉未在开发环境内实测。
- Android 的 DNS 提取依赖 `getprop`/`dumpsys connectivity`，若被系统限制则回退到 `223.5.5.5 / 119.29.29.29 / 8.8.8.8`。
- 面板自身的「一键更新」在模块形态下不可用（无 systemd / 不操作 docker）；请通过 KernelSU Manager 更新模块。
