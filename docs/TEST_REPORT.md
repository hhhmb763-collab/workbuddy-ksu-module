# 本地验证记录

验证环境：Linux aarch64（proot 内的 Ubuntu 24.04，root）。由于真实 KernelSU 需要 arm64 真机，本记录用真实 Ubuntu arm64 rootfs + 真实 Python/Go 进程验证控制逻辑，用 jsdom 注入 mock `ksu.exec` 验证 WebUI。

## 1. 脚本与构建

| 检查 | 结果 |
|---|---|
| `sh -n module/bin/wbctl` 与各 `.sh` | 通过 |
| `bash -n scripts/build-module.sh` / `monitor-upstream.sh` | 通过 |
| `node --check module/webroot/app.js` | 通过 |
| Go 1.22.5 交叉编译（arm64）6 个二进制 | 通过，`wb2api` 为 ARM aarch64 静态 ELF |
| 本地组装模块 zip（早期 v2.12.x 测试版本；当前版本方案为 v0.0.1） | 通过，约 85 MB |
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

把 `module/webroot/index.html` + `app.js` 加载进 jsdom，用 mock 的 `ksu.exec` 将页面发出的 `sh .../wbctl <args>` 命令转给上面的真实 wbctl：

| 操作 | 结果 |
|---|---|
| 初始状态渲染 | 网关/面板「端口 + PID」、绿灯、版本 v0.0.1（测试用 module.prop） |
| 自启动开关 | 关闭→`settings.env AUTOSTART=0`；开启→`AUTOSTART=1` |
| 管理员账号 | 点击「显示」→用户名 admin、密码 32 位；点击「隐藏」→回到圆点、DOM 中清除文本 |
| 保存端口 | 输入 19863/19864 → 设置保存、`config.json listen` 更新、新端口 manager HTTP 200 |
| 日志标签 | 切换到面板日志能看到 `Uvicorn running` / `Started server process` |
| 服务操作 | 在 UI 点「停止」→面板未监听；点「启动」→重新监听且 HTTP 200 |

> jsdom 只模拟 DOM 与 WebView 桥，不模拟真实 WebView 的视觉与 `ksu.exec` 原生实现；真实设备上请在 KernelSU Manager 打开 WebUI 复核外观。

## 3.1 评审问题修复后复测

针对 PR #1 审查报告（B1-B6、M1-M3、M5-M7、M9 等）做的修复已在本地静态/冒烟范围复测：

- `build-module.sh` 使用相对 `WORK_DIR=../tmp/...`、`OUT_DIR=../tmp/...` 重新组装成功（B1）；
- zip 中确认存在 `libexec/proot/loader`、`licenses/`、`THIRD_PARTY.md`，且不含 `payload/manager/server/deploy/update.py` 与上游开发脚本（B2/B5）；
- `customize.sh` 对 payload 二进制、`*.sh`、`*.py`、loader 设置 0755 并 `set_perm`（B2/B3）；
- 真实 chroot 回归：新 PID 身份校验能拒绝无关 PID 并清理残留 pidfile；面板脚本与宿主 `wbctl` 共用 `/data/run/wb2api.pid`（B4/M1）；服务启停、端口设置、管理员密码显示数据源仍正常；
- `monitor-upstream.sh --dry-run` 验证「无 release 时重试发布」与「强制 patch+1」两条路径；版本号方案改为 `v0.0.1` 起、`versionCode` 从 1 开始（B6/M5）；
- 日志轮转、端口前导零拒绝、WebUI 去掉测试后门、命令超时 300s、软重启快速停止、`service.sh` 等待 `sys.boot_completed` 等已合入；
- 新增热安装 `hotinstall.sh`（KernelSU `MODULE_HOT_INSTALL_REQUEST` / `MODULE_HOT_RUN_SCRIPT`）与模块停用/启用热重启监听 `wbwatch.sh`（`disable` 标记出现→停服务，删除→重新启动），WebUI 状态显示监听状态；
- 本地模拟热重启实测：启动 watcher（用 `WB_MODULES_ROOT` 指向测试模块目录）→ 写入 `disable` 后 4 秒内网关/面板均停止 → 删除 `disable` 后自动重新启动两个服务并监听成功；服务原本已手动停止时，停用/启用不会把它启动；watcher/agent 加了单实例锁。
- 宿主控制代理实测（chroot）：面板 rootfs 内 `start-wb2api.sh` 通过 `/data/run/agent` 请求宿主 `wbctl` 启动网关 → 只停止面板后网关 PID 不变、仍监听 → 重新启动面板后网关仍在 → 面板内 `stop-wb2api.sh` 能停止网关；仅修改面板端口时网关 PID 不变、新面板端口 HTTP 200。
- `action.sh` 从 JSON 状态解析 `manager_port`，改端口后输出正确地址。
- 热安装 worker 修复了关闭 fd 10 导致 dash/BusyBox ash 终止执行的问题（只关闭 3–9、11–15）；停用状态下热安装只停不启，启用状态下会恢复服务。
- Release 工作流：同版本已有 zip 时跳过重建、下载既有资产并只补缺失资产；`monitor-upstream.sh` 判定「已发布」会检查非 draft 且 zip/update.json/changelog.txt/module-meta.json/SHA256SUMS 齐全，缺失则自动重试。
- WebUI 新增「启动热停用监听」「启动控制代理」按钮，并在状态里显示 watcher/agent 是否运行；jsdom 模拟 `ksu.exec` 测试通过。
- 复审次要项：watcher/agent 锁 owner 未写入时的等待窗口、`start_manager` 记录代理启动失败、软重启 `WB_STOP_WAIT=1`、monitor 本地脏工作区拒绝运行；Release 工作流在已有 zip 时仍刷新 update.json/changelog/module-meta 元数据资产，module-meta 增加 `upstream_sha256`。
- 构建缓存：CI/Release 增加上游 tarball、arm64 rootfs、Docker buildx GHA 层、Go 模块/build、Rust 工具链/cargo/target 缓存；rootfs 与上游缓存命中时跳过下载/构建。
- Issue #3（真机刷入 `specified file not found in archive` / `corrupt deflate stream`）：打包改为 `scripts/pack-module.py`（Python zipfile，无额外字段，`module.prop` 首位，`rootfs.tar.gz` stored）；`verify-zip.py` 增加全量 CRC/deflate 读取、module.prop 首位、rootfs stored、无 data descriptor 检查；CI/Release 增加 Rust `zip` crate 解压校验（与 ksud 同族实现）。版本升至 v0.0.2。

