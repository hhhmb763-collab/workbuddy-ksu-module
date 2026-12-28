# 仓库开发指引（WorkBuddy KSU 模块）

## 项目定位

把 workbuddy-manager（面板）与 workbuddy2api（网关）以及 proot/Ubuntu Python rootfs 打包成 KernelSU 模块，`wbctl` 负责控制，`module/webroot/` 下的 WebUI 在 KernelSU Manager 中打开。仅支持 arm64。

## 目录结构

- `module/`：模块内容本体
  - `bin/wbctl`：控制脚本（init / service / set-autostart / set-ports / watcher / agent / tunnel-* / status / logs / admin-info）。所有启停与隧道操作都经它。
  - `bin/wbhostd.sh`：宿主控制代理，面板 rootfs 内的脚本通过 `/data/run/agent` 请求它，避免网关随面板 proot 退出被杀；请求白名单在脚本尾部。
  - `bin/wbwatch.sh`：模块停用/启用热重启监听。
  - `webroot/`：WebUI（`index.html` / `app.js` / `style.css`），底栏「首页 / 穿透」。
  - `service.sh` / `customize.sh` / `action.sh` / `uninstall.sh` / `hotinstall*.sh` / `emulated-soft-reboot.sh`：模块生命周期脚本。
  - `module.prop.in`：版本占位模板，由构建脚本替换 `@VERSION@` / `@VERSION_CODE@` / `@REPO@`。
- `scripts/build-module.sh`：组装模块 zip；`scripts/pack-module.py` 打包（rootfs stored、module.prop 首位）；`scripts/verify-zip.py` 校验清单/权限/CRC；`scripts/monitor-upstream.sh` 上游监控。
- `cloudflared.json`：固定的 cloudflared 版本、资产、下载地址与 SHA-256（arm64）。
- `upstream.json` / `version.json` / `update.json`：上游与模块版本信息（构建时读取）。
- `docs/TEST_REPORT.md`：本地验证记录。`THIRD_PARTY.md` 与 `licenses/`：第三方组件与许可证全文。
- `.github/workflows/`：`ci.yml`（PR 静态检查 + 构建）、`release.yml`（手动/被调用发布）、`monitor-upstream.yml`（定时检测上游）。

## 构建方式

只走 GitHub Actions 云端构建，本地不编译 Go/Rust 等工具链：

```bash
# build-module.sh 必填环境变量
UPSTREAM_TARBALL UPSTREAM_SHA256 UPSTREAM_TAG VERSION VERSION_CODE \
  ROOTFS_TARBALL REPO CLOUDFLARED_BIN
```

Cloudflare 二进制不提交进仓库：CI/Release 按 `cloudflared.json` 下载并校验 SHA-256，缓存为 `work/cloudflared`，通过 `CLOUDFLARED_BIN` 交给组装脚本，落到模块 `payload/cloudflared/cloudflared`。

本地静态检查（提交前必跑）：

```bash
for f in $(find module -name '*.sh' -o -path 'module/bin/wbctl'); do sh -n "$f"; done
bash -n scripts/build-module.sh
bash -n scripts/monitor-upstream.sh
node --check module/webroot/app.js
python3 - <<'PY'
import json, yaml, glob
for f in ('upstream.json', 'version.json', 'update.json', 'cloudflared.json'):
    json.load(open(f, encoding='utf-8'))
for f in glob.glob('.github/workflows/*.yml'):
    yaml.safe_load(open(f, encoding='utf-8'))
PY
```

## 约定与注意事项

