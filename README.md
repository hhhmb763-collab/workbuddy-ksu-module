# WorkBuddy 面板与网关 — KernelSU 模块

把现有 **workbuddy-manager（面板，默认 7864）** 与 **workbuddy2api（主程序，默认 7863）** 打包成一个可直接刷入的 KernelSU 模块，并内置移动端 WebUI 控制台。

- 仓库：<https://github.com/hhhmb763-collab/workbuddy-ksu-module>
- 模块 id：`workbuddy_ksu`
- 显示名称：`WorkBuddy 面板与网关`
- 模块版本：`v<主>.<次>.<修订>`，从 `v0.0.1` 开始；每次上游更新自动将最后一位 +1（例如 `v0.0.1` → `v0.0.2`），上游版本单独记录在 `upstream.json`
- 仅支持 **arm64** 设备（KernelSU 官方 Manager 中安装，不通过 Recovery）
- 数据目录：`/data/adb/workbuddy`（升级/重装模块不会覆盖）
- 更新清单：`update.json`（同时作为每个 Release 的资产发布；`module.prop` 的 `updateJson` 指向 `releases/latest/download/update.json`）

## 一、它做什么

模块内包含：

| 部分 | 位置 | 说明 |
|---|---|---|
| 主程序 | `payload/upstream/wb2api` 等 | workbuddy2api 及其签到/登录等辅助二进制（构建时由 arm64 交叉编译） |
| 面板 | `payload/manager/` | workbuddy-manager 的 `server/` 与构建好的 `web/out/` |
| Python 运行环境 | `rootfs/` | Ubuntu 24.04 arm64 最小 rootfs + Python 3.12 + requirements.txt |
| 启动器 | `bin/proot` + `lib/` + `libexec/proot/loader` | Termux proot、loader 与依赖库，负责在没有 systemd 的 Android 上运行 rootfs（`wbctl` 导出 `PROOT_LOADER`） |
| 内网穿透 | `payload/cloudflared/cloudflared` | Cloudflare 官方 arm64 `cloudflared`（版本与 SHA-256 固定于 `cloudflared.json`，构建时下载校验；仅暴露面板端口） |
| 热安装 | `hotinstall.sh` + `customize.sh` | 通过 KernelSU Hot Install 请求，安装/更新后后台热重启服务 |
| 控制脚本 | `bin/wbctl` | 自启动、端口、启停、状态、日志、管理员信息、隧道设置与启停 |
| WebUI | `webroot/` | KernelSU Manager 打开的移动端控制台（底栏：首页 / 穿透） |

服务通过 proot 运行；监听 `127.0.0.1:<端口>`，不对外网卡暴露。面板和网关共享 `/data/adb/workbuddy` 下的持久数据。

## 二、安装

