#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -Eeuo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"
export DEBIAN_FRONTEND=noninteractive

SCRIPT_VERSION="1.4.0"
SCRIPT_RELEASE_DATE="2026-12-05"
GITHUB_OWNER="LaokeQwQ"
GITHUB_REPO="CloudTurbo-Kernel"
FORGEJO_OWNER="Laoke"
FORGEJO_REPO="CloudTurbo-Kernel"
FORGEJO_BASE_URL="https://git.laoker.cc"
API_BASE=""
RAW_INSTALL_URL=""
GIT_SOURCE="${CLOUDTURBO_SOURCE:-}"
GIT_SOURCE_LABEL=""
SELF_INSTALL_PATH="/usr/local/bin/cloudturbo-kernel"
USER_WORK_DIR="${WORK_DIR:-}"
WORK_DIR=""
CREATED_WORK_DIR=""
SYSCTL_FILE="/etc/sysctl.d/99-z-cloudturbo-tcp.conf"
LEGACY_SYSCTL_FILE="/etc/sysctl.d/99-cloudturbo-tcp.conf"
MODULES_LOAD_FILE="/etc/modules-load.d/cloudturbo-tcp.conf"
DEFAULT_MIRROR_PREFIX="https://gh-proxy.org/"
DEFAULT_CUSTOM_MIRROR_PREFIX="${CLOUDTURBO_GITHUB_MIRROR_PREFIX:-}"
MIRROR_PREFIX="${CLOUDTURBO_GITHUB_MIRROR_PREFIX:-}"
LANGUAGE="${CLOUDTURBO_LANG:-}"
INSTALLED_BOOT_VERSIONS=""
INSTALLED_PACKAGE_VERSIONS=""

cleanup_work_dir() {
  if [[ -n "${CREATED_WORK_DIR:-}" && -d "$CREATED_WORK_DIR" ]]; then
    rm -rf -- "$CREATED_WORK_DIR"
    CREATED_WORK_DIR=""
    WORK_DIR=""
  fi
}
trap cleanup_work_dir EXIT

init_work_dir() {
  local parent_dir
  cleanup_work_dir
  if [[ -n "${USER_WORK_DIR:-}" ]]; then
    parent_dir="$USER_WORK_DIR"
    mkdir -p -- "$parent_dir"
  else
    parent_dir="${TMPDIR:-/tmp}"
  fi
  if [[ "$parent_dir" == "/" ]]; then
    CREATED_WORK_DIR="$(mktemp -d "/cloudturbo-kernel.XXXXXX")"
  else
    CREATED_WORK_DIR="$(mktemp -d "${parent_dir%/}/cloudturbo-kernel.XXXXXX")"
  fi
  chmod 0700 "$CREATED_WORK_DIR"
  WORK_DIR="$CREATED_WORK_DIR"
}

red() { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
yellow() { printf '\033[33m%s\033[0m\n' "$*"; }
blue() { printf '\033[36m%s\033[0m\n' "$*"; }

is_zh() { [[ "${LANGUAGE:-en}" == "zh" || "${LANGUAGE:-en}" == "zh-CN" ]]; }
msg() { if is_zh; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
info() { blue "$(msg "$1" "$2")" >&2; }
ok() { green "$(msg "$1" "$2")" >&2; }
warn() { yellow "$(msg "$1" "$2")" >&2; }
fail() { red "$(msg "$1" "$2")" >&2; }

clear_interactive() {
  if [[ -t 1 && -n "${TERM:-}" && "${TERM:-}" != "dumb" ]] && command -v clear >/dev/null 2>&1; then
    clear 2>/dev/null || true
  fi
}

header() {
  printf 'CloudTurbo Kernel installer v%s (%s)\n' "$SCRIPT_VERSION" "$SCRIPT_RELEASE_DATE" >&2
  if is_zh; then
    printf 'CloudTurbo Kernel 安装器 v%s（发布于 %s）\n' "$SCRIPT_VERSION" "$SCRIPT_RELEASE_DATE" >&2
  fi
}

is_piped_script() {
  local src="${BASH_SOURCE[0]:-}"
  [[ -z "$src" || "$src" == "main" || "$src" == "/dev/stdin" ]]
}

has_tty_input() {
  if [[ -t 0 ]]; then
    return 0
  fi
  if is_piped_script && [[ -r /dev/tty ]] && (: </dev/tty) 2>/dev/null; then
    return 0
  fi
  return 1
}

require_interactive_tty() {
  if has_tty_input; then
    return 0
  fi
  fail "Interactive terminal (TTY) is required for this prompt." "此交互操作需要终端（TTY）。"
  warn "Use: bash <(curl -fsSL ${FORGEJO_BASE_URL}/${FORGEJO_OWNER}/${FORGEJO_REPO}/raw/branch/main/install.sh) or run a direct subcommand (e.g. status, bbr, bbrplus, grub, self-update)." "请改用：bash <(curl -fsSL ${FORGEJO_BASE_URL}/${FORGEJO_OWNER}/${FORGEJO_REPO}/raw/branch/main/install.sh) 或直接运行子命令（如 status、bbr、bbrplus、grub、self-update）。"
  exit 1
}

read_tty_line() {
  local prompt="$1"
  REPLY=""
  printf '%s' "$prompt" >&2
  if [[ -t 0 ]]; then
    if ! read -r REPLY; then
      printf '\n' >&2
      return 1
    fi
  elif is_piped_script && [[ -r /dev/tty ]] && (: </dev/tty) 2>/dev/null; then
    if ! read -r REPLY </dev/tty; then
      printf '\n' >&2
      return 1
    fi
  else
    if ! read -r REPLY; then
      printf '\n' >&2
      return 1
    fi
  fi
  return 0
}

pause_prompt() {
  has_tty_input || return 0
  read_tty_line "$(msg 'Press Enter to continue...' '按 Enter 继续...')" || true
}

print_usage() {
  cat <<EOF
CloudTurbo Kernel installer v${SCRIPT_VERSION} (${SCRIPT_RELEASE_DATE})
Usage: $0 [menu|install|tune|bbr|bbrplus|bbr2|brutal|cubic|status|grub|self-update|--help|--version]

Examples:
  bash $0 install
  CLOUDTURBO_LANG=zh bash $0 tune
  sudo $0 bbrplus
  sudo $0 bbr2
  sudo $0 bbr
  sudo $0 status
  sudo $0 grub
  sudo $0 self-update
EOF
}

choose_language() {
  case "${LANGUAGE:-}" in
    en|zh|zh-CN) return 0 ;;
  esac
  if ! has_tty_input; then
    LANGUAGE="en"
    return 0
  fi
  clear_interactive
  printf 'CloudTurbo Kernel installer v%s (%s)\n\n' "$SCRIPT_VERSION" "$SCRIPT_RELEASE_DATE" >&2
  printf 'Select language / 选择语言\n  1) English\n  2) 简体中文\n' >&2
  local choice=""
  if read_tty_line 'Choice / 请选择 [1]: '; then
    choice="$REPLY"
  fi
  case "${choice:-1}" in
    2|zh|ZH|cn|CN|中文) LANGUAGE="zh" ;;
    *) LANGUAGE="en" ;;
  esac
}

need_root() {
  if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    fail "This command must be run as root. Try: sudo bash install.sh" "此命令必须以 root 身份运行。请尝试：sudo bash install.sh"
    exit 1
  fi
}

is_debian_like() {
  [[ -r /etc/os-release ]] || return 1
  awk '
    function unquote(v) {
      sub(/\r$/, "", v)
      if (v ~ /^".*"$/ || v ~ /^'\''.*'\''$/) {
        v = substr(v, 2, length(v) - 2)
      }
      return tolower(v)
    }
    /^[[:space:]]*ID=/ {
      val = $0
      sub(/^[[:space:]]*ID=/, "", val)
      id = unquote(val)
    }
    /^[[:space:]]*ID_LIKE=/ {
      val = $0
      sub(/^[[:space:]]*ID_LIKE=/, "", val)
      id_like = unquote(val)
    }
    END {
      if (id == "debian" || id == "ubuntu") exit 0
      padded = " " id_like " "
      if (index(padded, " debian ") > 0 || index(padded, " ubuntu ") > 0) exit 0
      exit 1
    }
  ' /etc/os-release
}

ensure_runtime_packages() {
  need_root
  if ! is_debian_like; then
    fail "CloudTurbo installer currently supports Debian/Ubuntu-like systems only." "CloudTurbo 安装脚本目前仅支持 Debian/Ubuntu 系系统。"
    exit 1
  fi
  local packages=(ca-certificates curl python3 procps kmod)
  local missing=()
  local pkg pkg_status
  for pkg in "${packages[@]}"; do
    pkg_status="$(dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null || true)"
    if [[ "$pkg_status" != "install ok installed" ]]; then
      missing+=("$pkg")
    fi
  done
  if [[ ${#missing[@]} -eq 0 ]]; then
    ok "Required runtime packages are already installed." "所需运行依赖已安装。"
    return 0
  fi
  warn "Installing missing runtime packages: ${missing[*]}" "正在安装缺失依赖：${missing[*]}"
  apt-get update
  apt-get install -y "${missing[@]}"
}

arch_deb() {
  local arch=""
  if command -v dpkg >/dev/null 2>&1; then
    arch="$(dpkg --print-architecture 2>/dev/null || true)"
  fi
  if [[ -z "$arch" ]]; then
    arch="$(uname -m)"
  fi
  case "$arch" in
    amd64|x86_64) printf '%s\n' "amd64" ;;
    arm64|aarch64) printf '%s\n' "arm64" ;;
    *) fail "Unsupported architecture: ${arch}" "不支持的架构：${arch}"; exit 1 ;;
  esac
}

