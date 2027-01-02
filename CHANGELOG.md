# 变更记录

## v0.0.15 — 2027-01-02

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.20.0（versionCode 15）。

## v0.0.14 — 2026-12-30

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.19.4（versionCode 14）。

## v0.0.13 — 2026-12-30

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.19.3（versionCode 13）。

## v0.0.12 — 2026-12-29

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.19.2（versionCode 12）。

## v0.0.11 — 2026-12-29

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.19.1（versionCode 11）。

## v0.0.10 — 2026-12-29

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.17.0（versionCode 10）。

## v0.0.9 — 2026-12-28

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.16.1（versionCode 9）。

## v0.0.8 — 未发布

### 修复

- 手机浏览器授权后会下载 `cert.pem` 而不是自动保存给 `cloudflared`（日志停在 `Waiting for login...`）；新增 WebUI「手动导入 cert.pem」：可选择文件或粘贴内容，`wbctl tunnel-cert-import` 校验 `ARGO TUNNEL TOKEN` 标记、Base64 JSON 结构（`zoneID`/`accountID`/`apiToken`）后保存并停止等待中的登录进程。

## v0.0.7 — 2026-12-28

### 新增

- 命名隧道新增 **CLI 授权**（`cloudflared tunnel login`）本地托管隧道流程：生成授权链接、等待浏览器授权并保存 `cert.pem`，再创建/复用隧道、生成本机凭据、写入 ingress 配置并绑定 DNS CNAME。
- 新增 `wbctl tunnel-login`、`tunnel-login-stop`、`tunnel-provision <name> <domain> [force]`；`tunnel-set` 支持第 6 个参数 `TUNNEL_AUTH`（`token|cli`）。
- `wbctl status` 增加 `tunnel_auth`、`tunnel_name`、`tunnel_id`、`tunnel_cert_set`、`tunnel_login_running`、`tunnel_login_url`。
- 隧道登录授权请求经宿主控制代理执行，离开 KernelSU Manager 打开浏览器时授权进程不会被管理器后台回收。
- WebUI 命名隧道支持 **Tunnel Token / CLI 授权** 切换：登录 Cloudflare、复制/在浏览器打开授权链接、取消登录、设置隧道名称与覆盖已有 DNS 选项、创建隧道并绑定域名。
- CLI 授权证书、隧道凭据与配置保存在 `/data/adb/workbuddy/.cloudflared/`（0700/0600），隧道运行日志仍为 `tunnel.log`，授权日志为 `tunnel-login.log`。
- `tunnel-provision` 经宿主控制代理执行并固定把隧道模式保存为 `named`；授权成功后清空含一次性授权链接的 `tunnel-login.log`，并把 `cert.pem` 权限收敛为 0600。
- 版本升至 `v0.0.7`（versionCode 7）。

### 文档

- README 增加 CLI 授权（免 Zero Trust 控制台）使用步骤、配置/数据目录与排障说明；AGENTS 记录新增配置字段与流程。

### 变更

- Release 说明与 `changelog.txt` 改为从 `CHANGELOG.md` 当前版本文段生成，包含该版本更新内容、上游版本、下载与升级说明。
- `scripts/monitor-upstream.sh` 自动升版时同步在 `CHANGELOG.md` 顶部写入当前版本条目，保证自动发布也有更新信息。

## v0.0.6 — 2026-12-27

### 新增

- WebUI 增加固定底栏「首页 / 穿透」。
- 穿透页：开启内网穿透总开关，关闭时停止隧道并隐藏功能卡片；总开关关闭时 `wbctl` 拒绝启动隧道。
- 临时穿透（Cloudflare Quick Tunnel）、命名隧道（Tunnel Token + 绑定域名）、独立自启动开关。
- 隧道状态、公网地址复制/在浏览器打开、穿透日志（Token 脱敏）。
- `wbctl tunnel-set <mode> <enabled> <autostart> <domain> [token|-|CLEAR]`、`tunnel-start`、`tunnel-quick`、`tunnel-stop`、`logs tunnel`。
- 宿主控制代理 `wbhostd.sh` 支持隧道的启动/停止请求（仅白名单命令）。
- 配置 `tunnel.env`（0600）；状态 JSON 增加隧道相关字段，不返回 Token。
- 集成 Cloudflare 官方 arm64 `cloudflared` 2026.12.2：`cloudflared.json` 固定版本/SHA-256，CI/Release 下载校验并缓存；`payload/cloudflared/cloudflared`；Apache-2.0 许可证。
- 发布构建新增 cloudflared 缓存与校验步骤。

### 文档

- README 增加穿透功能、配置语义、安全说明、cloudflared 构建步骤；`docs/TEST_REPORT.md` 记录隧道 CLI 与 WebUI jsdom 测试；新增 `AGENTS.md`、`CHANGELOG.md`。

### 加固

- CI/Release 中 cloudflared 无论缓存是否命中都会重新执行 SHA-256 校验与 chmod。
- 穿透日志脱敏改为按 Token 字面匹配（转义 Token 中的 `.`），避免把 `.` 当通配符过度替换。
- 文档明确：Token 不会进入 `cloudflared` 命令行，但 WebUI 保存时仍会短暂作为 `wbctl` 的 shell 参数出现在 `ksu.exec` 命令中。

### 测试

- 本地 `sh -n` / `node --check` / JSON / YAML 静态检查通过。
- `WB_RUNNER=chroot` + 假 cloudflared 的 CLI 与 WebUI jsdom 测试通过（真实 Cloudflare 网络与真机未验证）。

## v0.0.5 — 2026-12-27

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.13.2（versionCode 5）。

## v0.0.4 — 2026-12-26

### 变更

- 自动监控发布：适配上游 workbuddy-manager v2.13.1（versionCode 4）。

## v0.0.3 — 2026-12-26

### 修复

- WebUI 的服务启停、端口修改、监听检查委托给宿主控制代理，避免随管理器后台进程退出而被一起杀掉（Issue #6）。
- 端口修改失败回滚、并发/锁等待、控制代理日志等细节完善。

## v0.0.2 — 2026-12-25

### 修复

- 改为 `scripts/pack-module.py` 打包：`module.prop` 放首位、`rootfs.tar.gz` stored、无 data descriptor，解决 KernelSU 安装解压报 `specified file not found in archive` / `corrupt deflate stream`（Issue #3）。
- `scripts/verify-zip.py` 增加全量 CRC/deflate、module.prop 首位、rootfs stored 检查；CI/Release 增加 Rust `zip` crate 解压校验。

### 新增

- CI/Release 构建缓存：上游 tarball、arm64 rootfs、Docker buildx 层、Go 模块/build、Rust 工具链/cargo/target。

## v0.0.1 — 初始版本

- KernelSU 模块：workbuddy-manager 面板 + workbuddy2api 网关 + arm64 Ubuntu Python rootfs。
- `wbctl`：自启动、端口、启停、状态、日志、管理员信息。
- WebUI 控制台：运行状态、服务开关、端口设置、管理员账号显示/隐藏、日志、版本检查。
- 热安装 `hotinstall`、停用/启用热重启监听 `wbwatch`、宿主控制代理 `wbhostd`。
- 云端构建与发布、上游自动监控工作流。