本次未触发云端构建（按要求只提交 PR）；CI 的 zip 清单/权限校验步骤已补充，最终应在合并前跑一次完整 CI。

## 3.2 内网穿透（v0.0.6）

测试环境仍是 `WB_RUNNER=chroot` 的 arm64 rootfs；`/app/cloudflared/cloudflared` 用测试用的假脚本代替真实二进制（按参数输出 Quick Tunnel URL / `Registered tunnel connection`，并故意输出一行 Token 用于验证脱敏），因此**真实 Cloudflare 网络与真实 `cloudflared` 进程未在本机验证**：真实设备需确认 `cloudflared` 能访问 Cloudflare、隧道能建立并访问到面板。

已通过的 CLI 测试：

- `wbctl tunnel-set quick 1 0 "" CLEAR`：写入 `tunnel.env`（`TUNNEL_ENABLED` / `TUNNEL_AUTOSTART` / `TUNNEL_MODE` / `TUNNEL_DOMAIN` / `TUNNEL_TOKEN`），文件权限 0600；
- 总开关关闭时 `wbctl tunnel-quick` / `tunnel-start` 被拒绝（提示先开启内网穿透）；`tunnel-set ... 0 1 ...` 会同时把自启动清 0 并停止已经运行的隧道；
- 临时隧道：`wbctl tunnel-quick` 启动假 cloudflared，等待新日志里的 URL（只匹配本次启动后追加的日志，避免误用历史 `trycloudflare.com`），`wbctl status` 返回 `tunnel_running=true`、`tunnel_running_mode=quick`、`tunnel_url`；
- 命名隧道：`wbctl tunnel-set named 1 0 work.example.com <token>` + `wbctl tunnel-start named`，状态返回 `tunnel_running_mode=named`；Token 经 `/data/run/tunnel.token` 临时文件读取后删除，不出现在 `cloudflared` 命令行参数中（保存时经 `wbctl` 参数传递）；
- 停止与日志：`wbctl tunnel-stop` 后状态回到未运行；`wbctl logs tunnel` 中的 Token 被替换为 `<redacted>`；`wbctl status` 只返回 `tunnel_token_set` / `tunnel_autostart` / `tunnel_enabled`，不包含 Token 明文；
- 启动竞态修复：PID 文件晚于日志写入时不再提前判定失败（等待循环会先检查 PID 是否已存在）；只检查本次启动后追加的日志，旧日志里的 `Registered tunnel connection` 不会造成假成功。

WebUI 在 jsdom 中通过 mock `ksu.exec`（把命令交给真实 `wbctl`、用 shell 正确解析单引号）验证：

- 底栏「首页 / 穿透」切换：首页隐藏、穿透页显示，导航按钮 `active`/`aria-current` 正确；
- 总开关关闭时 `#tunnel-body` 隐藏；打开后显示状态、临时穿透、命名隧道、自启动、日志卡片，并写入 `TUNNEL_ENABLED=1`；
- 保存 Token + 域名、打开自启动 → `tunnel.env` 对应字段变化；
- 点击「申请临时穿透」→ 状态显示运行并解析出 `https://fake-quick-ui.trycloudflare.com`；点击停止 → 状态回到未运行；
- 命名隧道启动 → 状态显示「运行中 · 命名隧道」与绑定域名，Token 输入框在保存后被清空；
- 穿透日志显示在 `<pre id="tunnel-log">`；
- 关闭总开关 → 功能区隐藏、`TUNNEL_AUTOSTART=0`、`tunnel_running=false`。

## 3.3 命名隧道 CLI 授权（本地托管隧道）