ask_yes_no() {
  local en="$1"
  local zh="$2"
  local default="${3:-N}"
  local do_clear="${4:-0}"
  local answer suffix
  if ! has_tty_input; then
    warn "Non-interactive input detected; defaulting to No for: $(msg "$en" "$zh")" "检测到非交互输入，默认选择否：$(msg "$en" "$zh")"
    return 1
  fi
  if [[ "$do_clear" == "1" ]]; then
    clear_interactive
    header
    printf '\n' >&2
  fi
  suffix="[y/N]"
  if [[ "$default" == "Y" || "$default" == "y" ]]; then
    suffix="[Y/n]"
  fi
  while true; do
    if ! read_tty_line "$(msg "$en" "$zh") ${suffix} "; then
      return 1
    fi
    answer="${REPLY:-$default}"
    case "${answer,,}" in
      y|yes) return 0 ;;
      n|no) return 1 ;;
      *) warn "Please answer yes or no (y/n)." "请输入 y 或 n（yes/no）。" ;;
    esac
  done
}

validate_mirror_prefix() {
  local prefix="$1"
  [[ "$prefix" =~ ^https://[^[:space:]/]+(/[^[:space:]]*)?$ ]]
}

warn_github_mirror_trust() {
  warn "Notice: Using third-party GitHub mirror (${MIRROR_PREFIX}). Release metadata, checksums, and packages/scripts all traverse this proxy; checksums only detect transfer corruption, not a compromised mirror." "提示：当前使用第三方 GitHub 镜像代理（${MIRROR_PREFIX}）。Release 元数据、校验清单和安装包/脚本都会经过该代理；校验值仅能检测传输损坏，无法防范被篡改的镜像代理。"
}

normalize_git_source() {
  local source="${1:-}"
  source="${source,,}"
  case "$source" in
    "") return 1 ;;
    1|forgejo|gitlaoker|git-laoker|git.laoker.cc|laoker|self-hosted|selfhosted) printf '%s\n' "forgejo" ;;
    2|github|gh) printf '%s\n' "github" ;;
    3|github-mirror|github_proxy|github-proxy|gh-mirror|gh_proxy|gh-proxy|mirror) printf '%s\n' "github-mirror" ;;
    *) return 1 ;;
  esac
}

apply_git_source() {
  local source="$1"
  case "$source" in
    forgejo)
      GIT_SOURCE="forgejo"
      GIT_SOURCE_LABEL="git.laoker.cc"
      API_BASE="${FORGEJO_BASE_URL}/api/v1/repos/${FORGEJO_OWNER}/${FORGEJO_REPO}"
      RAW_INSTALL_URL="${FORGEJO_BASE_URL}/${FORGEJO_OWNER}/${FORGEJO_REPO}/raw/branch/main/install.sh"
      MIRROR_PREFIX=""
      ;;
    github)
      GIT_SOURCE="github"
      GIT_SOURCE_LABEL="GitHub"
      API_BASE="https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPO}"
      RAW_INSTALL_URL="https://raw.githubusercontent.com/${GITHUB_OWNER}/${GITHUB_REPO}/main/install.sh"
      MIRROR_PREFIX=""
      ;;
    github-mirror)
      local candidate_prefix="${MIRROR_PREFIX:-${DEFAULT_CUSTOM_MIRROR_PREFIX:-$DEFAULT_MIRROR_PREFIX}}"
      if ! validate_mirror_prefix "$candidate_prefix"; then
        fail "Invalid GitHub mirror prefix: ${candidate_prefix}. Must start with https:// and contain no spaces." "GitHub 镜像前缀无效：${candidate_prefix}。必须以 https:// 开头且不能包含空格。"
        exit 1
      fi
      GIT_SOURCE="github-mirror"
      GIT_SOURCE_LABEL="GitHub mirror"
      API_BASE="https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPO}"
      RAW_INSTALL_URL="https://raw.githubusercontent.com/${GITHUB_OWNER}/${GITHUB_REPO}/main/install.sh"
      MIRROR_PREFIX="${candidate_prefix%/}/"
      ;;
    *)
      fail "Unsupported Git source: ${source}" "不支持的 Git 源：${source}"
      exit 1
      ;;
  esac
}

choose_git_source() {
  if [[ -n "${API_BASE:-}" && -n "${RAW_INSTALL_URL:-}" ]]; then
    return 0
  fi

  local normalized="" choice=""
  if normalized="$(normalize_git_source "${GIT_SOURCE:-}")"; then
    apply_git_source "$normalized"
    if [[ "$GIT_SOURCE" == "github-mirror" ]]; then
      warn_github_mirror_trust
    fi
    return 0
  elif [[ -n "${GIT_SOURCE:-}" ]]; then
    fail "Invalid CLOUDTURBO_SOURCE: ${GIT_SOURCE}. Use forgejo, github, or github-mirror." "CLOUDTURBO_SOURCE 无效：${GIT_SOURCE}。请使用 forgejo、github 或 github-mirror。"
    exit 1
  fi

  if ! has_tty_input; then
    apply_git_source "forgejo"
    return 0
  fi

  clear_interactive
  header
  printf '\n' >&2
  if is_zh; then
    cat >&2 <<'EOF'
请选择下载/更新源
  1) git.laoker.cc 自建源（推荐）
  2) GitHub 原站
  3) GitHub 镜像站
EOF
  else
    cat >&2 <<'EOF'
Select download/update source
  1) git.laoker.cc self-hosted source (Recommended)
  2) GitHub
  3) GitHub mirror/proxy
EOF
  fi
  if read_tty_line "$(msg 'Choice [1]' '选择 [1]'): "; then
    choice="$REPLY"
  else
    warn "Input closed (EOF); defaulting to git.laoker.cc." "输入已关闭（EOF），默认使用 git.laoker.cc。"
    choice="1"
  fi
  choice="${choice:-1}"
  if ! normalized="$(normalize_git_source "$choice")"; then
    warn "Invalid selection, using git.laoker.cc." "选择无效，使用 git.laoker.cc。"
    normalized="forgejo"
  fi

  if [[ "$normalized" == "github-mirror" ]]; then
    local default_prefix input_prefix=""
    default_prefix="${MIRROR_PREFIX:-${DEFAULT_CUSTOM_MIRROR_PREFIX:-$DEFAULT_MIRROR_PREFIX}}"
    if ! validate_mirror_prefix "$default_prefix"; then
      warn "Configured mirror prefix '${default_prefix}' is invalid; falling back to ${DEFAULT_MIRROR_PREFIX}." "配置的镜像前缀 '${default_prefix}' 无效，回退到 ${DEFAULT_MIRROR_PREFIX}。"
      default_prefix="$DEFAULT_MIRROR_PREFIX"
    fi
    while true; do
      if ! read_tty_line "$(msg 'Mirror prefix' '镜像前缀') [${default_prefix}] "; then
        input_prefix="$default_prefix"
        break
      fi
      input_prefix="${REPLY:-$default_prefix}"
      if validate_mirror_prefix "$input_prefix"; then
        break
      fi
      fail "Invalid mirror prefix: must be a valid https:// URL without spaces." "镜像前缀无效：必须是有效的 https:// URL 且不能包含空格。"
    done
    MIRROR_PREFIX="${input_prefix%/}/"
    DEFAULT_CUSTOM_MIRROR_PREFIX="$MIRROR_PREFIX"
    apply_git_source "github-mirror"
    warn "GitHub mirror enabled: ${MIRROR_PREFIX}<original-url>" "已启用 GitHub 镜像：${MIRROR_PREFIX}<原始URL>"
    warn "Example: ${MIRROR_PREFIX}${RAW_INSTALL_URL}" "示例：${MIRROR_PREFIX}${RAW_INSTALL_URL}"
    warn_github_mirror_trust
    pause_prompt
  else
    apply_git_source "$normalized"
    ok "Selected source: ${GIT_SOURCE_LABEL}" "已选择源：${GIT_SOURCE_LABEL}"
  fi
}

switch_git_source() {
  require_interactive_tty
  local prev_mirror="${MIRROR_PREFIX:-$DEFAULT_CUSTOM_MIRROR_PREFIX}"
  GIT_SOURCE=""
  GIT_SOURCE_LABEL=""
  API_BASE=""
  RAW_INSTALL_URL=""
  MIRROR_PREFIX="$prev_mirror"
  choose_git_source
}

source_url() {
  local url="$1"
  if [[ "${GIT_SOURCE:-}" == "github-mirror" && -n "${MIRROR_PREFIX:-}" ]]; then
    printf '%s%s\n' "$MIRROR_PREFIX" "$url"
  else
    printf '%s\n' "$url"
  fi
}

curl_json() {
  local url="$1"
  local final_url
  choose_git_source
  final_url="$(source_url "$url")"
  curl -fsSL \
    --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 60 \
    --retry 5 --retry-delay 2 \
    -H "Accept: application/json" \
    -- "$final_url"
}

