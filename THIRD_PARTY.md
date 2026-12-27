# 第三方组件

- **workbuddy-manager / workbuddy2api**：MIT，来自 ithtelab/workbuddy-manager 官方 Release（构建时从上游 Release 下载、校验 SHA-256 后打包，不在本仓库内重分发源码）。
- **proot**：GPL-2.0，来自 Termux `proot` 包（5.1.107.105，aarch64）。随模块 `bin/proot` 与 `libexec/proot/loader` 分发；许可证全文见 `licenses/GPL-2.0.txt`。
- **libtalloc**：LGPL-3.0，来自 Termux `libtalloc` 2.6.0；许可证全文见 `licenses/LGPL-3.0.txt`。
- **libandroid-shmem**：BSD-3-Clause，来自 Termux `libandroid-shmem` 0.7；许可证见 `licenses/libandroid-shmem.BSD-3-Clause.txt`。
- **cloudflared**：Apache-2.0，Cloudflare 官方 `2026.12.2` `cloudflared-linux-arm64` 发布二进制（SHA-256 固定于 `cloudflared.json`，随模块 `payload/cloudflared/cloudflared` 分发）；许可证全文见 `licenses/Apache-2.0.txt`。
- **Ubuntu 24.04 rootfs**：由构建流水线在 arm64 容器内组装，仅作为 Python 运行环境；不含用户数据。
- **kernelsu WebUI JS 接口**：页面只使用 KernelSU Manager 注入的 `ksu.exec`，未打包额外前端依赖。

本仓库自有脚本与页面采用 MIT 许可，见 LICENSE。模块 zip 内同时包含 `THIRD_PARTY.md` 与 `licenses/`。