- 版本：`version.json` / `update.json` 一起改；`versionCode` 递增。每个 Release 的 zip 不可覆盖，已存在时 Release 工作流只补缺失资产。
- Release 说明（`changelog.txt` 与 GitHub Release 文本）由 `CHANGELOG.md` 当前版本文段生成，每次发布必须在 `CHANGELOG.md` 顶部写好对应版本（未发布时用 `## vX.Y.Z — 未发布`）；`scripts/monitor-upstream.sh` 自动升版时会补写条目。改版式时同步验证 `release.yml` 的提取逻辑。
- 提交信息带 `[skip ci]` 时表示不触发云端构建（例如文档、版本号提交）；功能 PR 仍由 PR 的 `pull_request` 检查验证。只提交 PR 的交付不要合并。
- 隧道：`tunnel.env`（0600）保存 `TUNNEL_ENABLED`（总开关）/ `TUNNEL_AUTOSTART`（自启动）/ `TUNNEL_MODE` / `TUNNEL_DOMAIN` / `TUNNEL_TOKEN` / `TUNNEL_AUTH`（`token|cli`）/ `TUNNEL_NAME` / `TUNNEL_ID`；总开关关闭时 `wbctl` 拒绝启动隧道，并在保存时清掉自启动、停止正在运行的隧道。
- 隧道授权：默认 `TUNNEL_AUTH=token`（Zero Trust Tunnel Token）。`TUNNEL_AUTH=cli` 使用本地托管隧道：`wbctl tunnel-login` 启动 `cloudflared tunnel login`，由 `cloudflared` 轮询 Cloudflare 并写 `/data/.cloudflared/cert.pem`（授权成功后清空含一次性链接的 `tunnel-login.log`）。部分浏览器会改为下载 `cert.pem` 而 `cloudflared` 一直 `Waiting for login...`，此时用 `wbctl tunnel-cert-import <pem 内容>`（WebUI「手动导入 cert.pem」）校验 `BEGIN/END ARGO TUNNEL TOKEN` 标记、用 rootfs 内 Python 解码 Base64 JSON 并确认含 `zoneID`/`accountID`/`apiToken` 后写入 0600 证书并停止登录进程。`wbctl tunnel-provision <name> <domain> [force]` 创建/复用隧道、生成 `/data/.cloudflared/<id>.json` 凭据并执行 `route dns`（force=1 时加 `--overwrite-dns`），保存配置时固定 `TUNNEL_MODE=named`。启动时由 `wbctl` 重新生成 `/data/.cloudflared/config.yml`（ingress 指向当前面板端口）并运行 `cloudflared tunnel --no-autoupdate --config ... run`。`.cloudflared` 在 `$DATA_HOST/.cloudflared`（0700/0600）持久化；`tunnel-login`/`tunnel-login-stop`/`tunnel-provision` 委托宿主代理执行，避免管理器退后台时进程被杀。
- 安全：Token 不写日志、不出现在状态 JSON、不进入 `cloudflared` 命令行（命名模式通过 `/data/run/tunnel.token` 临时文件传给进程后删除；WebUI 保存时 Token 仍会作为 `wbctl` 的 shell 参数短暂出现在 `ksu.exec` 命令中，Android 默认 `hidepid` 下其他应用不可见），`wbctl logs tunnel` 读取时替换为 `<redacted>`；CLI 的 `cert.pem`、隧道凭据与 `config.yml` 只在 `.cloudflared/`（0600）保存，不写入状态 JSON；隧道只转发面板端口。
- WebUI 与 wbctl 之间只通过 `ksu.exec` 调 `sh /data/adb/modules/workbuddy_ksu/bin/wbctl <args>`；参数必须用 `shQuote()` 做 shell 单引号转义。服务启停/端口/隧道启动操作走宿主代理，不要直接在主脚本里起长期进程。
- `wbhostd.sh` 白名单新增请求时必须校验参数（参考 `set-ports` / `tunnel-start quick|named` 的写法）。
- 测试可用 `WB_RUNNER=chroot` 指向测试 rootfs + 假 cloudflared；不要把测试 rootfs、token、`__pycache__` 等加入提交。
- 构建脚本需要 `CLOUDFLARED_BIN`，旧调用方未传该变量会直接失败，这是有意为之。
- 修改行为或构建方式时，同步更新 `README.md`、`docs/TEST_REPORT.md` 与本文件。