list_releases() {
  local deb_arch="$1"
  local raw_json
  choose_git_source
  raw_json="$(curl_json "${API_BASE}/releases?per_page=100&limit=100")"
  python3 -c '
import json, re, sys

arch = sys.argv[1]
name_re = re.compile(r"^[A-Za-z0-9._+~-]+$")
tag_re = re.compile(r"^[A-Za-z0-9._-]+$")
url_re = re.compile(r"^https://[^\s\x00-\x1f\x7f]+$")

def valid_asset_name(name):
    return (
        isinstance(name, str)
        and bool(name_re.fullmatch(name))
        and not name.startswith((".", "-", "~"))
        and ".." not in name
    )

def valid_tag(tag):
    return (
        isinstance(tag, str)
        and bool(tag_re.fullmatch(tag))
        and not tag.startswith((".", "-"))
        and ".." not in tag
    )

def valid_https_url(url):
    return isinstance(url, str) and bool(url_re.fullmatch(url))

def clean_field(value):
    if not isinstance(value, str):
        return ""
    return re.sub(r"[\x00-\x1f\x7f\t\r\n]+", " ", value).strip()

try:
    releases = json.load(sys.stdin)
except Exception as exc:
    print(f"Failed to parse releases JSON: {exc}", file=sys.stderr)
    sys.exit(2)

if not isinstance(releases, list):
    if isinstance(releases, dict) and releases.get("message"):
        err_msg = clean_field(str(releases.get("message")))
        print(f"API error: {err_msg}", file=sys.stderr)
    else:
        print("Unexpected releases JSON format (expected list).", file=sys.stderr)
    sys.exit(2)

rows = []
for rel in releases:
    if not isinstance(rel, dict):
        continue
    if rel.get("draft") or rel.get("prerelease"):
        continue
    tag = rel.get("tag_name") or ""
    if not valid_tag(tag):
        continue
    assets = rel.get("assets") or []
    if not isinstance(assets, list):
        continue
    arch_debs = []
    has_kernel_image = False
    for asset in assets:
        if not isinstance(asset, dict):
            continue
        name = asset.get("name") or ""
        url = asset.get("browser_download_url") or ""
        if not valid_asset_name(name) or not valid_https_url(url):
            continue
        if not name.endswith(".deb"):
            continue
        if name.endswith(f"_{arch}.deb") or name.endswith("_all.deb"):
            arch_debs.append(name)
            if name.startswith("linux-image-") and "-dbg_" not in name and name.endswith(f"_{arch}.deb"):
                has_kernel_image = True
    if not has_kernel_image or not arch_debs:
        continue
    published = clean_field(rel.get("published_at") or rel.get("created_at") or "")
    rows.append((tag, published, len(arch_debs)))

if not rows:
    sys.exit(4)

for i, (tag, published, count) in enumerate(rows, 1):
    print(f"{i}\t{tag}\t{published}\t{count}")
' "$deb_arch" <<< "$raw_json"
}

