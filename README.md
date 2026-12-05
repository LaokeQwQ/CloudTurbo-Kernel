# CloudTurbo Kernel

**Language:** English | [简体中文](README.zh-CN.md)

CloudTurbo Kernel is a VPS-focused custom Linux kernel build repository. It follows upstream Linux kernel sources and automatically builds reproducible kernel packages for `x86_64` and `arm64`.

The repository intentionally stays small: it does not vendor a full kernel tree. GitHub Actions and Forgejo Actions resolve the upstream branch, fetch the pinned source commit, inject the CloudTurbo TCP congestion-control additions, apply the VPS-oriented kernel config fragment, verify the resulting `.config`, and build release packages.

## Goals

- Track upstream kernel changes automatically.
- Build for common VPS architectures: `x86_64` and `arm64`.
- Favor reliable cloud operation over desktop tuning.
- Keep the customization auditable through a small config fragment.
- Use `dev` for automation/integration tracking and `main` for the protected stable branch.

## One-Click Install

Run the installer on a Debian/Ubuntu VPS as root (use process substitution `bash <(curl ...)` rather than piping `curl ... | bash` so interactive prompts have a TTY):

```bash
bash <(curl -fsSL https://git.laoker.cc/Laoke/CloudTurbo-Kernel/raw/branch/main/install.sh)
```