1. 从 [Releases](https://github.com/hhhmb763-collab/workbuddy-ksu-module/releases/latest) 下载 `workbuddy_ksu-*.zip`。
2. 打开 KernelSU Manager → 模块 → 从本地安装，选择该 zip 文件。
3. 按提示重启手机。
4. 在 KernelSU Manager 的模块页面点击 **WebUI**（模块名：WorkBuddy 面板与网关）。

首次启动且「开机自动启动」开启时，模块脚本会自动拉起网关与面板。首次打开 WebUI 如果显示未运行，点击「全部启动」即可。

### 热安装与热重启

- **热安装**：模块在 `customize.sh` 中声明 `MODULE_HOT_INSTALL_REQUEST=true` 与 `MODULE_HOT_RUN_SCRIPT=hotinstall.sh`。KernelSU 安装/更新模块并替换模块目录后，会在后台运行 `hotinstall.sh`，停止旧服务并用新文件启动新服务——**不需要重启手机**（本模块不修改 system 分区，热安装可以覆盖全部改动）。`hotinstall.sh` 立即返回并把停止/启动放到后台，日志写入 `/data/adb/workbuddy/logs/hotinstall.log`，不会卡住安装器的 30 秒上限。
- **热重启（停用模块再启用模块）**：模块会常驻一个热停用监听进程 `bin/wbwatch.sh`（启动时复制到 `/data/adb/workbuddy/bin/`，不随模块目录替换而消失）。在 KernelSU Manager 中**停用模块**会写入 `disable` 标记，`wbwatch.sh` 检测到后自动停止网关和面板；**重新启用模块**会删除该标记，`wbwatch.sh` 在停用前服务正在运行（或开机自启开启）时自动重新启动两个服务，否则保持停止——全程无需重启手机。请在停用后等待几秒让服务停完，再启用模块。`remove` 标记会停止服务并退出监听。
- WebUI 状态里显示「热停用监听」与「控制代理」状态，并提供「启动热停用监听」「启动控制代理」按钮；WebUI 的「重启服务」按钮只等同于 `wbctl service restart all`（不涉及模块停用/启用），也可以使用模块动作按钮（`action.sh`）。
- 热安装/热重启只替换模块目录或重启服务；`/data/adb/workbuddy` 下的配置、账号、密钥保持不变。
- 热安装需要 KernelSU 安装器支持 `KSU_HAS_HOT_INSTALL`；旧版本 KernelSU 会自动退回“重启后生效”，安装界面会提示。最低建议 KernelSU Manager/ksud 版本以实际安装器是否提供 `KSU_HAS_HOT_INSTALL=true` 为准（旧版不会破坏安装，只是需要重启）。
- 面板通过宿主控制代理 `wbhostd.sh` 启停网关，因此单独重启面板/只改面板端口不会杀掉网关；代理状态可在 WebUI 查看并手动启动。
- KernelSU Manager 在模块更新后可能仍显示重启提示或需要刷新页面才出现新的 WebUI 入口，这是管理器界面行为；服务本身已按热安装/热重启流程重启。

### 依赖

- arm64 Android 设备，已安装 KernelSU（Manager 版本建议与模块同步使用的 v3.x）
- 不需要预装 Python、Node、proot 或 Termux；这些都在模块内
- 需要网络访问（面板/网关访问上游、检查更新）

## 三、WebUI 功能

WebUI 使用固定底栏在「首页」与「穿透」之间切换：首页管理模块本身的服务与设置，穿透页管理 Cloudflare Tunnel。

### 1. 自启动开关

「启动设置」里的开关控制模块加载时是否自动启动网关与面板。状态保存在 `/data/adb/workbuddy/settings.env` 的 `AUTOSTART=0/1`，重启和模块更新后保持。

### 2. 修改端口

「端口设置」中可以分别修改：

- 网关端口（写回 `/data/adb/workbuddy/upstream/config.json` 的 `listen`）
- 面板端口（作为面板启动参数，并写入 `WB_MANAGER_PORT`）

点击「保存并应用」后：

1. 先检查目标端口是否被其他进程监听；
2. 写入设置文件；
3. 重启对应的服务（改了网关端口时同时重启面板，因为面板要改用新的 `WB2API_BASE`）；
4. 等待新端口真正进入 LISTEN 状态；
5. 如果启动失败，自动回滚到旧端口并重启旧服务，并提示失败原因。
6. 设置会保存在 `settings.env`，下次启动继续生效。

### 3. 查看管理员账号（显示 / 隐藏）

「管理员账号」默认打码显示；点击「显示」时通过 root shell 读取本机数据目录：

- 用户名：解析 `/data/adb/workbuddy/manager/users.json`
- 初始密码：`/data/adb/workbuddy/manager/initial-admin-password.txt`（0600）

首次启动面板时，模块会先生成随机管理员密码并写入该文件，再把 `WB_ADMIN_PASSWORD` 交给面板首次启动使用，这样面板自己的日志里也不会出现明文初始密码。若已经在面板里改过密码，初始文件会被面板删除，WebUI 显示「已在面板中修改（无法读取明文）」。

再次点击「隐藏」会立即清掉 DOM 中的密码文本并从页面内存中移除。

### 4. 内网穿透（穿透页）

穿透页顶部的「开启内网穿透」总开关决定下方功能是否可用：

- 关闭时立即停止正在运行的 `cloudflared`，并隐藏状态、临时穿透、命名隧道、自启动与日志卡片；
- 关闭时同时清除自启动标记，重新打开后不会自动启动隧道，需要手动选择临时穿透或命名隧道；
- 配置（模式、域名、Token、授权方式、CLI 隧道名称/ID）仍保存在本机；Token 不会被读回，只能覆盖或清除。

开启后可使用两种模式：

| 模式 | 说明 |
|---|---|
| 临时穿透（Quick Tunnel） | 点击「申请临时穿透」直接向 Cloudflare 申请随机 `https://*.trycloudflare.com` 地址，无需账号或域名，每次重启地址都会变化；适合临时远程访问。 |
| 命名隧道（Named Tunnel） | 支持 Tunnel Token 与 CLI 授权两种授权方式，见下文。 |

命名隧道的授权方式：

- **Tunnel Token**：在 Cloudflare Zero Trust → Networks → Tunnels 创建隧道，Public Hostname 指向 `http://127.0.0.1:<面板端口>`，把 Tunnel Token 粘贴到设置中并填写绑定域名，再点「保存设置」/「启动命名隧道」。如果 Zero Trust 控制台要求绑定付款方式，可改用下面的 CLI 授权。
- **CLI 授权（本地托管隧道）**：走 `cloudflared tunnel login` 的域名授权流程，不在 Zero Trust 控制台创建隧道。需要域名已托管在 Cloudflare 账户下。点击「登录 Cloudflare」后生成授权链接，可在手机或其他设备浏览器打开；`cloudflared` 保持运行并自动保存本机证书。授权完成后填写隧道名称和绑定域名，点击「创建隧道并绑定域名」会创建（或复用同名）隧道、生成本机凭据、写入 ingress 配置并创建 DNS CNAME；随后点「启动命名隧道」。可勾选「覆盖已有 DNS 记录」处理域名已有 A/AAAA/CNAME 的情况。

  部分浏览器（尤其手机浏览器）在授权后会把证书下载为 `cert.pem`，而 `cloudflared` 进程会一直显示 `Waiting for login...` 不会自动保存。此时在 CLI 授权区展开「手动导入 cert.pem」，选择浏览器下载的文件，或打开该文件复制内容粘贴到文本框后点击「导入证书」。导入后会停止等待中的登录进程并清空授权日志。

命令行等价操作：`wbctl tunnel-set <quick|named> <0|1> <0|1> <domain> [token|-|CLEAR] [token|cli]`、`wbctl tunnel-start [quick|named]`、`wbctl tunnel-quick`、`wbctl tunnel-stop`、`wbctl tunnel-login`、`wbctl tunnel-login-stop`、`wbctl tunnel-cert-import <cert.pem 内容>`、`wbctl tunnel-provision <name> <domain> [0|1]`、`wbctl logs tunnel [行数]`、`wbctl logs tunnel-login [行数]`。

其它行为：

- **状态**：每 15 秒刷新，显示 `cloudflared` 是否运行、运行模式，公网地址支持一键复制并在浏览器打开；
- **自启动**：独立的开关，和总开关同时开启时，模块服务启动/重启或手机重启后会按所选模式自动拉起隧道（命名隧道需要已保存 Token，或已完成 CLI 授权并创建隧道）；
- **日志**：显示 `/data/adb/workbuddy/logs/tunnel.log` 最近 200 行，日志中的 Token 会被替换为 `<redacted>`，支持手动刷新；
- **安全**：穿透只转发面板 `http://127.0.0.1:<面板端口>`，网关端口不会暴露；命名隧道的 Token 通过 0600 的临时文件传给进程后立即删除，不写入 `cloudflared` 命令行、日志与状态 JSON；CLI 授权的 `cert.pem`（`ARGO TUNNEL TOKEN`，内含域名级凭据）、隧道凭据 `<tunnel-id>.json` 与 `config.yml` 保存在 `/data/adb/workbuddy/.cloudflared/`（目录 0700，文件 0600），随数据目录保留；配置文件 `/data/adb/workbuddy/tunnel.env` 权限为 0600；WebUI 保存 Token 或手动导入证书时，内容会作为 `wbctl` 的 shell 参数短暂出现在 `ksu.exec` 执行的命令中（Android 默认 `hidepid` 下其他应用不可见）；授权链接包含一次性的登录状态参数，不要转发给不可信的人；
- **停用**：点击「停止」或关闭总开关都会结束对应进程；`wbctl service stop all` / `restart all` 也会同时停止隧道（`restart all` 在总开关与自启动都开启时重新拉起）。

### 5. 其它功能

- **运行状态**：每 15 秒刷新，显示网关/面板的 PID、端口、是否在监听。状态来自 `wbctl status`。
- **启动 / 停止 / 重启**：每个服务单独操作，也可「全部启动/全部停止」。
- **打开面板**：用 Android `am start` 在系统浏览器打开 `http://127.0.0.1:<面板端口>/`；页面同时显示可复制的地址。
- **日志**：「网关」显示 `wb2api.log`（stderr），「面板」显示 `manager.log`，展示最近 150 行，支持刷新与仅清空显示。
- **版本与更新**：显示当前模块版本，点击「检查更新」请求 GitHub API 获取最新 Release 并比较 `versionCode`，给出提示和 Release 链接。实际安装更新在 KernelSU Manager 中进行。
- **管理员账号**支持显示/隐藏，不写入任何日志。

## 四、数据、安全与升级

### 数据目录

```
/data/adb/workbuddy/
├── settings.env                 # AUTOSTART / UPSTREAM_PORT / MANAGER_PORT（0600）
├── tunnel.env                   # TUNNEL_ENABLED / TUNNEL_AUTOSTART / TUNNEL_MODE / TUNNEL_DOMAIN / TUNNEL_TOKEN / TUNNEL_AUTH / TUNNEL_NAME / TUNNEL_ID（0600）
├── .cloudflared/                # CLI 授权：cert.pem、<tunnel-id>.json、config.yml（目录 0700，文件 0600）
├── runtime.env                  # 启动时生成的 WB_* 环境（0600）
├── resolv.conf / hosts          # 从 Android 网络生成，bind 进 rootfs
├── upstream/config.json         # 上游配置，api_key 首次随机生成（0600）
├── auths/                       # 账号凭证（0600，目录 0700）
├── state/state.json             # 上游冷却/禁用状态
├── manager/
│   ├── manager.db               # 面板数据库
│   ├── users.json               # 管理用户与密码哈希（0600）
│   └── initial-admin-password.txt
├── logs/                        # manager.log / wb2api.log / module.log / tunnel.log / tunnel-login.log ...
├── run/                         # PID 文件（含 tunnel.pid / tunnel.mode）
└── backups/                     # 预留
```

- 升级模块时只替换模块目录（代码、rootfs、二进制）；`/data/adb/workbuddy` 原样保留。
- 卸载模块不会删除 `/data/adb/workbuddy`；重新安装后配置和账号仍在。
- 所有含凭据的文件都在 `0700` 目录、`0600` 文件权限下创建（`umask 077`）。
- Tunnel Token 只保存在 `tunnel.env`（0600），临时传给 `cloudflared` 的 `/data/run/tunnel.token` 文件在读取后立即删除；状态 JSON 只返回 `tunnel_token_set`，日志读取会把 Token 替换为 `<redacted>`。
- CLI 授权模式下，证书和隧道凭据只保存在 `.cloudflared/`（`cert.pem` 由 `cloudflared tunnel login` 生成，隧道凭据在创建隧道时生成），不写入状态 JSON；`tunnel.env` 只记录授权方式、隧道名称、隧道 ID 和绑定域名。
- WebUI 不会把密码/密钥写入日志；`module.log` 只记录启停与错误。Rootfs 的 `/etc/resolv.conf`、`/etc/hosts` 由 proot 在启动时绑定，不包含设备私密信息。
- 管理员仍建议首次登录后在面板「设置 → 管理用户」修改密码；面板自带接口密钥管理。
- 面板自带的「一键更新 / 系统更新」在模块形态下已禁用：组装时排除了 `server/deploy/update.py`，请只通过 KernelSU Manager 更新模块，避免面板改写模块内代码。面板里对应的更新入口会提示不可用。
- 模块没有服务进程看门狗：若系统后台策略杀掉网关/面板进程，不会自动拉起；请在 WebUI 点「全部启动」，或让系统允许 KernelSU 后台运行。`wbwatch.sh` 只负责「停用/启用模块」的热重启，不监控服务存活。日志超过 5 MB 会在下次启动时截断保留尾部 1 MB。
- 如果手机在模块处于停用状态时重启，`service.sh` 不会执行，watcher 也不会运行；之后重新启用模块需要手动启动服务或再重启一次（可点 WebUI「启动热停用监听」后再停用/启用）。

### 升级时端口是否保留

`settings.env` 保留，`upstream/config.json` 的 `listen` 在每次启动时按 `UPSTREAM_PORT` 校准；因此升级后端口不会丢，且真实生效。

## 五、云端构建与发布

所有产物都在 GitHub Actions 里构建，不依赖本机编译环境：

- 工作流：[`.github/workflows/release.yml`](.github/workflows/release.yml)
- 触发方式：`workflow_dispatch`（手动，或由上游监控脚本 `gh workflow run` 调度）
- 构建内容：
  1. 下载 `upstream.json` 中固定的 `ithtelab/workbuddy-manager` Release 资产，并校验 `sha256`；
  2. 用 Go 1.22.5 交叉编译 arm64 的 `wb2api/signin_bin/login/credit/trial_bin/activity_bin`；
  3. 用 QEMU + buildx 在 amd64 runner 上构建 arm64 Ubuntu rootfs（`ci/rootfs.Dockerfile`，自动 `pip install -r server/requirements.txt`），导出 `rootfs.tar.gz`；
  4. 按 `cloudflared.json` 下载 Cloudflare 官方 `cloudflared-linux-arm64` 并校验 SHA-256；
  5. 组装模块：`server/`、`web/out/`、上游二进制与脚本、WebUI、`cloudflared`、`module.prop`、`update.json`；用 `scripts/pack-module.py`（Python zipfile）打包，`module.prop` 放首位，`rootfs.tar.gz` 以 stored 方式写入，避免 Info-ZIP 额外字段/二次压缩导致 KernelSU 解压失败；
  6. 创建 Release（`v<模块版本>`），上传模块 zip、`update.json`、`changelog.txt`、`module-meta.json`、`SHA256SUMS`；Release 说明与 `changelog.txt` 由 `CHANGELOG.md` 中当前版本（`## v<版本>`）的段落生成，包含更新内容、上游版本、更新包与升级说明；缺少该版本段落时回退为上游适配说明。已发布的 zip 不可覆盖，已存在时只补齐缺失资产，否则请递增模块版本号；
  7. 把本次的 `update.json` 提交回 `main`，供 `releases/latest/download/update.json` 和仓库内文件保持一致。

构建缓存（CI 与 Release 共用）：

- 上游 Release tarball 按 `upstream.json` 的 tag+sha256 缓存，命中后不再下载；
- arm64 Python rootfs 按上游 sha256 + `ci/rootfs.Dockerfile` 哈希缓存为 `work/rootfs.tar.gz`，命中后跳过 Docker/QEMU 构建与 apt/pip 下载；
- Docker buildx 层使用 GitHub Actions 缓存（`type=gha`），rootfs 需要重建时复用 apt/pip 层；
- Go 模块与 build cache 按上游 sha256 缓存；
- cloudflared 二进制按 `cloudflared.json` 的版本与 sha256 缓存；
- Rust 工具链、cargo registry/git 与校验程序 target 按 `Cargo.toml` 哈希缓存。

缓存过期或依赖变化时会自动回退到下载/重建，不影响正确性。

模块的 `module.prop` 写入：

```
updateJson=https://github.com/hhhmb763-collab/workbuddy-ksu-module/releases/latest/download/update.json
```

KernelSU Manager 读取该地址，在模块页面提示更新；下载 zip 后走正常的模块更新流程，`/data/adb/workbuddy` 不受影响。

## 六、上游自动监控与自适应发布

### 1. GitHub Actions 定时运行

工作流：[`.github/workflows/monitor-upstream.yml`](.github/workflows/monitor-upstream.yml)

- 每 6 小时（cron `23 */6 * * *`）以及手动 `workflow_dispatch` 运行；
- 实际执行脚本：[`scripts/monitor-upstream.sh`](scripts/monitor-upstream.sh)
- 脚本流程：
  1. 查询 `ithtelab/workbuddy-manager` 的最新 Release（上游面板与主程序随同一个包发布；脚本同时校验包内 `upstream/` 源码与 `server/requirements.txt` 是否存在）；
  2. 若 tag 比 `upstream.json` 新：下载 tarball、校验 Release 说明里的 sha256、检查 `server/main.py`、`web/out/index.html`、`upstream/go.mod`、`upstream/cmd/server/main.go`、`server/requirements.txt`，更新 `upstream.json`（含 `upstream_id`）；
  3. 把模块版本最后一位 +1 并计算 `versionCode`，写入 `version.json`，同时在 `CHANGELOG.md` 顶部写入当前版本条目（适配上游或强制修订），提交并推送 `main`；
  4. 调用 `gh workflow run release.yml --ref main` 触发同一条云端构建流水线；
  5. 等待 Release 工作流完成，并确认 `gh release view <version>` 已发布；
  6. 全程输出日志到 stdout 与 `monitor-upstream.log`；失败时打印失败原因（命令、退出码、工作流行 URL）并以非 0 退出，Actions 运行标记为失败。日志作为 artifact 上传。
- 没有新版本时，脚本还会检查 `version.json` 对应的 Release 是否存在、`update.json` 是否已同步；缺失会重新触发 release 工作流补齐（发布失败或合并后首次运行不会卡死）。
- 手动强制发一次模块版本（上游未变也把模块版本最后一位 +1）：`workflow_dispatch` 勾选 `force_revision`，或本地执行：

```bash
FORCE_REVISION=1 GH_TOKEN=*** scripts/monitor-upstream.sh
```

### 2. 本地 cron / systemd timer

脚本也可以不依赖 Actions 运行（需要 `gh` 已登录且对仓库有写权限）。本地运行默认要求当前在 `main` 分支，否则会拒绝提交；在功能分支调试请用 `--dry-run` 或设置 `ALLOW_NON_MAIN=1`（不建议用于正式发布）：

```bash
# crontab -e
23 */6 * * * cd /opt/workbuddy-ksu-module && GH_TOKEN=$(cat /root/.config/wb-gh-token) \
  bash scripts/monitor-upstream.sh >> /var/log/workbuddy-monitor.out 2>&1
```

脚本的更新日志同时追加到仓库根目录的 `monitor-upstream.log`（已被 `.gitignore` 忽略；Actions 中作为 artifact 上传）。

常用参数：

| 参数 | 作用 |
|---|---|
| `--dry-run` | 只检查与校验，不改文件、不推送、不发布 |
| `--prepare-only` | 本地更新 `upstream.json`/`version.json`，不提交不触发 |
| `--no-wait` | 触发云端构建后直接返回（不等 Release） |
| `--force-revision` | 上游未更新也把模块版本最后一位 +1 发布 |

## 七、排障

| 现象 | 排查 |
|---|---|
| WebUI 显示「请在 KernelSU 管理器的模块 WebUI 中打开」 | 必须从 KernelSU Manager 的模块页面打开 WebUI，普通浏览器没有 root shell 桥 |
| 点击启动后提示端口未监听 | 查看「日志 → 面板/网关」；首次启动面板需要几秒；检查端口是否被占用（WebUI 保存端口时会预检） |
| 面板打开空白/502 | 确认面板已启动且端口与 WebUI 右上输入框一致；查看 `manager.log` |
| 账号登录不上 | 在 WebUI「管理员账号 → 显示」读取初始密码；改过密码则用改后的密码 |
| 无法解析域名 | 模块从 Android 网络属性/`dumpsys connectivity` 提取 DNS，失败时回退 `223.5.5.5/119.29.29.29/8.8.8.8`；可在 `settings.env` 旁手动编辑 `resolv.conf`（会被下次启动覆盖）或设置环境变量 `WB_DNS_SERVERS`（调试用） |
| 更新后服务没变 | 模块更新需要重启；WebUI 中手动「全部重启」也可立即生效 |
| 开启内网穿透后申请临时地址失败 | 查看「穿透 → 穿透日志」；确认设备能访问 Cloudflare，或稍后重试（临时隧道依赖 `trycloudflare.com` 分配） |
| 命名隧道启动失败 | 确认已保存 Tunnel Token、Cloudflare 后台 Public Hostname 指向 `http://127.0.0.1:<面板端口>`，并查看穿透日志 |
| 登录 Cloudflare 后没有证书 | 查看 `logs/tunnel-login.log`；确认授权链接在有效期内完成、域名已在 Cloudflare 账户下，且手机网络能访问 Cloudflare；必要时重新点击「登录 Cloudflare」 |
| 浏览器下载了 cert.pem，cloudflared 一直 `Waiting for login...` | 手机浏览器通常不会把回调送到 `cloudflared`，而是直接下载证书；在 CLI 授权区「手动导入 cert.pem」选择下载文件或粘贴内容导入即可 |
| CLI 创建隧道/绑定域名失败 | 确认已完成登录、隧道名称只含字母数字点/下划线/短横线；域名已有 DNS 记录时勾选「覆盖已有 DNS 记录」；同名隧道若在其他机器创建，需要先删除或换名称 |
| 关闭开启内网穿透后无法启动隧道 | 总开关关闭时 `wbctl` 会拒绝启动隧道（避免误开）；请重新打开总开关后再手动启动 |
| 想完全重置数据 | 停止服务后删除 `/data/adb/workbuddy`（会丢失账号、密钥、面板数据，操作前先备份） |

日志位置：

- 模块控制日志：`/data/adb/workbuddy/logs/module.log`
- 面板：`/data/adb/workbuddy/logs/manager.log`
- 网关：`/data/adb/workbuddy/logs/wb2api.log`、`wb2api-chat.log`
- 穿透：`/data/adb/workbuddy/logs/tunnel.log`

## 八、本地验证与开发

本仓库的脚本可在 Linux 上静态检查：

```bash
sh -n module/bin/wbctl
bash -n scripts/build-module.sh
bash -n scripts/monitor-upstream.sh
node --check module/webroot/app.js
```

本仓库的验证记录见 [`docs/TEST_REPORT.md`](docs/TEST_REPORT.md)。核心验证在 `WB_RUNNER=chroot` 模式下用真实 rootfs + 真实面板/网关进程完成，覆盖：

- `wbctl init` / 状态 JSON；
- 管理员初始密码生成、显示与隐藏数据源；
- 保存自启动、修改端口、新端口真实监听、重启后端口保持；
- 模块构建脚本与 `update.json` 结构；
- WebUI 在 jsdom 中通过 mock `ksu.exec` 驱动的点击流程（自启动开关、端口保存、管理员显示/隐藏、日志、服务启停）。
- 内网穿透：用假 `cloudflared` 模拟临时/命名隧道，验证主开关与自启动语义、Token/域名保存、状态 JSON、日志脱敏、`service` 联动；
- WebUI 在 jsdom 中验证底栏切换、主开关隐藏/显示功能区、自启动保存、临时/命名启动、公网地址与日志。

> 真实 KernelSU 设备测试：KernelSU 需要 arm64 真机刷入，本仓库的普通开发环境无法代替设备验证；CI 在 GitHub Actions 上执行 arm64 交叉编译与根文件系统构建。

## 九、目录结构

```
.github/workflows/
  release.yml              # 云端构建 + 创建/更新 Release（含 Rust zip crate 解压校验）
  monitor-upstream.yml     # 定时监控上游并触发 release
module/
  bin/wbctl                # 控制脚本
  bin/wbwatch.sh           # 停用/启用模块的热重启监听（复制到数据目录常驻）
  bin/wbhostd.sh           # 宿主控制代理：面板经它启停网关，网关不被面板重启连带杀掉
  bin/proot, lib/, libexec/proot/loader  # Android arm64 proot 与依赖库
  run/                     # rootfs 内的启停脚本（由管理器调用）
  webroot/                 # 模块 WebUI（index.html / app.js / style.css）
  module.prop.in           # 版本占位模板
  hotinstall.sh            # KernelSU 热安装钩子（setsid 脱离安装器）
  hotinstall-bg.sh         # 热安装后的后台热重启worker
  customize.sh service.sh action.sh uninstall.sh emulated-soft-reboot.sh
ci/rootfs.Dockerfile       # arm64 Python rootfs 构建文件
scripts/
  build-module.sh          # 组装 zip
  pack-module.py           # Python zipfile 打包（rootfs stored、module.prop 首位）
  verify-zip.py            # 模块 zip 清单/权限/CRC 校验（CI 与 release 共用）
  monitor-upstream.sh      # 上游监控 + 发布触发
docs/TEST_REPORT.md        # 本地验证记录
cloudflared.json           # cloudflared 版本、资产名、下载地址与 SHA-256
licenses/                  # 第三方许可证全文（GPL/LGPL/BSD/Apache-2.0）
upstream.json              # 当前固定的上游版本与 sha256
version.json               # 当前模块版本与 versionCode
update.json                # KernelSU 更新清单（Release 资产的一份同步副本）
```