select_release() {
  local deb_arch="$1"
  local release_table="" rc=0 choice=""
  choose_git_source
  require_interactive_tty
  set +e
  release_table="$(list_releases "$deb_arch")"
  rc=$?
  set -e
  if [[ $rc -ne 0 || -z "$release_table" ]]; then
    fail "No compiled CloudTurbo Kernel release assets were found for ${deb_arch} from ${GIT_SOURCE_LABEL:-selected source}." "没有从 ${GIT_SOURCE_LABEL:-所选源} 找到适用于 ${deb_arch} 的已编译 CloudTurbo Kernel 版本。"
    warn "Build one first from Actions: Build Kernel -> build_debs=true -> publish_release=true." "请先在 Actions 中构建：Build Kernel -> build_debs=true -> publish_release=true。"
    exit 1
  fi

  clear_interactive
  header
  printf '\n' >&2
  info "Available CloudTurbo Kernel releases for ${deb_arch} from ${GIT_SOURCE_LABEL}:" "来自 ${GIT_SOURCE_LABEL}、适用于 ${deb_arch} 的 CloudTurbo Kernel 已编译版本："
  local tags=()
  local idx tag pub count
  while IFS=$'\t' read -r idx tag pub count; do
    [[ -n "$tag" ]] || continue
    tags+=("$tag")
    printf '  %2s) %-44s %s assets  %s\n' "$idx" "$tag" "$count" "$pub" >&2
  done <<< "$release_table"

  if [[ ${#tags[@]} -eq 0 ]]; then
    fail "No selectable CloudTurbo Kernel releases were found." "未找到可选择的 CloudTurbo Kernel 版本。"
    exit 1
  fi

  while true; do
    if ! read_tty_line "$(msg 'Select a release number' '请选择版本编号'): "; then
      fail "Release selection aborted (EOF)." "版本选择已中止（EOF）。"
      exit 1
    fi
    choice="$REPLY"
    if [[ "$choice" =~ ^[1-9][0-9]*$ ]] && (( 10#$choice >= 1 && 10#$choice <= ${#tags[@]} )); then
      printf '%s\n' "${tags[$((10#$choice - 1))]}"
      return 0
    fi
    warn "Invalid selection." "选择无效。"
  done
}

download_release_assets() {
  local tag="$1"
  local deb_arch="$2"
  init_work_dir
  choose_git_source
  info "Fetching release metadata from ${GIT_SOURCE_LABEL}: ${tag}" "正在从 ${GIT_SOURCE_LABEL} 获取版本元数据：${tag}"
  curl_json "${API_BASE}/releases/tags/${tag}" > "${WORK_DIR}/release.json"
  python3 -c '
import json, re, sys

arch = sys.argv[1]
name_re = re.compile(r"^[A-Za-z0-9._+~-]+$")
url_re = re.compile(r"^https://[^\s\x00-\x1f\x7f]+$")

def valid_asset_name(name):
    return (
        isinstance(name, str)
        and bool(name_re.fullmatch(name))
        and not name.startswith((".", "-", "~"))
        and ".." not in name
    )

def valid_https_url(url):
    return isinstance(url, str) and bool(url_re.fullmatch(url))

try:
    rel = json.load(sys.stdin)
except Exception as exc:
    print(f"Failed to parse release metadata JSON: {exc}", file=sys.stderr)
    sys.exit(2)

if not isinstance(rel, dict):
    print("Unexpected release metadata JSON format (expected object).", file=sys.stderr)
    sys.exit(2)

if "assets" not in rel and rel.get("message"):
    err_msg = re.sub(r"[\x00-\x1f\x7f\t\r\n]+", " ", str(rel.get("message"))).strip()
    print(f"API error: {err_msg}", file=sys.stderr)
    sys.exit(2)

assets = rel.get("assets") or []
if not isinstance(assets, list):
    print("Unexpected release assets format (expected list).", file=sys.stderr)
    sys.exit(2)

checksum_names = {
    f"MD5SUMS-{arch}.txt",
    f"SHA1SUMS-{arch}.txt",
    f"SHA256SUMS-{arch}.txt",
    f"SHA512SUMS-{arch}.txt",
}

selected = []
seen_names = set()
has_kernel_image = False

for asset in assets:
    if not isinstance(asset, dict):
        continue
    raw_name = asset.get("name")
    if raw_name is None or raw_name == "":
        continue
    if not isinstance(raw_name, str):
        print("Rejected release asset with non-string name.", file=sys.stderr)
        sys.exit(3)

    if any(ch in raw_name for ch in ("/", "\\", "\t", "\r", "\n")) or ".." in raw_name or any(ord(ch) < 32 or ord(ch) == 127 for ch in raw_name):
        print(f"Rejected unsafe asset name: {raw_name!r}", file=sys.stderr)
        sys.exit(3)

    is_checksum = raw_name in checksum_names
    is_deb = raw_name.endswith(".deb")
    if not is_checksum and not is_deb:
        continue

    if not valid_asset_name(raw_name):
        print(f"Rejected invalid asset name: {raw_name!r}", file=sys.stderr)
        sys.exit(3)

    if is_deb and not (raw_name.endswith(f"_{arch}.deb") or raw_name.endswith("_all.deb")):
        continue

    raw_url = asset.get("browser_download_url") or ""
    if not valid_https_url(raw_url):
        print(f"Rejected unsafe download URL for {raw_name}: {raw_url!r}", file=sys.stderr)
        sys.exit(3)

    if raw_name in seen_names:
        print(f"Rejected duplicate asset name: {raw_name}", file=sys.stderr)
        sys.exit(3)
    seen_names.add(raw_name)

    if is_deb and raw_name.startswith("linux-image-") and "-dbg_" not in raw_name and raw_name.endswith(f"_{arch}.deb"):
        has_kernel_image = True

    selected.append((raw_name, raw_url))

if not has_kernel_image:
    print(f"Release has no linux-image-*_{arch}.deb asset.", file=sys.stderr)
    sys.exit(4)

for name, url in selected:
    print(f"{name}\t{url}")
' "$deb_arch" < "${WORK_DIR}/release.json" > "${WORK_DIR}/assets.tsv"

  if ! awk -F '\t' -v arch="$deb_arch" '$1 ~ /^linux-image-/ && $1 !~ /-dbg_/ && $1 ~ ("_" arch "\\.deb$") {found=1} END {exit found ? 0 : 1}' "${WORK_DIR}/assets.tsv"; then
    fail "Release ${tag} has no linux-image-*_${deb_arch}.deb asset." "版本 ${tag} 没有适用于 ${deb_arch} 的 linux-image-* .deb 内核包。"
    exit 1
  fi

  info "Downloading packages into ${WORK_DIR}:" "正在下载软件包到 ${WORK_DIR}："
  local name url final_url
  while IFS=$'\t' read -r name url; do
    [[ -n "$name" && -n "$url" ]] || continue
    if [[ ! "$name" =~ ^[A-Za-z0-9_+][A-Za-z0-9._+~-]*$ || "$name" == *".."* ]]; then
      fail "Refusing unsafe asset filename: ${name}" "拒绝不安全的资源文件名：${name}"
      exit 1
    fi
    if [[ ! "$url" =~ ^https://[^[:space:]]+$ ]]; then
      fail "Refusing unsafe download URL for ${name}" "拒绝不安全的下载链接：${name}"
      exit 1
    fi
    final_url="$(source_url "$url")"
    if [[ ! "$final_url" =~ ^https://[^[:space:]]+$ ]]; then
      fail "Refusing unsafe resolved download URL for ${name}" "拒绝不安全的解析后下载链接：${name}"
      exit 1
    fi
    printf '  - %s\n' "$name" >&2
    curl -fL \
      --proto '=https' --proto-redir '=https' \
      --connect-timeout 15 --max-time 600 \
      --retry 5 --retry-delay 2 \
      -o "${WORK_DIR}/${name}" -- "$final_url"
  done < "${WORK_DIR}/assets.tsv"
}

validate_checksum_manifests() {
  local work_dir="$1"
  local deb_arch="$2"
  python3 -c '
import os, re, sys

work_dir, arch = sys.argv[1], sys.argv[2]
name_re = re.compile(r"^[A-Za-z0-9._+~-]+$")

def valid_basename(name):
    return (
        isinstance(name, str)
        and bool(name_re.fullmatch(name))
        and not name.startswith((".", "-", "~"))
        and ".." not in name
        and "/" not in name
        and "\\" not in name
    )

downloaded_debs = {
    entry for entry in os.listdir(work_dir)
    if entry.endswith(".deb") and os.path.isfile(os.path.join(work_dir, entry))
}
if not downloaded_debs:
    print("No downloaded .deb files found for manifest validation.", file=sys.stderr)
    sys.exit(2)

manifests = [
    (f"MD5SUMS-{arch}.txt", 32),
    (f"SHA1SUMS-{arch}.txt", 40),
    (f"SHA256SUMS-{arch}.txt", 64),
    (f"SHA512SUMS-{arch}.txt", 128),
]

coverage_error = False
for manifest_name, hex_len in manifests:
    path = os.path.join(work_dir, manifest_name)
    try:
        with open(path, "r", encoding="utf-8", errors="strict") as fh:
            raw_lines = fh.read().splitlines()
    except Exception as exc:
        print(f"Failed to read checksum manifest {manifest_name}: {exc}", file=sys.stderr)
        sys.exit(2)

    if not raw_lines:
        print(f"Empty checksum manifest: {manifest_name}", file=sys.stderr)
        sys.exit(2)

    line_re = re.compile(rf"^([0-9a-fA-F]{{{hex_len}}}) [ *](.+)$")
    manifest_files = set()
    for lineno, line in enumerate(raw_lines, 1):
        if "\r" in line or any(ord(ch) < 32 or ord(ch) == 127 for ch in line):
            print(f"Unsafe control character in {manifest_name}:{lineno}", file=sys.stderr)
            sys.exit(3)
        match = line_re.fullmatch(line)
        if not match:
            print(f"Malformed checksum line in {manifest_name}:{lineno}", file=sys.stderr)
            coverage_error = True
            continue
        fname = match.group(2)
        if not valid_basename(fname):
            print(f"Unsafe filename entry in {manifest_name}:{lineno}: {fname!r}", file=sys.stderr)
            sys.exit(3)
        if fname in manifest_files:
            print(f"Duplicate filename entry in {manifest_name}:{lineno}: {fname}", file=sys.stderr)
            coverage_error = True
            continue
        manifest_files.add(fname)

    missing = sorted(downloaded_debs - manifest_files)
    extra = sorted(manifest_files - downloaded_debs)
    if missing:
        missing_list = ", ".join(missing)
        print(f"Unverified .deb file(s) missing from {manifest_name}: {missing_list}", file=sys.stderr)
        coverage_error = True
    if extra:
        extra_list = ", ".join(extra)
        print(f"Manifest {manifest_name} lists undownloaded file(s): {extra_list}", file=sys.stderr)
        coverage_error = True

if coverage_error:
    sys.exit(2)
' "$work_dir" "$deb_arch"
}

verify_downloaded_assets() {
  local deb_arch="$1"
  local file failed=0 manifest_rc=0
  local nullglob_was_set=0
  shopt -q nullglob && nullglob_was_set=1
  shopt -s nullglob
  local debs=( "$WORK_DIR"/*.deb )
  if [[ "$nullglob_was_set" -eq 0 ]]; then
    shopt -u nullglob
  fi

  if [[ ${#debs[@]} -eq 0 ]]; then
    fail "No downloaded .deb packages found." "没有找到已下载的 .deb 内核包。"
    exit 1
  fi
  for file in "MD5SUMS-${deb_arch}.txt" "SHA1SUMS-${deb_arch}.txt" "SHA256SUMS-${deb_arch}.txt" "SHA512SUMS-${deb_arch}.txt"; do
    if [[ ! -s "$WORK_DIR/$file" ]]; then
      fail "Missing checksum manifest: ${file}" "缺少校验清单：${file}"
      warn "Please choose a newer CloudTurbo release or rebuild it with checksum publishing enabled." "请选择更新的 CloudTurbo 版本，或重新构建并启用校验值发布。"
      exit 1
    fi
  done

  if [[ "${GIT_SOURCE:-}" == "github-mirror" ]]; then
    warn_github_mirror_trust
  fi

  info "Validating checksum manifests and 1-to-1 package coverage..." "正在检查校验清单格式及软件包 1 对 1 覆盖..."
  set +e
  validate_checksum_manifests "$WORK_DIR" "$deb_arch"
  manifest_rc=$?
  set -e
  if [[ "$manifest_rc" -eq 3 ]]; then
    fail "Security violation: checksum manifest contains unsafe paths or control characters. Aborting." "安全错误：校验清单包含不安全路径或控制字符，已强制中止。"
    exit 1
  elif [[ "$manifest_rc" -ne 0 ]]; then
    failed=1
  fi

  info "Verifying downloaded package checksums..." "正在校验已下载内核包的完整性..."
  if ! (cd "$WORK_DIR" && md5sum -c --strict "MD5SUMS-${deb_arch}.txt") >&2; then
    failed=1
  fi
  if ! (cd "$WORK_DIR" && sha1sum -c --strict "SHA1SUMS-${deb_arch}.txt") >&2; then
    failed=1
  fi
  if ! (cd "$WORK_DIR" && sha256sum -c --strict "SHA256SUMS-${deb_arch}.txt") >&2; then
    failed=1
  fi
  if ! (cd "$WORK_DIR" && sha512sum -c --strict "SHA512SUMS-${deb_arch}.txt") >&2; then
    failed=1
  fi

  if [[ "$failed" == "1" ]]; then
    fail "Checksum verification failed. One or more downloaded kernel packages do not match the release manifests." "校验值验证失败：一个或多个已下载内核包与发布清单不一致。"
    warn "Possible causes: broken release assets, mirror/proxy corruption, interrupted download, or tampering." "可能原因：Release 资源错误、镜像/代理污染、下载中断或文件被篡改。"
    if [[ "${CLOUDTURBO_IGNORE_CHECKSUM:-0}" == "1" ]] || ask_yes_no "Ignore checksum failure and continue installing at your own risk?" "是否忽略校验失败并自担风险继续安装？" "N" "0"; then
      warn "Continuing despite checksum failure by user request." "已按用户选择忽略校验失败并继续。"
      return 0
    fi
    fail "Installation aborted because checksum verification failed." "已因校验失败中止安装。"
    exit 1
  fi
  ok "Checksum verification passed." "校验值验证通过。"
}

kernel_package_versions_from_debs() {
  local nullglob_was_set=0
  shopt -q nullglob && nullglob_was_set=1
  shopt -s nullglob
  local debs=( "$WORK_DIR"/*.deb )
  if [[ "$nullglob_was_set" -eq 0 ]]; then
    shopt -u nullglob
  fi
  local deb pkg
  for deb in "${debs[@]}"; do
    [[ -f "$deb" ]] || continue
    pkg="$(dpkg-deb -f "$deb" Package 2>/dev/null || true)"
    case "$pkg" in
      linux-image-*-dbg) continue ;;
      linux-image-*) printf '%s\n' "${pkg#linux-image-}" ;;
    esac
  done | sort -u
}

boot_kernel_versions_from_debs() {
  local nullglob_was_set=0
  shopt -q nullglob && nullglob_was_set=1
  shopt -s nullglob
  local debs=( "$WORK_DIR"/linux-image-*.deb )
  if [[ "$nullglob_was_set" -eq 0 ]]; then
    shopt -u nullglob
  fi
  local deb pkg versions
  versions="$(
    for deb in "${debs[@]}"; do
      [[ -f "$deb" ]] || continue
      pkg="$(dpkg-deb -f "$deb" Package 2>/dev/null || true)"
      case "$pkg" in
        linux-image-*-dbg) continue ;;
        linux-image-*) ;;
        *) continue ;;
      esac
      { dpkg-deb -c "$deb" 2>/dev/null || true; } \
        | awk '{print $6}' \
        | sed -n \
            -e 's#^\./boot/vmlinuz-##p' \
            -e 's#^\./lib/modules/\([^/][^/]*\)/.*#\1#p' \
            -e 's#^\./usr/lib/modules/\([^/][^/]*\)/.*#\1#p'
    done | sort -u
  )"
  if [[ -n "$versions" ]]; then
    printf '%s\n' "$versions"
  else
    kernel_package_versions_from_debs
  fi
}

install_downloaded_debs() {
  need_root
  local nullglob_was_set=0
  shopt -q nullglob && nullglob_was_set=1
  shopt -s nullglob
  local all_debs=( "$WORK_DIR"/*.deb )
  if [[ "$nullglob_was_set" -eq 0 ]]; then
    shopt -u nullglob
  fi
  if [[ ${#all_debs[@]} -eq 0 ]]; then
    fail "No downloaded .deb packages found to install." "没有找到可安装的已下载 .deb 内核包。"
    exit 1
  fi

  local install_debs=()
  local expected_image_pkgs=()
  local expected_image_vers=()
  local expected_other_pkgs=()
  local deb pkg pkg_ver
  for deb in "${all_debs[@]}"; do
    [[ -f "$deb" ]] || continue
    pkg="$(dpkg-deb -f "$deb" Package 2>/dev/null || true)"
    pkg_ver="$(dpkg-deb -f "$deb" Version 2>/dev/null || true)"
    case "$pkg" in
      linux-image-*-dbg)
        info "Skipping debug symbol package: $(basename "$deb")" "跳过调试符号包：$(basename "$deb")"
        ;;
      linux-image-*)
        install_debs+=("$deb")
        expected_image_pkgs+=("$pkg")
        expected_image_vers+=("$pkg_ver")
        ;;
      linux-headers-*)
        install_debs+=("$deb")
        expected_other_pkgs+=("$pkg")
        ;;
      linux-libc-dev)
        if [[ "${CLOUDTURBO_INSTALL_LIBC_DEV:-0}" == "1" ]]; then
          install_debs+=("$deb")
          expected_other_pkgs+=("$pkg")
        else
          info "Skipping linux-libc-dev to preserve system multi-arch headers (set CLOUDTURBO_INSTALL_LIBC_DEV=1 to install)." "已跳过 linux-libc-dev 以保护系统多架构头文件（如需安装请设置 CLOUDTURBO_INSTALL_LIBC_DEV=1）。"
        fi
        ;;
      *)
        info "Skipping non-kernel package: $(basename "$deb") (${pkg:-unknown})" "跳过非内核包：$(basename "$deb")（${pkg:-未知}）"
        ;;
    esac
  done

  if [[ ${#expected_image_pkgs[@]} -eq 0 ]]; then
    fail "No linux-image-* package found among downloaded .deb files." "已下载的 .deb 文件中未找到 linux-image-* 内核镜像包。"
    exit 1
  fi

  info "Installing downloaded kernel packages..." "正在安装已下载的内核包..."
  local dpkg_rc=0
  set +e
  dpkg -i "${install_debs[@]}"
  dpkg_rc=$?
  set -e
  if [[ "$dpkg_rc" -ne 0 ]]; then
    warn "dpkg exited with status ${dpkg_rc}; running apt-get -f install -y to resolve dependencies..." "dpkg 退出码为 ${dpkg_rc}，正在运行 apt-get -f install -y 修复依赖..."
    apt-get -f install -y
  fi

  local idx pkg_status installed_ver expected_ver install_failed=0
  for idx in "${!expected_image_pkgs[@]}"; do
    pkg="${expected_image_pkgs[$idx]}"
    expected_ver="${expected_image_vers[$idx]}"
    pkg_status="$(dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null || true)"
    installed_ver="$(dpkg-query -W -f='${Version}\n' "$pkg" 2>/dev/null || true)"
    if [[ "$pkg_status" != "install ok installed" ]]; then
      fail "Kernel image package is not installed: ${pkg} (status: ${pkg_status:-not installed})" "内核镜像包未成功安装：${pkg}（状态：${pkg_status:-未安装}）"
      install_failed=1
    elif [[ -n "$expected_ver" && "$installed_ver" != "$expected_ver" ]]; then
      fail "Kernel image package version mismatch for ${pkg}: expected ${expected_ver}, installed ${installed_ver:-none}" "内核镜像包 ${pkg} 版本不匹配：期望 ${expected_ver}，实际已安装 ${installed_ver:-无}"
      install_failed=1
    fi
  done
  for pkg in "${expected_other_pkgs[@]}"; do
    pkg_status="$(dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null || true)"
    if [[ "$pkg_status" != "install ok installed" ]]; then
      warn "Companion package is not fully installed: ${pkg} (status: ${pkg_status:-not installed})" "配套软件包未完全安装：${pkg}（状态：${pkg_status:-未安装}）"
    fi
  done
  if [[ "$install_failed" -ne 0 ]]; then
    fail "Kernel package installation failed verification. Aborting before any kernel cleanup." "内核包安装验证失败，已中止（不会清理旧内核）。"
    exit 1
  fi

  INSTALLED_BOOT_VERSIONS="$(boot_kernel_versions_from_debs)"
  INSTALLED_PACKAGE_VERSIONS="$(kernel_package_versions_from_debs)"
  if [[ -z "$INSTALLED_BOOT_VERSIONS" ]]; then
    fail "Could not infer installed boot kernel version from downloaded linux-image packages." "无法从已下载的 linux-image 包推断实际启动内核版本。"
    exit 1
  fi
  ok "Installed boot kernel version(s):" "已安装启动内核版本："
  printf '%s\n' "$INSTALLED_BOOT_VERSIONS" | sed 's/^/  - /' >&2
  if [[ -n "$INSTALLED_PACKAGE_VERSIONS" && "$INSTALLED_PACKAGE_VERSIONS" != "$INSTALLED_BOOT_VERSIONS" ]]; then
    info "Installed kernel package version(s):" "已安装内核包版本："
    printf '%s\n' "$INSTALLED_PACKAGE_VERSIONS" | sed 's/^/  - /' >&2
  fi
}

pkg_matches_kept_version() {
  local pkg="$1"
  local ver="$2"
  [[ -n "$ver" ]] || return 1
  case "$pkg" in
    "linux-image-${ver}"|\
    "linux-image-unsigned-${ver}"|\
    "linux-image-${ver}-dbg"|\
    "linux-headers-${ver}"|\
    "linux-modules-${ver}"|\
    "linux-modules-extra-${ver}")
      return 0
      ;;
  esac
  # Preserve Debian/Ubuntu base and -common headers for kept kernel versions
  # (e.g., 6.1.0-25-amd64 -> linux-headers-6.1.0-25-common; 6.8.0-45-generic -> linux-headers-6.8.0-45).
  if [[ "$ver" == *-* ]]; then
    local base1="${ver%-*}"
    if [[ -n "$base1" && "$base1" =~ ^[0-9] ]]; then
      case "$pkg" in
        "linux-headers-${base1}"|"linux-headers-${base1}-common"|"linux-headers-${base1}-common-"*)
          return 0
          ;;
      esac
      if [[ "$base1" == *-* && ! "$base1" =~ -[0-9]+$ ]]; then
        local base2="${base1%-*}"
        if [[ -n "$base2" && "$base2" =~ ^[0-9] ]]; then
          case "$pkg" in
            "linux-headers-${base2}"|"linux-headers-${base2}-common"|"linux-headers-${base2}-common-"*)
              return 0
              ;;
          esac
        fi
      fi
    fi
  fi
  return 1
}

purge_old_kernels() {
  need_root
  local keep_versions="$1"
  local current
  current="$(uname -r)"
  info "Current running kernel: ${current}" "当前运行内核：${current}"
  info "New kernel version(s) to keep:" "将保留的新内核版本："
  printf '%s\n' "$keep_versions" | sed 's/^/  - /' >&2

  local candidates=()
  mapfile -t candidates < <(
    dpkg-query -W -f='${Status}\t${Package}\n' 'linux-image-*' 'linux-headers-*' 'linux-modules-*' 'linux-modules-extra-*' 2>/dev/null \
      | awk -F '\t' '$1 ~ /(installed|config-files)$/ && $1 !~ /^hold / && $2 ~ /^linux-(image|headers|modules|modules-extra)-[0-9]/ {print $2}' || true
  )
  if [[ ${#candidates[@]} -eq 0 ]]; then
    ok "No old kernel packages to purge." "没有需要卸载的旧内核包。"
    return 0
  fi

  local purge=()
  local pkg ver keep
  for pkg in "${candidates[@]}"; do
    [[ -n "$pkg" ]] || continue
    keep=false
    if pkg_matches_kept_version "$pkg" "$current"; then
      keep=true
    else
      while IFS= read -r ver; do
        [[ -n "$ver" ]] || continue
        if pkg_matches_kept_version "$pkg" "$ver"; then
          keep=true
          break
        fi
      done <<< "$keep_versions"
    fi
    if [[ "$keep" == false ]]; then
      purge+=("$pkg")
    fi
  done

  if [[ ${#purge[@]} -eq 0 ]]; then
    ok "No old kernel packages to purge." "没有需要卸载的旧内核包。"
    return 0
  fi

  warn "Old kernel packages eligible to purge:" "以下旧内核软件包可卸载："
  printf '  - %s\n' "${purge[@]}" >&2
  if ! ask_yes_no "Purge the old kernel packages listed above? Current and newly installed kernels will be kept." "卸载上面列出的旧内核包吗？会保留当前运行内核和新安装内核。" "Y" "0"; then
    warn "Skipping old kernel purge." "已跳过旧内核卸载。"
    return 0
  fi
  apt-get purge -y "${purge[@]}"
}

check_grub_default_warning() {
  [[ -r /etc/default/grub ]] || return 0
  local grub_default
  grub_default="$(awk '
    /^[[:space:]]*GRUB_DEFAULT[[:space:]]*=/ {
      val = $0
      sub(/^[[:space:]]*GRUB_DEFAULT[[:space:]]*=[[:space:]]*/, "", val)
      if (val ~ /^"/) {
        sub(/^"/, "", val); sub(/".*$/, "", val)
      } else if (val ~ /^'\''/) {
        sub(/^'\''/, "", val); sub(/'\''.*$/, "", val)
      } else {
        sub(/[[:space:]]*(#.*)?$/, "", val)
      }
      last = val
    }
    END { print last }
  ' /etc/default/grub)"
  if [[ -n "$grub_default" && "$grub_default" != "0" ]]; then
    warn "/etc/default/grub sets GRUB_DEFAULT=${grub_default}. This may pin an older kernel instead of booting the new CloudTurbo kernel." "/etc/default/grub 设置了 GRUB_DEFAULT=${grub_default}，这可能导致重启后继续启动旧内核而非新安装的 CloudTurbo 内核。"
    warn "Check GRUB_DEFAULT or run grub-set-default before rebooting." "请在重启前检查 GRUB_DEFAULT 设置或运行 grub-set-default。"
  fi
}

update_bootloader() {
  need_root
  info "Updating bootloader configuration..." "正在更新引导配置..."
  if command -v update-grub >/dev/null 2>&1; then
    update-grub
    check_grub_default_warning
  elif command -v grub-mkconfig >/dev/null 2>&1; then
    grub-mkconfig -o /boot/grub/grub.cfg
    check_grub_default_warning
  elif command -v grub2-mkconfig >/dev/null 2>&1; then
    if [[ -d /boot/grub2 ]]; then
      grub2-mkconfig -o /boot/grub2/grub.cfg
    else
      grub2-mkconfig -o /boot/grub/grub.cfg
    fi
    check_grub_default_warning
  elif command -v u-boot-update >/dev/null 2>&1; then
    warn "GRUB not found; detected u-boot-update. Updating U-Boot/extlinux entries..." "未找到 GRUB，检测到 u-boot-update，正在更新 U-Boot/extlinux 引导项..."
    u-boot-update
    warn "Verify /boot/extlinux/extlinux.conf points to the new CloudTurbo kernel before rebooting." "请在重启前确认 /boot/extlinux/extlinux.conf 已指向新安装的 CloudTurbo 内核。"
  elif command -v bootctl >/dev/null 2>&1; then
    warn "GRUB not found; detected systemd-boot (bootctl). Verify boot entries with 'bootctl list' (or run kernel-install) before rebooting." "未找到 GRUB，检测到 systemd-boot（bootctl）。请在重启前使用 'bootctl list' 检查启动项（必要时运行 kernel-install）。"
  elif [[ -f /boot/extlinux/extlinux.conf ]] || command -v extlinux >/dev/null 2>&1; then
    warn "GRUB not found; detected extlinux. Please verify /boot/extlinux/extlinux.conf points to the new CloudTurbo kernel before rebooting." "未找到 GRUB，检测到 extlinux。请在重启前确认 /boot/extlinux/extlinux.conf 指向新的 CloudTurbo 内核。"
  else
    fail "No supported bootloader update command found (GRUB/u-boot-update/bootctl/extlinux). Please update bootloader manually." "未找到受支持的引导更新命令（GRUB/u-boot-update/bootctl/extlinux），请手动更新引导配置。"
    exit 1
  fi
}

check_installed_kernel() {
  local versions="$1"
  local has_missing=0
  local found_any=0
  local require_initrd=0
  local ver
  if command -v update-initramfs >/dev/null 2>&1 || command -v dracut >/dev/null 2>&1; then
    require_initrd=1
  fi
  while IFS= read -r ver; do
    [[ -z "$ver" ]] && continue
    found_any=1
    if [[ -f "/boot/vmlinuz-${ver}" ]]; then
      ok "Found /boot/vmlinuz-${ver}" "已找到 /boot/vmlinuz-${ver}"
    else
      fail "Missing /boot/vmlinuz-${ver}" "缺少 /boot/vmlinuz-${ver}"
      has_missing=1
    fi
    if [[ "$require_initrd" -eq 1 ]]; then
      if [[ -f "/boot/initrd.img-${ver}" ]]; then
        ok "Found /boot/initrd.img-${ver}" "已找到 /boot/initrd.img-${ver}"
      elif [[ -f "/boot/initramfs-${ver}.img" ]]; then
        ok "Found /boot/initramfs-${ver}.img" "已找到 /boot/initramfs-${ver}.img"
      else
        fail "Missing /boot/initrd.img-${ver} (initramfs was not generated)" "缺少 /boot/initrd.img-${ver}（未生成 initramfs）"
        has_missing=1
      fi
    fi
  done <<< "$versions"
  if [[ "$found_any" -eq 0 ]]; then
    fail "No expected kernel version was detected to verify under /boot." "未检测到可供 /boot 校验的目标内核版本。"
    return 1
  fi
  return "$has_missing"
}

reboot_prompt() {
  if ask_yes_no "Reboot now to start CloudTurbo Kernel?" "现在重启以进入 CloudTurbo Kernel 吗？" "Y" "0"; then
    cleanup_work_dir
    info "Rebooting..." "正在重启..."
    reboot
  else
    warn "Reboot skipped. Boot into the new kernel before enabling TCP features." "已跳过重启。启用 TCP 特性前请先启动进入新内核。"
  fi
}

install_kernel_flow() {
  need_root
  ensure_runtime_packages
  choose_git_source
  local deb_arch tag boot_versions package_versions keep_versions
  deb_arch="$(arch_deb)"
  tag="$(select_release "$deb_arch")"
  tag="$(printf '%s' "$tag" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  if [[ ! "$tag" =~ ^[A-Za-z0-9._-]+$ || "$tag" == .* || "$tag" == -* || "$tag" == *".."* ]]; then
    fail "Invalid release tag selected: ${tag}" "选择到的版本 tag 无效：${tag}"
    exit 1
  fi
  warn "Selected release: ${tag}" "已选择版本：${tag}"
  download_release_assets "$tag" "$deb_arch"
  verify_downloaded_assets "$deb_arch"
  install_downloaded_debs
  boot_versions="$INSTALLED_BOOT_VERSIONS"
  package_versions="$INSTALLED_PACKAGE_VERSIONS"
  if ! check_installed_kernel "$boot_versions"; then
    fail "Installed kernel files failed /boot verification. Aborting before purging any old kernels." "已安装内核未能通过 /boot 校验，已中止（不会清理任何旧内核）。"
    exit 1
  fi
  keep_versions="$(printf '%s\n%s\n' "$boot_versions" "$package_versions" | sed '/^$/d' | sort -u)"
  purge_old_kernels "$keep_versions"
  update_bootloader
  if ! check_installed_kernel "$boot_versions"; then
    fail "Kernel /boot verification failed after bootloader update." "引导更新后 /boot 内核校验失败。"
    exit 1
  fi
  cleanup_work_dir
  reboot_prompt
}

available_cc() { sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true; }

cc_is_available() {
  local cc_list="$1"
  local cc="$2"
  printf '%s\n' "$cc_list" | tr ' ' '\n' | grep -qx "$cc"
}

try_load_cc_modules() {
  command -v modprobe >/dev/null 2>&1 || return 0
  modprobe sch_fq 2>/dev/null || true
  modprobe tcp_bbrplus 2>/dev/null || true
  modprobe tcp_bbr2 2>/dev/null || true
  modprobe tcp_bbr 2>/dev/null || true
  modprobe brutal 2>/dev/null || true
  modprobe tcp_brutal 2>/dev/null || true
}

module_is_loaded_ko() {
  local mod="$1"
  [[ -r /proc/modules ]] && awk -v m="$mod" '$1 == m {found=1; exit} END {exit found ? 0 : 1}' /proc/modules
}

persist_tcp_modules() {
  local selected="$1"
  local mods=()
  local m
  if module_is_loaded_ko "sch_fq"; then
    mods+=("sch_fq")
  fi
  case "$selected" in
    bbr)
      if module_is_loaded_ko "tcp_bbr"; then
        mods+=("tcp_bbr")
      fi
      ;;
    bbr2)
      if module_is_loaded_ko "tcp_bbr2"; then
        mods+=("tcp_bbr2")
      fi
      ;;
    bbrplus)
      if module_is_loaded_ko "tcp_bbrplus"; then
        mods+=("tcp_bbrplus")
      fi
      ;;
    brutal)
      if module_is_loaded_ko "brutal"; then
        mods+=("brutal")
      elif module_is_loaded_ko "tcp_brutal"; then
        mods+=("tcp_brutal")
      fi
      ;;
  esac
  if [[ ${#mods[@]} -gt 0 ]]; then
    local tmp_mod="${WORK_DIR}/cloudturbo-tcp.modules"
    {
      printf '# CloudTurbo TCP kernel modules. Generated by CloudTurbo installer.\n'
      for m in "${mods[@]}"; do
        printf '%s\n' "$m"
      done
    } > "$tmp_mod"
    install -D -m 0644 "$tmp_mod" "$MODULES_LOAD_FILE"
    info "Persisted modular TCP kernel module(s) in ${MODULES_LOAD_FILE}: ${mods[*]}" "已在 ${MODULES_LOAD_FILE} 持久化内核模块：${mods[*]}"
  elif [[ -f "$MODULES_LOAD_FILE" ]]; then
    rm -f "$MODULES_LOAD_FILE"
  fi
}

report_conflicting_sysctl_files() {
  local nullglob_was_set=0
  shopt -q nullglob && nullglob_was_set=1
  shopt -s nullglob
  local sysctl_files=( /etc/sysctl.d/*.conf /run/sysctl.d/*.conf /usr/lib/sysctl.d/*.conf /etc/sysctl.conf )
  if [[ "$nullglob_was_set" -eq 0 ]]; then
    shopt -u nullglob
  fi
  local f matches line found=0
  for f in "${sysctl_files[@]}"; do
    [[ -f "$f" && "$f" != "$SYSCTL_FILE" ]] || continue
    matches="$(grep -nE '^[[:space:]]*(net\.ipv4\.tcp_congestion_control|net\.core\.default_qdisc)[[:space:]]*=' "$f" 2>/dev/null || true)"
    if [[ -n "$matches" ]]; then
      if [[ "$found" -eq 0 ]]; then
        warn "Conflicting sysctl entries found in:" "在以下文件中发现冲突的 sysctl 配置："
        found=1
      fi
      while IFS= read -r line; do
        printf '  - %s:%s\n' "$f" "$line" >&2
      done <<< "$matches"
    fi
  done
  if [[ "$found" -eq 0 ]]; then
    warn "Check for conflicting sysctl files that override ${SYSCTL_FILE}." "请检查是否有其他 sysctl 配置覆盖了 ${SYSCTL_FILE}。"
  fi
}

verify_tcp_strategy() {
  local selected="$1"
  local cc_list actual_cc actual_qdisc
  try_load_cc_modules
  cc_list="$(available_cc)"
  if ! cc_is_available "$cc_list" "$selected"; then
    fail "Selected congestion control is no longer available: ${selected}" "选中的拥塞控制当前不可用：${selected}"
    warn "Available congestion controls: ${cc_list:-unknown}" "当前可用拥塞控制：${cc_list:-unknown}"
    return 1
  fi

  info "Applying and verifying TCP strategy: ${selected} + fq" "正在应用并验证 TCP 策略：${selected} + fq"
  if ! sysctl --system; then
    warn "sysctl --system reported errors while loading system configuration." "sysctl --system 加载系统配置时报告错误。"
  fi
  actual_cc="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || true)"
  actual_qdisc="$(sysctl -n net.core.default_qdisc 2>/dev/null || true)"
  if [[ "$actual_cc" != "$selected" || "$actual_qdisc" != "fq" ]]; then
    fail "TCP strategy did not fully take effect." "TCP 策略未完全生效。"
    warn "Expected: tcp_congestion_control=${selected}, default_qdisc=fq" "期望值：tcp_congestion_control=${selected}, default_qdisc=fq"
    warn "Actual:   tcp_congestion_control=${actual_cc:-unknown}, default_qdisc=${actual_qdisc:-unknown}" "实际值：tcp_congestion_control=${actual_cc:-unknown}, default_qdisc=${actual_qdisc:-unknown}"
    report_conflicting_sysctl_files
    return 1
  fi
  ok "TCP strategy is active: ${selected} + fq" "TCP 策略已完全生效：${selected} + fq"
  sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc
}

enable_tcp_features() {
  need_root
  if ! command -v sysctl >/dev/null 2>&1; then
    fail "sysctl command not found. Please install procps first." "未找到 sysctl 命令，请先安装 procps。"
    exit 1
  fi
  local requested="${1:-}"
  header
  printf '\n' >&2
  try_load_cc_modules
  local cc_list choices=() cc selected num=""
  cc_list="$(available_cc)"
  info "Available congestion controls: ${cc_list:-unknown}" "可用拥塞控制算法：${cc_list:-unknown}"
  for cc in bbrplus bbr2 bbr brutal cubic; do
    if cc_is_available "$cc_list" "$cc"; then choices+=("$cc"); fi
  done
  if [[ ${#choices[@]} -eq 0 ]]; then
    fail "No supported congestion control found. Is the new kernel running?" "没有找到支持的拥塞控制算法。是否已经重启进入新内核？"
    exit 1
  fi

  if [[ -n "$requested" ]]; then
    case "$requested" in
      bbrplus|bbr2|bbr|brutal|cubic) ;;
      *) fail "Unsupported TCP strategy request: ${requested}" "不支持的 TCP 策略请求：${requested}"; exit 1 ;;
    esac
    if ! cc_is_available "$cc_list" "$requested"; then
      fail "Requested congestion control is not available: ${requested}" "请求的拥塞控制当前不可用：${requested}"
      warn "Available congestion controls: ${cc_list:-unknown}" "当前可用拥塞控制：${cc_list:-unknown}"
      exit 1
    fi
    selected="$requested"
    ok "Selected TCP strategy: ${selected}" "已选择 TCP 策略：${selected}"
  else
    require_interactive_tty
    info "Select TCP congestion control:" "请选择 TCP 拥塞控制算法："
    local i=1
    for cc in "${choices[@]}"; do
      case "$cc" in
        bbrplus) printf '  %d) %s (%s)\n' "$i" "$cc" "$(msg 'BBRPlus' 'BBRPlus')" >&2 ;;
        bbr2) printf '  %d) %s (%s)\n' "$i" "$cc" "$(msg 'BBRv2/BBR2 when provided by the running kernel' '当前内核提供的 BBRv2/BBR2')" >&2 ;;
        bbr) printf '  %d) %s (%s)\n' "$i" "$cc" "$(msg 'BBR/BBRv3 when provided as bbr by the running kernel' '当前内核以 bbr 暴露的 BBR/BBRv3')" >&2 ;;
        brutal) printf '  %d) %s (%s)\n' "$i" "$cc" "$(msg 'advanced; only use if your software supports TCP Brutal params' '高级选项；仅在应用支持 TCP Brutal 参数时使用')" >&2 ;;
        *) printf '  %d) %s\n' "$i" "$cc" >&2 ;;
      esac
      i=$((i + 1))
    done
    while true; do
      if ! read_tty_line "$(msg 'Choice [1]' '选择 [1]'): "; then
        fail "TCP strategy selection aborted (EOF)." "TCP 策略选择已中止（EOF）。"
        exit 1
      fi
      num="${REPLY:-1}"
      if [[ "$num" =~ ^[1-9][0-9]*$ ]] && (( 10#$num >= 1 && 10#$num <= ${#choices[@]} )); then
        selected="${choices[$((10#$num - 1))]}"
        break
      fi
      warn "Invalid selection." "选择无效。"
    done
  fi

  if [[ "$selected" == "brutal" ]]; then
    warn "TCP Brutal is usually application-selected, not a safe global default." "TCP Brutal 通常应由应用选择，不建议作为全局默认值。"
    if ! ask_yes_no "Set brutal as global default anyway?" "仍然将 brutal 设置为全局默认值吗？" "N" "0"; then
      warn "Skipped setting brutal as global default." "已跳过设置 brutal 为全局默认值。"
      return 0
    fi
  fi

  init_work_dir
  local tmp_sysctl="${WORK_DIR}/99-z-cloudturbo-tcp.conf"
  local had_sysctl=0 had_legacy=0 had_modules=0
  if [[ -f "$SYSCTL_FILE" ]]; then
    cp -p "$SYSCTL_FILE" "${WORK_DIR}/sysctl.bak"
    had_sysctl=1
  fi
  if [[ -f "$LEGACY_SYSCTL_FILE" ]]; then
    cp -p "$LEGACY_SYSCTL_FILE" "${WORK_DIR}/legacy-sysctl.bak"
    had_legacy=1
  fi
  if [[ -f "$MODULES_LOAD_FILE" ]]; then
    cp -p "$MODULES_LOAD_FILE" "${WORK_DIR}/modules-load.bak"
    had_modules=1
  fi

  cat > "$tmp_sysctl" <<EOF
# CloudTurbo TCP and kernel runtime tuning. Generated by CloudTurbo installer.
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = ${selected}
net.ipv4.tcp_fastopen = 2
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_tw_reuse = 2
net.ipv4.tcp_fin_timeout = 30
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_keepalive_intvl = 30
net.ipv4.tcp_keepalive_probes = 5
net.core.somaxconn = 16384
net.core.netdev_max_backlog = 16384
kernel.panic = 10
kernel.panic_on_oops = 1
EOF

  install -D -m 0644 "$tmp_sysctl" "$SYSCTL_FILE"
  if [[ -f "$LEGACY_SYSCTL_FILE" ]]; then
    rm -f "$LEGACY_SYSCTL_FILE"
  fi
  persist_tcp_modules "$selected"

  if ! verify_tcp_strategy "$selected"; then
    warn "Rolling back sysctl and module configuration due to verification failure..." "校验失败，正在回滚 sysctl 和模块配置..."
    if [[ "$had_sysctl" -eq 1 ]]; then
      install -D -m 0644 "${WORK_DIR}/sysctl.bak" "$SYSCTL_FILE"
    else
      rm -f "$SYSCTL_FILE"
    fi
    if [[ "$had_legacy" -eq 1 ]]; then
      install -D -m 0644 "${WORK_DIR}/legacy-sysctl.bak" "$LEGACY_SYSCTL_FILE"
    fi
    if [[ "$had_modules" -eq 1 ]]; then
      install -D -m 0644 "${WORK_DIR}/modules-load.bak" "$MODULES_LOAD_FILE"
    else
      rm -f "$MODULES_LOAD_FILE"
    fi
    sysctl --system >/dev/null 2>&1 || true
    cleanup_work_dir
    exit 1
  fi
  cleanup_work_dir
}

show_status() {
  local deb_arch
  deb_arch="$(arch_deb)"
  header
  printf '\n' >&2
  info "CloudTurbo Kernel status" "CloudTurbo Kernel 状态"
  printf '  %s: %s\n' "$(msg 'Running kernel' '当前内核')" "$(uname -r)"
  printf '  %s: %s (%s)\n' "$(msg 'Architecture' '架构')" "$(uname -m)" "$deb_arch"
  printf '  %s: %s\n' "$(msg 'Available CC' '可用拥塞控制')" "$(available_cc)"
  if [[ -n "${GIT_SOURCE_LABEL:-}" ]]; then
    printf '  %s: %s\n' "$(msg 'Selected source' '当前下载源')" "$GIT_SOURCE_LABEL"
  fi
  sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc 2>/dev/null || true
  printf '\n%s\n' "$(msg 'Installed kernel images:' '已安装内核镜像：')"
  dpkg-query -W -f='${Status}\t${Package}\t${Version}\n' 'linux-image-*' 2>/dev/null \
    | awk -F '\t' '$1 == "install ok installed" && $2 ~ /^linux-image-[0-9]/ {printf "  %s\t%s\n", $2, $3}' || true
}

script_source_path() {
  local src="${BASH_SOURCE[0]:-}"
  if [[ -n "$src" \
    && "$src" != "main" \
    && "$0" != "bash" \
    && "$0" != "-bash" \
    && "$src" != "/dev/stdin" \
    && "$src" != /dev/fd/* \
    && "$src" != /proc/self/fd/* \
    && -f "$src" \
    && -w "$src" ]]; then
    readlink -f "$src" 2>/dev/null || printf '%s\n' "$src"
  else
    printf '%s\n' "$SELF_INSTALL_PATH"
  fi
}

extract_remote_meta() {
  local file="$1"
  awk '
    BEGIN { ver=""; dt="" }
    { sub(/\r$/, "") }
    ver == "" && /^SCRIPT_VERSION=/ {
      v = substr($0, length("SCRIPT_VERSION=") + 1)
      gsub(/^["'\'']|["'\'']$/, "", v)
      ver = v
    }
    dt == "" && /^SCRIPT_RELEASE_DATE=/ {
      d = substr($0, length("SCRIPT_RELEASE_DATE=") + 1)
      gsub(/^["'\'']|["'\'']$/, "", d)
      dt = d
    }
    END { printf "%s\t%s\n", ver, dt }
  ' "$file"
}

self_update() {
  need_root
  if ! command -v curl >/dev/null 2>&1; then
    fail "curl is required for self-update. Please install curl first." "自更新需要 curl，请先安装 curl。"
    exit 1
  fi
  header
  printf '\n' >&2
  choose_git_source
  if [[ "${GIT_SOURCE:-}" == "github-mirror" ]]; then
    warn_github_mirror_trust
  fi
  init_work_dir
  local tmp target final_url meta remote_version remote_date first_line=""
  tmp="${WORK_DIR}/install.sh.new"
  final_url="$(source_url "$RAW_INSTALL_URL")"
  info "Downloading latest installer script from ${GIT_SOURCE_LABEL}..." "正在从 ${GIT_SOURCE_LABEL} 下载最新安装脚本..."
  curl -fsSL \
    --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 600 \
    --retry 5 --retry-delay 2 \
    -o "$tmp" -- "$final_url"

  IFS= read -r first_line < "$tmp" || true
  if [[ "$first_line" != "#!/usr/bin/env bash" ]]; then
    fail "Downloaded file is not a valid CloudTurbo bash script (unexpected header). Aborting self-update." "下载的文件不是有效的 CloudTurbo bash 脚本（文件头不匹配），已中止自更新。"
    exit 1
  fi
  if ! bash -n "$tmp"; then
    fail "Downloaded installer failed bash syntax check. Aborting self-update." "下载的安装脚本未通过 bash 语法检查，已中止自更新。"
    exit 1
  fi

  meta="$(extract_remote_meta "$tmp")"
  remote_version="${meta%%$'\t'*}"
  remote_date="${meta#*$'\t'}"
  info "Current script: v${SCRIPT_VERSION} (${SCRIPT_RELEASE_DATE})" "当前脚本：v${SCRIPT_VERSION}（${SCRIPT_RELEASE_DATE}）"
  info "Remote script:  v${remote_version:-unknown} (${remote_date:-unknown})" "远端脚本：v${remote_version:-unknown}（${remote_date:-unknown}）"
  if [[ "${remote_version:-}" == "$SCRIPT_VERSION" && "${remote_date:-}" == "$SCRIPT_RELEASE_DATE" ]]; then
    if ! ask_yes_no "The installer is already up to date. Reinstall it anyway?" "安装脚本已是最新，仍然重新安装吗？" "N" "0"; then
      warn "Self-update skipped." "已跳过自更新。"
      cleanup_work_dir
      return 0
    fi
  fi
  target="$(script_source_path)"
  install -D -m 0755 "$tmp" "$target"
  ok "Installer updated at ${target}." "安装脚本已更新到 ${target}。"
  if [[ "$target" == "$SELF_INSTALL_PATH" ]]; then
    ok "You can run it later with: ${SELF_INSTALL_PATH}" "之后可通过以下命令运行：${SELF_INSTALL_PATH}"
  fi
  if has_tty_input && ask_yes_no "Restart the updated installer now?" "现在重新启动新版安装脚本吗？" "Y" "0"; then
    export CLOUDTURBO_LANG="${LANGUAGE:-en}"
    if [[ -n "${GIT_SOURCE:-}" ]]; then
      export CLOUDTURBO_SOURCE="$GIT_SOURCE"
    fi
    if [[ -n "${MIRROR_PREFIX:-}" ]]; then
      export CLOUDTURBO_GITHUB_MIRROR_PREFIX="$MIRROR_PREFIX"
    fi
    cleanup_work_dir
    exec "$target" menu
  fi
  cleanup_work_dir
}

menu() {
  require_interactive_tty
  local opt=""
  while true; do
    clear_interactive
    header
    if [[ -n "${GIT_SOURCE_LABEL:-}" ]]; then
      info "Current source: ${GIT_SOURCE_LABEL}" "当前下载源：${GIT_SOURCE_LABEL}"
    fi
    if is_zh; then
      cat <<'EOF'

CloudTurbo Kernel 安装器
  1) 从可选源 Releases 安装/升级 CloudTurbo Kernel
  2) 重启后启用 BBR
  3) 重启后启用 BBRPlus
  4) 重启后启用 BBR2
  5) 交互选择 TCP 策略
  6) 重新生成 GRUB
  7) 查看内核/TCP 状态
  8) 更新安装脚本
  9) 切换下载/更新源
  0) 退出
EOF
      if ! read_tty_line '请选择操作: '; then
        info "Input closed (EOF). Exiting." "输入已关闭（EOF），正在退出。"
        exit 0
      fi
    else
      cat <<'EOF'

CloudTurbo Kernel installer
  1) Install/upgrade CloudTurbo Kernel from selectable Releases source
  2) Enable BBR after reboot
  3) Enable BBRPlus after reboot
  4) Enable BBR2 after reboot
  5) Select TCP strategy interactively
  6) Regenerate GRUB
  7) Show kernel/TCP status
  8) Update installer script
  9) Switch download/update source
  0) Exit
EOF
      if ! read_tty_line 'Choose an option: '; then
        info "Input closed (EOF). Exiting." "输入已关闭（EOF），正在退出。"
        exit 0
      fi
    fi
    opt="$REPLY"
    case "$opt" in
      1) install_kernel_flow; pause_prompt ;;
      2) enable_tcp_features bbr; pause_prompt ;;
      3) enable_tcp_features bbrplus; pause_prompt ;;
      4) enable_tcp_features bbr2; pause_prompt ;;
      5) enable_tcp_features; pause_prompt ;;
      6) update_bootloader; pause_prompt ;;
      7) show_status; pause_prompt ;;
      8) self_update; pause_prompt ;;
      9) switch_git_source; pause_prompt ;;
      0) exit 0 ;;
      *) warn "Invalid option." "选择无效。"; pause_prompt ;;
    esac
  done
}

case "${1:-menu}" in
  -h|--help|help)
    print_usage
    exit 0
    ;;
  -v|-V|--version|version)
    printf 'CloudTurbo Kernel installer v%s (%s)\n' "$SCRIPT_VERSION" "$SCRIPT_RELEASE_DATE"
    exit 0
    ;;
esac

if [[ $# -gt 1 ]]; then
  fail "Too many arguments: $*" "参数过多：$*"
  print_usage >&2
  exit 2
fi

case "${1:-menu}" in
  install|tune|tcp|enable-tcp|bbr|bbrplus|bbr2|brutal|cubic|enable-bbr|enable-bbrplus|enable-bbr2|status|grub|self-update|update|update-script|menu)
    ;;
  *)
    print_usage >&2
    exit 2
    ;;
esac

choose_language
case "${1:-menu}" in
  install) install_kernel_flow ;;
  tune|tcp|enable-tcp) enable_tcp_features ;;
  bbr|bbrplus|bbr2|brutal|cubic) enable_tcp_features "$1" ;;
  enable-bbr) enable_tcp_features bbr ;;
  enable-bbrplus) enable_tcp_features bbrplus ;;
  enable-bbr2) enable_tcp_features bbr2 ;;
  status) show_status ;;
  grub) update_bootloader ;;
  self-update|update|update-script) self_update ;;
  menu) menu ;;
esac