GitHub raw and GitHub mirror/proxy entry points are also supported:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/LaokeQwQ/CloudTurbo-Kernel/main/install.sh)
bash <(curl -fsSL https://gh-proxy.org/https://raw.githubusercontent.com/LaokeQwQ/CloudTurbo-Kernel/main/install.sh)
```

> **UEFI Secure Boot:** CloudTurbo builds unsigned kernels (`CONFIG_MODULE_SIG` is disabled). On UEFI servers, **Secure Boot must be disabled** before rebooting into a CloudTurbo kernel, otherwise the firmware will refuse to boot it.

At startup the installer displays its script version and release date, lets you choose English or Simplified Chinese (`CLOUDTURBO_LANG=en|zh|zh-CN`), and lets you choose the release/update source: the self-hosted `git.laoker.cc` (`forgejo`), GitHub (`github`), or a GitHub mirror/proxy (`github-mirror`). You can also switch the release source later from the interactive menu, or preselect options via environment variables. The installer supports self-update from the `main` branch of the selected source; when invoked remotely, `self-update` installs the script to `/usr/local/bin/cloudturbo-kernel`.

During installation and tuning, the installer will:

- list compiled CloudTurbo Kernel versions from published, non-prerelease releases on the selected source that contain `linux-image-*` packages for your architecture;
- detect the current architecture (`amd64` or `arm64`);
- use the selected source consistently for release metadata, package downloads, and self-update;
- download the matching `.deb` kernel packages along with MD5, SHA1, SHA256, and SHA512 checksum manifests, and verify all downloaded `.deb` files strictly (`--strict`) before installation;
- stop on checksum mismatch by default, requiring explicit high-risk confirmation to continue (unless `CLOUDTURBO_IGNORE_CHECKSUM=1` is set);
- install `linux-image-*` and `linux-headers-*` by default (`linux-libc-dev` is skipped by default to avoid multi-arch conflicts; set `CLOUDTURBO_INSTALL_LIBC_DEV=1` to opt in) and verify that `dpkg` marks every installed `linux-image-*` package as `install ok installed`;
- verify that the new kernel image under `/boot/vmlinuz-*` (and `/boot/initrd.img-*` when an initramfs generator is present) exists before offering to clean up old kernels;
- optionally purge old kernels after displaying the exact removal list, while keeping the running kernel, its shared header packages, and the newly installed kernel;
- regenerate GRUB (and warn if GRUB is absent or `GRUB_DEFAULT` pins a non-default entry);
- optionally reboot;
- after reboot, configure your chosen TCP congestion control with `fq` pacing in `/etc/sysctl.d/99-z-cloudturbo-tcp.conf` (which sorts after `/etc/sysctl.d/99-sysctl.conf`), persist any modular congestion-control or `sch_fq` modules in `/etc/modules-load.d/cloudturbo-tcp.conf`, and verify the live sysctl values before reporting success.

**TCP congestion control algorithms:** CloudTurbo XanMod 7.x kernels compile in Google's BBRv3 as `bbr` (default), BBRPlus as `bbrplus`, and standard `cubic`, with `fq` compiled in as the default qdisc. The installer also provides `bbr2` and `brutal` actions for external kernels or separately installed kernel modules that expose those algorithms; CloudTurbo XanMod 7.x kernels themselves do **not** include `bbr2` (use `bbr` for BBRv3).

### Direct CLI Commands

```bash
# Interactive menu (default when no subcommand is given)
sudo bash install.sh
sudo bash install.sh menu

# Show CLI usage or script version (no interactive prompt)
bash install.sh --help
bash install.sh --version

# Force Simplified Chinese UI
CLOUDTURBO_LANG=zh sudo -E bash install.sh

# Force a release source without the interactive prompt
CLOUDTURBO_SOURCE=forgejo sudo -E bash install.sh install
CLOUDTURBO_SOURCE=github sudo -E bash install.sh install
CLOUDTURBO_SOURCE=github-mirror sudo -E bash install.sh install

# Install/upgrade kernel from published releases
sudo bash install.sh install

# After reboot: choose a TCP congestion-control strategy interactively
# (aliases: tcp, enable-tcp)
sudo bash install.sh tune

# Or enable a specific TCP strategy directly and verify it took effect
# (aliases: enable-bbr, enable-bbrplus, enable-bbr2)
sudo bash install.sh bbr
sudo bash install.sh bbrplus
sudo bash install.sh cubic
sudo bash install.sh bbr2    # only on external kernels exposing bbr2
sudo bash install.sh brutal  # only when TCP Brutal module is installed

# Regenerate GRUB configuration
sudo bash install.sh grub

# Show current kernel, installed kernel packages, and TCP/qdisc status
sudo bash install.sh status

# Update the installer script from the selected source's main branch
# (aliases: update, update-script; installs to /usr/local/bin/cloudturbo-kernel when run remotely)
sudo bash install.sh self-update
```

### Environment Variables

| Variable | Description |
| --- | --- |
| `CLOUDTURBO_LANG` | Skip language prompt: `en`, `zh`, or `zh-CN`. |
| `CLOUDTURBO_SOURCE` | Skip source prompt: `forgejo`, `github`, or `github-mirror`. |
| `CLOUDTURBO_GITHUB_MIRROR_PREFIX` | Custom `https://` proxy prefix for `github-mirror` (default: `https://gh-proxy.org/`). |
| `CLOUDTURBO_INSTALL_LIBC_DEV` | Set to `1` to also install `linux-libc-dev_*.deb` (skipped by default to prevent multi-arch conflicts). |
| `CLOUDTURBO_IGNORE_CHECKSUM` | Set to `1` to bypass checksum mismatch confirmation prompts (high risk; not recommended). |
| `WORK_DIR` | Optional base directory where the installer creates its private temporary working directory (cleaned up on exit). |

### Source Behavior

- `forgejo` uses the self-hosted source at `https://git.laoker.cc/Laoke/CloudTurbo-Kernel`.
- `github` uses the GitHub API, GitHub Releases, and `raw.githubusercontent.com` directly.
- `github-mirror` accesses GitHub metadata, checksums, release packages, and `install.sh` through a mirror prefix (default `https://gh-proxy.org/`, configurable via `CLOUDTURBO_GITHUB_MIRROR_PREFIX`). Note that under `github-mirror`, API responses, checksum manifests, and `.deb` files all transit the mirror proxy, so checksum checks guard against corruption rather than a malicious proxy.

When `github-mirror` is selected, GitHub URLs are rewritten like this:

```text
https://github.com/LaokeQwQ/CloudTurbo-Kernel/releases/download/...
```

becomes:

```text
https://gh-proxy.org/https://github.com/LaokeQwQ/CloudTurbo-Kernel/releases/download/...
```

The same prefix applies to raw GitHub URLs, for example:

```text
https://gh-proxy.org/https://raw.githubusercontent.com/LaokeQwQ/CloudTurbo-Kernel/main/install.sh
```

## Upstreams

CloudTurbo currently builds from one active upstream source:

- **XanMod Linux (`xanmod`)**: `https://gitlab.com/xanmod/linux.git`

With `kernel_ref=auto`, `scripts/resolve-upstream.sh` resolves the latest numeric release branch (for example `7.x`) and pins its exact commit SHA so both `x86_64` and `arm64` jobs build the identical source tree. Explicit branch names, tags, or 40-character commit SHAs are also accepted.

> **Note on `debian`:** The `debian` upstream source (`https://salsa.debian.org/kernel-team/linux.git`) is currently disabled because that repository contains Debian packaging metadata only rather than a full Linux kernel source tree.

## Build

CloudTurbo provides build workflows for both **GitHub Actions** and **Forgejo Actions**:

### GitHub Actions (`.github/workflows/build-kernel.yml`)

Triggered manually via **Actions -> Build Kernel -> Run workflow** or on a weekly schedule. Manual inputs:

- `source`: `xanmod`
- `kernel_ref`: `auto` or an explicit branch, tag, or commit SHA
- `arch`: `x86_64`, `arm64`, or `both` (default: `x86_64` on manual dispatch)
- `build_debs`: `"true"` or `"false"` (default: `"true"`)
- `publish_release`: `"true"` or `"false"` (default: `"false"` on manual dispatch)

Workflow artifacts include the final `.config`, `metadata-<arch>.env`, build logs, checksum manifests, and `.deb` packages whenever `build_debs=true` (including scheduled runs). When `publish_release=true` and `build_debs=true`, a dedicated publish job creates a draft GitHub Release, uploads all architecture assets, verifies every checksum manifest with `--strict`, and publishes the release only after verification succeeds.

### Forgejo Actions (`.forgejo/workflows/build-kernel.yml`)

Runs on `git.laoker.cc` on pushes to `main` touching `.forgejo/workflows/build-kernel.yml`, `config/cloudturbo-vps.config`, or `scripts/**`, on manual dispatch, or on a weekly schedule (skipping scheduled builds if a Forgejo release for the same resolved ref and commit already exists). Manual defaults are `arch=both`, `build_debs=true`, and `publish_release=true`. Packages and checksum manifests are published and verified directly on Forgejo Releases (Forgejo does not upload workflow artifacts).

### Shared Build Details

Each published workflow run receives its own release tag (`cloudturbo-<source>-<ref>-<sha7>-r<run>`), so a rebuild of the same upstream kernel is preserved as a distinct CloudTurbo build version rather than overwriting the previous release. Published releases on the **selected release source** (Forgejo or GitHub) are what the one-click installer lists as compiled versions. Release packages include `MD5SUMS`, `SHA1SUMS`, `SHA256SUMS`, and `SHA512SUMS` manifests, verified both during release publishing and by `install.sh` before installation. During each build, `scripts/integrate-tcp-cc.sh` fetches a commit-pinned UJX6N 6.x BBRPlus patch verified by SHA-256 and adapts it to the kernel's TCP congestion-control API, and `scripts/check-kernel-config.sh` audits required VPS options before packaging. Repeated builds use `ccache` when available to speed up compilation.

## Upstream Tracking

The **Track Upstream** workflow (`.github/workflows/track-upstream.yml`, GitHub Actions only) runs daily on a schedule and can also be triggered manually. It runs the resolver from `main` against XanMod, compares the result with `state/upstream.json` on the `dev` branch, and when an upstream update is detected:

1. dispatches `.github/workflows/build-kernel.yml` on `main` for `x86_64` and `arm64` (`arch=both`, `build_debs=true`, `publish_release=true`);
2. commits and pushes the updated `state/upstream.json` to `dev` only after dispatch succeeds.

Because `Track Upstream` runs on GitHub Actions, it automatically publishes updated releases to **GitHub Releases**. The self-hosted Forgejo instance (`git.laoker.cc`) publishes updates through `.forgejo/workflows/build-kernel.yml` (push to `main`, weekly schedule, or manual run). You can also trigger either build workflow directly at any time without waiting for `state/upstream.json`.

## VPS Defaults

CloudTurbo's kernel config fragment lives in `config/cloudturbo-vps.config` and focuses on:

- **Cloud virtualization & storage/NIC drivers:** KVM, virtio, NVMe, PCI/PCIe ACPI hotplug, virtio RNG, Azure/Hyper-V (`HYPERV`, `HYPERV_STORAGE`, `HYPERV_NET`, `PCI_HYPERV`, `MICROSOFT_MANA`, `HYPERV_UTILS`, `HYPERV_BALLOON`), Xen (`XEN`, `XEN_PV`/`PVHVM`/`PVH`, `XEN_BLKDEV_FRONTEND`, `XEN_NETDEV_FRONTEND`, `HVC_XEN`), VMware (`VMXNET3`, `VMWARE_PVSCSI`, LSI Fusion / MPT3SAS), AWS ENA, GCP gVNIC, Intel (`E1000`/`E1000E`, `IGB`/`IGBVF`, `IXGBE`/`IXGBEVF`, `I40E`, `I40EVF`/`IAVF`), Mellanox, and Broadcom.
- **Filesystems, encryption, RAID & console:** EXT4, XFS, Btrfs, F2FS, OverlayFS, FUSE, SquashFS with XZ/LZO/LZ4/ZSTD/XATTR decompressors (for Ubuntu `snapd`), device-mapper LUKS/LVM (`DM_CRYPT`, `CRYPTO_XTS`, `DM_SNAPSHOT`, `DM_THIN_PROVISIONING`), `mdadm` RAID 0/1/10, compressed firmware loading (XZ/ZSTD), and UEFI/VNC framebuffer console support (`SYSFB_SIMPLEFB`, `DRM_SIMPLEDRM`, `DRM_FBDEV_EMULATION`, `FRAMEBUFFER_CONSOLE`, Bochs/Cirrus/QXL/VMWGFX).
- **TCP, networking & firewalls:** compiled-in default `fq` qdisc (`CONFIG_DEFAULT_NET_SCH="fq"`), default BBR/BBRv3 (`bbr`) and built-in BBRPlus (`bbrplus`), WireGuard, IPv4/IPv6 policy routing (`MULTIPLE_TABLES`), SYN cookies, TPROXY and IPSet, nftables NAT, bridge netfilter, `veth`, and UFW/iptables compatibility modules (filter, state, log, comment, multiport, limit, REJECT, IPv6 rt/hl).
- **Server tuning, security & reliability:** 250 Hz server timer (`HZ_250`), desktop Intel `i915` GPU disabled, AppArmor, Landlock, seccomp, cgroups/namespaces, PSI, fanotify, `/proc/config.gz` (`IKCONFIG_PROC`), `CONFIG_PANIC_ON_OOPS=y` with `CONFIG_PANIC_TIMEOUT=10` (auto-reboot after 10 s instead of hanging headless VPSs), and `CONFIG_DEBUG_INFO_NONE=y` with sanitizers disabled while preserving `KALLSYMS_ALL`, tracing, and kernel watchdogs.

### Runtime Sysctl Configuration

- **Managed by `install.sh`:** When you enable a TCP strategy (`bbr`, `bbrplus`, `cubic`, etc.), the installer writes `/etc/sysctl.d/99-z-cloudturbo-tcp.conf` (which sorts after Debian/Ubuntu's `/etc/sysctl.d/99-sysctl.conf` symlink to `/etc/sysctl.conf`) with safe VPS TCP and panic defaults (`kernel.panic = 10`, `kernel.panic_on_oops = 1`), and persists modular CC/`sch_fq` entries in `/etc/modules-load.d/cloudturbo-tcp.conf`.
- **Optional full VPS template:** `config/sysctl.d/90-cloudturbo.conf` provides the aligned VPS defaults plus ephemeral port range (`16384 65535`) and VM writeback tuning. Install it manually if desired:

```bash
sudo install -m0644 config/sysctl.d/90-cloudturbo.conf /etc/sysctl.d/90-cloudturbo.conf && sudo sysctl --system
```

Note that `/etc/sysctl.d/99-sysctl.conf` (`/etc/sysctl.conf`) sorts after `90-cloudturbo.conf` and can override overlapping keys if present.

## Branch Model

- `main`: protected stable branch (source of `install.sh`, `self-update`, and automated `Track Upstream` release builds).
- `dev`: integration and automation state branch (`state/upstream.json` tracking updates are committed here).

Builds are allowed from both branches. Release-quality changes should land through `dev` first and then be merged into `main`.

## License

Repository scripts and configuration are licensed under `GPL-2.0-only`. Linux kernel source and upstream build outputs remain under their respective upstream licenses.
