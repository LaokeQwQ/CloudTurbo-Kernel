# CloudTurbo Kernel

**语言：** [English](README.md) | 简体中文

CloudTurbo Kernel 是一个专为 VPS 稳定运行优化的定制 Linux 内核构建仓库。它跟随上游 Linux 内核源码更新，并自动为 `x86_64` 与 `arm64` 架构构建可复现的内核包。

仓库本身保持轻量：不内置完整内核源码。GitHub Actions 与 Forgejo Actions 会解析上游分支、拉取固定提交的源码、注入 CloudTurbo 的 TCP 拥塞控制扩展、合并 VPS 配置片段、校验最终 `.config`，然后生成发布包。

## 目标

- 自动跟踪上游内核更新。
- 支持常见 VPS 架构：`x86_64` 与 `arm64`。
- 优先保证云服务器长期稳定运行，而不是桌面体验调优。
- 通过小而清晰的配置片段保持定制内容可审计。
- 使用 `dev` 作为自动化/集成跟踪分支，`main` 作为受保护的稳定分支。

## 一键安装

在 Debian/Ubuntu VPS 上以 root 身份运行（请使用进程替换 `bash <(curl ...)`，不要使用无 TTY 的管道 `curl ... | bash`，以确保交互菜单可正常读取输入）：

```bash
bash <(curl -fsSL https://git.laoker.cc/Laoke/CloudTurbo-Kernel/raw/branch/main/install.sh)
```