仍使用 `WB_RUNNER=chroot` 的 arm64 rootfs，并把假 `cloudflared` 扩展为模拟 `tunnel login`（输出授权链接、延迟写入 `cert.pem`）、`tunnel list/create/route dns`、`tunnel --config ... run`。**真实 Cloudflare 账号的 CLI 登录授权、创建隧道、DNS 路由和连接未在本机验证**，需要真机测试确认。

已通过的 CLI 测试：

- `wbctl tunnel-login`：输出 `https://dash.cloudflare.com/argotunnel?...` 授权链接并保持登录进程；`wbctl status` 同时返回 `tunnel_login_running=true`、`tunnel_login_url`；假 cloudflared 写入 `/data/.cloudflared/cert.pem` 后状态变为 `tunnel_cert_set=true`、登录进程退出。
- `wbctl tunnel-login-stop`：取消正在等待的登录进程，状态回到 `tunnel_login_running=false`。
- `wbctl tunnel-provision workbuddy work.example.com 0`：先 `tunnel list --name` 查询，未找到则 `tunnel create`，保存 `TUNNEL_AUTH=cli`、`TUNNEL_NAME=workbuddy`、`TUNNEL_ID=<uuid>`、`TUNNEL_DOMAIN=work.example.com`，生成 `/data/.cloudflared/<id>.json` 与 `config.yml`（ingress 指向当前面板端口）；同时验证了非法隧道名称/域名被拒绝、未登录时被拒绝。
- `wbctl tunnel-start named`（`TUNNEL_AUTH=cli`）：按 `config.yml` 启动，等待本次启动日志中的 `Registered tunnel connection`；`wbctl tunnel-stop` 正常停止。Token 模式与 Quick Tunnel 回归仍通过。
- `tunnel-login` / `tunnel-login-stop` 经 `wbhostd.sh` 宿主控制代理执行：测试里启动代理后请求被代理处理，返回授权链接/停止结果，确认授权进程不会绑定管理器 cgroup。
- 复核项：登录成功后 `tunnel-login.log` 被清空、`cert.pem` 为 0600；`tunnel-provision` 也经宿主代理执行成功，并把 `TUNNEL_MODE` 固定保存为 `named`（即使原配置为 quick）。
- 手动证书导入：WebUI 粘贴 `BEGIN/END ARGO TUNNEL TOKEN` 内容并点击「导入证书」后，`cert.pem` 写入成功并停止等待中的登录进程；`tunnel-cert-import` 对缺少标记、Base64 无效、JSON 缺少 `zoneID`/`accountID`/`apiToken` 的内容均会拒绝。真机实测：手机浏览器授权后下载了 `cert.pem`（282 字节，`ARGO TUNNEL TOKEN`），`cloudflared` 停在 `Waiting for login...`；通过导入证书后 `cloudflared tunnel list` 可以正常列出该账号的隧道，确认证书可用。

WebUI（jsdom + mock `ksu.exec` + 真实 wbctl）新增验证：

- 切换到「CLI 授权」：Token 功能区隐藏、CLI 功能区显示，`tunnel.env` 写入 `TUNNEL_AUTH=cli`；
- 点击「登录 Cloudflare」→ 授权链接显示并提供复制/在浏览器打开按钮；假 cloudflared 写证书后状态显示「已登录 Cloudflare」；
- 设置隧道名称/域名 → 点击「创建隧道并绑定域名」→ `TUNNEL_ID`、`config.yml` 生成；
- 点击「启动命名隧道」→ 状态显示「运行中 · 命名隧道」且公网地址为绑定域名；CLI 运行日志可见；关闭总开关停止隧道。

## 4. 云端与上游监控

- `ci.yml` 在 PR 上执行静态检查 + arm64 rootfs 构建 + 模块 zip 组装并上传 artifact。
- `release.yml` 在合并后通过 `workflow_dispatch` 执行同一构建并创建/更新 Release、`update.json`，再把 `update.json` 同步回 `main`。
- `monitor-upstream.yml` cron `23 */6 * * *` + 手动 `workflow_dispatch`，脚本检测上游最新 Release、校验 sha256、适配 `upstream.json`/`version.json`、提交 main、触发 release 工作流并等待其成功。
- 由于本次交付遵循「只提交 PR、不直接写 main」的约束，Release 与监控工作流的端到端运行需在 PR 合并后进行；监控脚本的检测/校验可通过 `scripts/monitor-upstream.sh --dry-run` 预演。

## 5. 已知限制

- 需要 arm64 设备；未在 x86_64 或 arm 32 位设备上测试。
- 真实 KernelSU 设备的刷入、热重启与 WebView 视觉未在开发环境内实测。
- 真实 Cloudflare CLI 授权（`cloudflared tunnel login` 浏览器授权、本地托管隧道创建/DNS 路由/连接）未在本机验证，本地使用假 cloudflared 测试控制逻辑。
- Android 的 DNS 提取依赖 `getprop`/`dumpsys connectivity`，若被系统限制则回退到 `223.5.5.5 / 119.29.29.29 / 8.8.8.8`。
- 面板自身的「一键更新 / 系统更新」在构建时排除了 `server/deploy/update.py`，入口会提示不可用；请通过 KernelSU Manager 更新模块。