也可以从 GitHub 原站或 GitHub 镜像/代理拉取安装脚本：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/LaokeQwQ/CloudTurbo-Kernel/main/install.sh)
bash <(curl -fsSL https://gh-proxy.org/https://raw.githubusercontent.com/LaokeQwQ/CloudTurbo-Kernel/main/install.sh)
```

> **UEFI 安全启动（Secure Boot）：** CloudTurbo 构建的是未签名内核（已禁用 `CONFIG_MODULE_SIG`）。在 UEFI 服务器上重启进入 CloudTurbo 内核前，**必须关闭 Secure Boot**，否则固件会拒绝引导该内核。

安装脚本启动时会显示脚本版本号与发布日期，让你选择 English 或简体中文（`CLOUDTURBO_LANG=en|zh|zh-CN`），并选择版本/更新源：`git.laoker.cc` 自建源（`forgejo`）、GitHub 原站（`github`）或 GitHub 镜像/代理（`github-mirror`）。也可以在交互菜单中随时切换下载源，或通过环境变量预先指定。安装脚本支持从所选源的 `main` 分支自更新；当以远程方式执行时，`self-update` 会将脚本安装到 `/usr/local/bin/cloudturbo-kernel`。

安装与调优过程中，安装脚本会：

- 从所选源上已发布且非预发布的 Releases 自动列出包含当前架构 `linux-image-*` 内核包的已编译 CloudTurbo Kernel 版本；
- 自动识别当前架构（`amd64` 或 `arm64`）；
- 对版本元数据、内核包下载和安装脚本自更新统一使用所选源；
- 下载匹配的 `.deb` 内核包以及 MD5、SHA1、SHA256、SHA512 校验清单，并在安装前严格校验全部已下载的 `.deb` 文件（`--strict`）；
- 默认在校验失败时中止，需要用户明确确认高风险后才允许继续（除非设置了 `CLOUDTURBO_IGNORE_CHECKSUM=1`）；
- 默认仅安装 `linux-image-*` 和 `linux-headers-*`（默认跳过 `linux-libc-dev` 以避免多架构冲突；如需安装可设置 `CLOUDTURBO_INSTALL_LIBC_DEV=1`），并校验 `dpkg` 中每个已安装的 `linux-image-*` 状态均为 `install ok installed`；
- 在询问是否卸载旧内核之前，先校验新内核镜像 `/boot/vmlinuz-*`（若系统存在 initramfs 生成器，同时检查 `/boot/initrd.img-*`）已正确生成；
- 可选卸载旧内核：先列出精确的待删除包清单再请求确认，并保留当前运行内核、其共享头文件包以及新安装内核；
- 重新生成 GRUB 配置（若未使用 GRUB 或 `GRUB_DEFAULT` 固定了非默认项则会给出提示）；
- 可选立即重启；
- 重启后将所选 TCP 拥塞控制算法配合 `fq` pacing 写入 `/etc/sysctl.d/99-z-cloudturbo-tcp.conf`（排序晚于 `/etc/sysctl.d/99-sysctl.conf`），如有模块化的拥塞控制或 `sch_fq` 模块则持久化至 `/etc/modules-load.d/cloudturbo-tcp.conf`，并在确认运行时 sysctl 生效后才提示成功。

**TCP 拥塞控制算法说明：** CloudTurbo XanMod 7.x 内核已内置 Google BBRv3（内核算法名为 `bbr`，默认启用）、内置 BBRPlus（`bbrplus`）与标准 `cubic`，并将 `fq` 编译为默认队列调度器（qdisc）。安装脚本同时保留了 `bbr2` 和 `brutal` 入口，仅用于已提供对应算法或已额外安装内核模块的外部内核；CloudTurbo 自身的 XanMod 7.x 内核**不包含** `bbr2`（请使用 `bbr` 启用 BBRv3）。

### 常用 CLI 命令

```bash
# 交互式菜单（不传子命令时的默认行为）
sudo bash install.sh
sudo bash install.sh menu

# 查看命令行用法或脚本版本（不触发交互提示）
bash install.sh --help
bash install.sh --version

# 强制使用中文界面
CLOUDTURBO_LANG=zh sudo -E bash install.sh

# 不交互选择下载源
CLOUDTURBO_SOURCE=forgejo sudo -E bash install.sh install
CLOUDTURBO_SOURCE=github sudo -E bash install.sh install
CLOUDTURBO_SOURCE=github-mirror sudo -E bash install.sh install

# 从已发布版本安装/升级内核
sudo bash install.sh install

# 重启进入新内核后：交互选择 TCP 拥塞控制策略
# （别名：tcp、enable-tcp）
sudo bash install.sh tune

# 或直接启用指定 TCP 策略并验证生效
# （别名：enable-bbr、enable-bbrplus、enable-bbr2）
sudo bash install.sh bbr
sudo bash install.sh bbrplus
sudo bash install.sh cubic
sudo bash install.sh bbr2    # 仅适用于提供 bbr2 的外部内核
sudo bash install.sh brutal  # 仅适用于已安装 TCP Brutal 模块的内核

# 重新生成 GRUB 配置
sudo bash install.sh grub

# 查看当前内核、已安装内核包与 TCP/qdisc 状态
sudo bash install.sh status

# 从所选源的 main 分支更新安装脚本自身
# （别名：update、update-script；远程运行时会安装到 /usr/local/bin/cloudturbo-kernel）
sudo bash install.sh self-update
```

### 环境变量

| 变量名 | 说明 |
| --- | --- |
| `CLOUDTURBO_LANG` | 跳过语言选择：`en`、`zh` 或 `zh-CN`。 |
| `CLOUDTURBO_SOURCE` | 跳过源选择：`forgejo`、`github` 或 `github-mirror`。 |
| `CLOUDTURBO_GITHUB_MIRROR_PREFIX` | `github-mirror` 使用的自定义 `https://` 代理前缀（默认：`https://gh-proxy.org/`）。 |
| `CLOUDTURBO_INSTALL_LIBC_DEV` | 设为 `1` 时同时安装 `linux-libc-dev_*.deb`（默认跳过，以防多架构冲突）。 |
| `CLOUDTURBO_IGNORE_CHECKSUM` | 设为 `1` 时跳过校验失败确认提示（高风险，不建议启用）。 |
| `WORK_DIR` | 可选基础目录，脚本会在其中创建私有的临时工作目录并在退出时自动清理。 |

### 源选择逻辑

- `forgejo` 使用自建源：`https://git.laoker.cc/Laoke/CloudTurbo-Kernel`；
- `github` 直接使用 GitHub API、GitHub Releases 与 `raw.githubusercontent.com`；
- `github-mirror` 通过镜像前缀访问 GitHub 元数据、校验清单、发布包与 `install.sh`（默认前缀 `https://gh-proxy.org/`，可通过 `CLOUDTURBO_GITHUB_MIRROR_PREFIX` 覆盖）。注意：使用 `github-mirror` 时，API 响应、校验清单和 `.deb` 包都会经过该第三方代理，校验主要用于防止传输损坏，无法防范恶意代理本身。

选择 `github-mirror` 时，GitHub URL 会按如下方式重写：

```text
https://github.com/LaokeQwQ/CloudTurbo-Kernel/releases/download/...
```

变为：

```text
https://gh-proxy.org/https://github.com/LaokeQwQ/CloudTurbo-Kernel/releases/download/...
```

同样也适用于 raw GitHub 地址，例如：

```text
https://gh-proxy.org/https://raw.githubusercontent.com/LaokeQwQ/CloudTurbo-Kernel/main/install.sh
```

## 上游来源

CloudTurbo 当前支持一个活跃上游源：

- **XanMod Linux（`xanmod`）**：`https://gitlab.com/xanmod/linux.git`

当 `kernel_ref=auto` 时，`scripts/resolve-upstream.sh` 会自动解析最新的数字版本分支（例如 `7.x`）并锁定精确的提交 SHA，确保 `x86_64` 与 `arm64` 两个构建任务使用完全一致的源码树。也支持手动指定分支名、标签或 40 位提交 SHA。

> **关于 `debian` 源的说明：** `debian` 上游源（`https://salsa.debian.org/kernel-team/linux.git`）当前已禁用，因为该仓库仅包含 Debian 打包元数据，并不包含完整的 Linux 内核源码树。

## 构建

CloudTurbo 同时提供 **GitHub Actions** 与 **Forgejo Actions** 构建工作流：

### GitHub Actions（`.github/workflows/build-kernel.yml`）

可通过 **Actions -> Build Kernel -> Run workflow** 手动触发，或按每周定时计划自动运行。手动输入参数：

- `source`：`xanmod`
- `kernel_ref`：`auto` 或显式分支、标签、提交 SHA
- `arch`：`x86_64`、`arm64` 或 `both`（手动触发默认：`x86_64`）
- `build_debs`：`"true"` 或 `"false"`（默认：`"true"`）
- `publish_release`：`"true"` 或 `"false"`（手动触发默认：`"false"`）

只要 `build_debs=true`（包括定时触发运行），工作流产物（Artifacts）都会包含最终 `.config`、`metadata-<arch>.env`、构建日志、校验清单与 `.deb` 包。当 `publish_release=true` 且 `build_debs=true` 时，独立的发布任务会先创建草稿（Draft）GitHub Release，上传全部架构资产并使用 `--strict` 校验所有校验清单，全部通过后才会正式发布。

### Forgejo Actions（`.forgejo/workflows/build-kernel.yml`）

运行于 `git.laoker.cc`，会在推送到 `main` 且改动 `.forgejo/workflows/build-kernel.yml`、`config/cloudturbo-vps.config` 或 `scripts/**` 时触发，也支持手动触发或每周定时运行（定时运行时若已存在相同解析分支与提交的 Forgejo Release 则自动跳过）。手动触发默认参数为 `arch=both`、`build_debs=true`、`publish_release=true`。构建包与校验清单会直接发布并校验到 Forgejo Releases（Forgejo 工作流不上传 Artifacts）。

### 通用构建机制

每次发布构建都会生成独立的 release tag（`cloudturbo-<source>-<ref>-<sha7>-r<run>`），因此即使重复构建同一个上游内核，也会保留为单独的 CloudTurbo 版本，而不是覆盖上一个 release。安装脚本列出的“已编译版本”来自**所选发布源**（Forgejo 或 GitHub）上已发布的 Releases。发布版本会附带 `MD5SUMS`、`SHA1SUMS`、`SHA256SUMS`、`SHA512SUMS` 校验清单，在发布阶段和 `install.sh` 安装前都会完成校验。每次构建时，`scripts/integrate-tcp-cc.sh` 会拉取固定提交并经 SHA-256 校验的 UJX6N 6.x BBRPlus 补丁，自动适配当前内核的 TCP 拥塞控制 API；`scripts/check-kernel-config.sh` 会在打包前审计所有关键 VPS 配置项。在可用时会启用 `ccache` 以加速重复编译。

## 上游跟踪

**Track Upstream** 工作流（`.github/workflows/track-upstream.yml`，仅运行于 GitHub Actions）每天定时运行，也可手动触发。它会使用 `main` 分支上的最新解析脚本解析 XanMod 上游 HEAD，并与 `dev` 分支上的 `state/upstream.json` 对比；检测到上游更新后会：

1. 在 `main` 分支上派发 `.github/workflows/build-kernel.yml`，以 `arch=both`、`build_debs=true`、`publish_release=true` 构建并发布 `x86_64` 与 `arm64`；
2. 仅在派发成功后，再将更新后的 `state/upstream.json` 提交并推送到 `dev` 分支。

由于 `Track Upstream` 运行在 GitHub Actions 上，它会自动把新版本发布到 **GitHub Releases**；自建 Forgejo（`git.laoker.cc`）则通过自身的 `.forgejo/workflows/build-kernel.yml`（推送至 `main`、每周定时计划或手动触发）发布版本。也可以不等待 `state/upstream.json` 更新，随时直接手动运行任一构建工作流。

## VPS 默认配置

CloudTurbo 的内核配置片段位于 `config/cloudturbo-vps.config`，重点包括：

- **云虚拟化与存储/网卡驱动：** KVM、virtio、NVMe、PCI/PCIe ACPI 热插拔、virtio RNG、Azure/Hyper-V（`HYPERV`、`HYPERV_STORAGE`、`HYPERV_NET`、`PCI_HYPERV`、`MICROSOFT_MANA`、`HYPERV_UTILS`、`HYPERV_BALLOON`）、Xen（`XEN`、`XEN_PV`/`PVHVM`/`PVH`、`XEN_BLKDEV_FRONTEND`、`XEN_NETDEV_FRONTEND`、`HVC_XEN`）、VMware（`VMXNET3`、`VMWARE_PVSCSI`、LSI Fusion / MPT3SAS）、AWS ENA、GCP gVNIC、Intel（`E1000`/`E1000E`、`IGB`/`IGBVF`、`IXGBE`/`IXGBEVF`、`I40E`、`I40EVF`/`IAVF`）、Mellanox 与 Broadcom。
- **文件系统、加密、RAID 与救援控制台：** EXT4、XFS、Btrfs、F2FS、OverlayFS、FUSE、带 XZ/LZO/LZ4/ZSTD/XATTR 解压支持的 SquashFS（兼容 Ubuntu `snapd`）、Device Mapper LUKS/LVM（`DM_CRYPT`、`CRYPTO_XTS`、`DM_SNAPSHOT`、`DM_THIN_PROVISIONING`）、`mdadm` RAID 0/1/10、压缩固件加载（XZ/ZSTD），以及 UEFI/VNC 帧缓冲控制台（`SYSFB_SIMPLEFB`、`DRM_SIMPLEDRM`、`DRM_FBDEV_EMULATION`、`FRAMEBUFFER_CONSOLE`、Bochs/Cirrus/QXL/VMWGFX）。
- **TCP、网络与防火墙：** 编译内置默认 `fq` 队列调度器（`CONFIG_DEFAULT_NET_SCH="fq"`）、默认 BBR/BBRv3（`bbr`）与内置 BBRPlus（`bbrplus`）、WireGuard、IPv4/IPv6 策略路由（`MULTIPLE_TABLES`）、SYN Cookies、TPROXY 与 IPSet、nftables NAT、bridge netfilter、`veth`，以及 UFW/iptables 兼容模块（filter、state、log、comment、multiport、limit、REJECT、IPv6 rt/hl）。
- **服务器调优、安全与可靠性：** 250 Hz 服务器时钟频率（`HZ_250`）、禁用桌面 Intel `i915` 核显内置、AppArmor、Landlock、seccomp、cgroups/namespaces、PSI、fanotify、`/proc/config.gz`（`IKCONFIG_PROC`）、`CONFIG_PANIC_ON_OOPS=y` 配合 `CONFIG_PANIC_TIMEOUT=10`（发生内核恐慌 10 秒后自动重启而非让无头 VPS 永久卡死），以及 `CONFIG_DEBUG_INFO_NONE=y` 并禁用重型 sanitizer，同时保留 `KALLSYMS_ALL`、追踪与内核 watchdog 能力。

### 运行时 Sysctl 配置

- **由 `install.sh` 自动管理：** 启用任意 TCP 策略（`bbr`、`bbrplus`、`cubic` 等）时，安装脚本会写入 `/etc/sysctl.d/99-z-cloudturbo-tcp.conf`（文件名排序晚于 Debian/Ubuntu 指向 `/etc/sysctl.conf` 的 `/etc/sysctl.d/99-sysctl.conf`），应用安全的 VPS TCP 与恐慌自动重启默认值（`kernel.panic = 10`、`kernel.panic_on_oops = 1`），并在使用模块化拥塞控制或 `sch_fq` 时写入 `/etc/modules-load.d/cloudturbo-tcp.conf`。
- **可选完整 VPS 模板：** `config/sysctl.d/90-cloudturbo.conf` 提供与脚本一致的 VPS 默认值，并额外包含临时端口范围（`16384 65535`）与 VM 写回调优。如需启用可手动安装：

```bash
sudo install -m0644 config/sysctl.d/90-cloudturbo.conf /etc/sysctl.d/90-cloudturbo.conf && sudo sysctl --system
```

请注意，`/etc/sysctl.d/99-sysctl.conf`（`/etc/sysctl.conf`）排序晚于 `90-cloudturbo.conf`，若其中存在同名配置项会覆盖前者。

## 分支模型

- `main`：受保护的稳定分支（`install.sh`、`self-update` 以及 `Track Upstream` 自动触发的发布构建均基于此分支）。
- `dev`：集成与自动化状态分支（`state/upstream.json` 的上游跟踪记录提交在此分支）。

两个分支都可以用于构建。正式变更建议先进入 `dev`，确认后再合入 `main`。

## 许可证

仓库内脚本和配置使用 `GPL-2.0-only`。Linux 内核源码和上游构建产物仍遵循各自上游许可证。
