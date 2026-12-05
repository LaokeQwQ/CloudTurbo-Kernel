#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_name="${SOURCE:-xanmod}"
kref="${KERNEL_REF:-auto}"
target_arch="${TARGET_ARCH:-x86_64}"
use_ccache="${USE_CCACHE:-auto}"
build_debs="${BUILD_DEBS:-true}"
localversion="${LOCALVERSION:--cloudturbo}"
jobs="${JOBS:-$(nproc)}"

host_arch="$(uname -m)"
case "$target_arch" in
  x86_64|amd64)
    karch="x86"
    defconfig="x86_64_defconfig"
    image_target="bzImage"
    image_path="arch/x86/boot/bzImage"
    deb_arch="amd64"
    if [[ "$host_arch" != "x86_64" ]]; then
      cross_compile="x86_64-linux-gnu-"
    else
      cross_compile=""
    fi
    ;;
  arm64|aarch64)
    karch="arm64"
    defconfig="defconfig"
    image_target="Image"
    image_path="arch/arm64/boot/Image"
    deb_arch="arm64"
    if [[ "$host_arch" != "aarch64" && "$host_arch" != "arm64" ]]; then
      cross_compile="aarch64-linux-gnu-"
    else
      cross_compile=""
    fi
    ;;
  *)
    echo "unsupported target arch: $target_arch" >&2
    exit 5
    ;;
esac

out_dir="${OUT_DIR:-$repo_root/out/$target_arch}"
work_dir="${WORK_DIR:-$repo_root/build/$target_arch}"

ccache_bin=""
fetch_err_file=""
ccache_enabled="false"

cleanup() {
  if [[ -n "${ccache_bin:-}" && -d "${ccache_bin:-}" ]]; then
    rm -rf "$ccache_bin"
  fi
  if [[ -n "${fetch_err_file:-}" ]]; then
    rm -f "$fetch_err_file"
  fi
}
trap cleanup EXIT

case "$build_debs" in
  true|false) ;;
  *)
    echo "invalid BUILD_DEBS value: $build_debs (expected true or false)" >&2
    exit 2
    ;;
esac

case "$use_ccache" in
  auto|true|false) ;;
  *)
    echo "invalid USE_CCACHE value: $use_ccache (expected auto, true, or false)" >&2
    exit 2
    ;;
esac

if [[ ! "$jobs" =~ ^[1-9][0-9]*$ ]]; then
  echo "invalid JOBS value: $jobs (expected positive integer)" >&2
  exit 2
fi

validate_ref() {
  local ref="$1"
  local LC_ALL=C
  if [[ "$ref" == "auto" ]]; then
    return 0
  fi
  if [[ -z "$ref" ]] ||
     [[ "$ref" == *$'\n'* ]] ||
     [[ "$ref" == *$'\r'* ]] ||
     [[ "$ref" == -* ]] ||
     [[ "$ref" == /* ]] ||
     [[ "$ref" == */ ]] ||
     [[ "$ref" == *"//"* ]] ||
     [[ "$ref" == *".."* ]] ||
     [[ "$ref" == "." ]] ||
     [[ "$ref" == "./"* ]] ||
     [[ "$ref" == *"/./"* ]] ||
     [[ "$ref" == *"/." ]] ||
     [[ ! "$ref" =~ ^[A-Za-z0-9._/-]+$ ]]; then
    return 1
  fi
}

resolved_source_name=""
source_repo=""
requested_ref=""
resolved_ref=""
resolved_sha=""

if [[ -n "${RESOLVED_REF:-}" || -n "${RESOLVED_SHA:-}" || -n "${SOURCE_REPO:-}" ]]; then
  if [[ -z "${RESOLVED_REF:-}" || -z "${RESOLVED_SHA:-}" || -z "${SOURCE_REPO:-}" ]]; then
    echo "pre-resolved upstream inputs must set all of SOURCE_REPO, RESOLVED_REF, and RESOLVED_SHA" >&2
    exit 2
  fi
  if [[ "$source_name" != "xanmod" ]]; then
    echo "unsupported source: $source_name" >&2
    exit 2
  fi
  if ! validate_ref "$kref"; then
    echo "invalid KERNEL_REF: $kref" >&2
    exit 2
  fi
  if [[ "$RESOLVED_REF" == "auto" ]] || ! validate_ref "$RESOLVED_REF"; then
    echo "invalid RESOLVED_REF: $RESOLVED_REF" >&2
    exit 2
  fi
  resolved_sha="${RESOLVED_SHA,,}"
  if [[ ! "$resolved_sha" =~ ^[0-9a-f]{40}$ ]]; then
    echo "invalid RESOLVED_SHA: $RESOLVED_SHA" >&2
    exit 2
  fi
  if [[ "$SOURCE_REPO" == *$'\n'* || "$SOURCE_REPO" == *$'\r'* || ! "$SOURCE_REPO" =~ ^https://[^[:space:]]+$ ]]; then
    echo "invalid SOURCE_REPO: $SOURCE_REPO" >&2
    exit 2
  fi
  resolved_source_name="$source_name"
  source_repo="$SOURCE_REPO"
  requested_ref="$kref"
  resolved_ref="${RESOLVED_REF#refs/heads/}"
else
  resolved_output="$(GITHUB_OUTPUT="" bash "$repo_root/scripts/resolve-upstream.sh" "$source_name" "$kref")"
  while IFS='=' read -r key value; do
    case "$key" in
      SOURCE_NAME) resolved_source_name="$value" ;;
      SOURCE_REPO) source_repo="$value" ;;
      REQUESTED_REF) requested_ref="$value" ;;
      RESOLVED_REF) resolved_ref="$value" ;;
      RESOLVED_SHA) resolved_sha="$value" ;;
    esac
  done <<< "$resolved_output"
  resolved_sha="${resolved_sha,,}"
  if [[ -z "$resolved_source_name" || -z "$source_repo" || -z "$requested_ref" || -z "$resolved_ref" || ! "$resolved_sha" =~ ^[0-9a-f]{40}$ ]]; then
    echo "resolve-upstream.sh returned incomplete or invalid output" >&2
    exit 4
  fi
fi

mkdir -p "$out_dir" "$work_dir"
out_dir="$(cd "$out_dir" && pwd)"
work_dir="$(cd "$work_dir" && pwd)"

rm -rf "$work_dir/linux-src"
shopt -s nullglob
stale_work=(
  "$work_dir"/*.deb
  "$work_dir"/*.ddeb
  "$work_dir"/*.buildinfo
  "$work_dir"/*.changes
)
if (( ${#stale_work[@]} > 0 )); then
  rm -f -- "${stale_work[@]}"
fi
stale_out=(
  "$out_dir"/*.deb
  "$out_dir"/*.ddeb
  "$out_dir"/*SUMS-*.txt
  "$out_dir"/metadata.env
  "$out_dir"/metadata-*.env
  "$out_dir"/config-*
  "$out_dir"/build.log
  "$out_dir"/bzImage
  "$out_dir"/Image
)
if (( ${#stale_out[@]} > 0 )); then
  rm -f -- "${stale_out[@]}"
fi
shopt -u nullglob

branch_ref="${resolved_ref#refs/heads/}"
echo "CloudTurbo build source: $source_repo $branch_ref ($resolved_sha)"

git_fetch_depth1() {
  local repo_dir="$1"
  local refspec="$2"
  local attempt=1
  local max_attempts=3
  local delay=2
  fetch_err_file="$(mktemp)"
  while true; do
    if GIT_TERMINAL_PROMPT=0 GIT_HTTP_LOW_SPEED_LIMIT=1000 GIT_HTTP_LOW_SPEED_TIME=30 \
      git -C "$repo_dir" fetch --depth=1 origin "$refspec" 2>"$fetch_err_file"; then
      cat "$fetch_err_file" >&2
      rm -f "$fetch_err_file"
      fetch_err_file=""
      return 0
    fi
    cat "$fetch_err_file" >&2
    if grep -Eiq "not our ref|couldn't find remote ref|no such ref|upload-pack: not our ref" "$fetch_err_file"; then
      rm -f "$fetch_err_file"
      fetch_err_file=""
      return 2
    fi
    if (( attempt >= max_attempts )); then
      rm -f "$fetch_err_file"
      fetch_err_file=""
      return 1
    fi
    echo "git fetch attempt ${attempt}/${max_attempts} failed for ${refspec}; retrying in ${delay}s..." >&2
    sleep "$delay"
    attempt=$((attempt + 1))
    delay=$((delay * 2))
  done
}

git init -q "$work_dir/linux-src"
git -C "$work_dir/linux-src" remote add origin "$source_repo"
if ! git_fetch_depth1 "$work_dir/linux-src" "$resolved_sha"; then
  echo "direct SHA fetch failed for $resolved_sha; falling back to ref fetch ($resolved_ref)" >&2
  if ! git_fetch_depth1 "$work_dir/linux-src" "refs/heads/$branch_ref" &&
     ! git_fetch_depth1 "$work_dir/linux-src" "refs/tags/$branch_ref" &&
     ! git_fetch_depth1 "$work_dir/linux-src" "$resolved_ref"; then
    echo "failed to fetch upstream source $source_repo ($resolved_ref / $resolved_sha)" >&2
    exit 6
  fi
fi
git -C "$work_dir/linux-src" checkout -q --detach FETCH_HEAD

actual_sha="$(git -C "$work_dir/linux-src" rev-parse HEAD)"
if [[ "$actual_sha" != "$resolved_sha" ]]; then
  if [[ "${STRICT_SHA:-false}" == "true" ]]; then
    echo "fetched commit $actual_sha does not match pinned sha $resolved_sha" >&2
    exit 6
  fi
  echo "warning: fetched commit $actual_sha differs from resolved sha $resolved_sha; recording actual HEAD" >&2
  resolved_sha="$actual_sha"
fi

cd "$work_dir/linux-src"

bash "$repo_root/scripts/integrate-tcp-cc.sh" "$work_dir/linux-src"

want_ccache="false"
if [[ "$use_ccache" == "true" ]] || [[ "$use_ccache" == "auto" && "$karch" == "arm64" ]]; then
  want_ccache="true"
fi

if [[ "$want_ccache" == "true" ]] && command -v ccache >/dev/null 2>&1; then
  ccache_path="$(command -v ccache)"
  ccache_bin="$(mktemp -d)"
  if [[ -n "$cross_compile" ]]; then
    ln -s "$ccache_path" "$ccache_bin/${cross_compile}gcc"
    ln -s "$ccache_path" "$ccache_bin/${cross_compile}g++"
  else
    ln -s "$ccache_path" "$ccache_bin/gcc"
    ln -s "$ccache_path" "$ccache_bin/g++"
    ln -s "$ccache_path" "$ccache_bin/cc"
    ln -s "$ccache_path" "$ccache_bin/c++"
  fi
  export PATH="$ccache_bin:$PATH"
  export CCACHE_DIR="${CCACHE_DIR:-$HOME/.cache/ccache}"
  export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-5G}"
  if [[ -z "${CCACHE_BASEDIR:-}" ]]; then
    workspace_root="${GITHUB_WORKSPACE:-$repo_root}"
    if [[ "$work_dir" == "$workspace_root" || "$work_dir" == "$workspace_root/"* ]]; then
      export CCACHE_BASEDIR="$workspace_root"
    else
      export CCACHE_BASEDIR="$work_dir"
    fi
  fi
  export CCACHE_NOHASHDIR="${CCACHE_NOHASHDIR:-true}"
  export CCACHE_COMPILERCHECK="${CCACHE_COMPILERCHECK:-content}"
  export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-time_macros,file_macro,include_file_mtime,include_file_ctime}"
  ccache --set-config=max_size="$CCACHE_MAXSIZE" >/dev/null 2>&1 || true
  ccache_enabled="true"
fi

make_args=(ARCH="$karch")
if [[ -n "$cross_compile" ]]; then
  make_args+=(CROSS_COMPILE="$cross_compile")
fi

make "${make_args[@]}" "$defconfig"

source_fragments=(
  "kernel/configs/kvm_guest.config"
  "arch/$karch/configs/virt.config"
)
for fragment in "${source_fragments[@]}"; do
  if [[ -f "$fragment" ]]; then
    echo "Merging upstream virtualization config fragment: $fragment"
    ./scripts/kconfig/merge_config.sh -m .config "$fragment"
  fi
done

./scripts/kconfig/merge_config.sh -m .config "$repo_root/config/cloudturbo-vps.config"
make "${make_args[@]}" olddefconfig
make "${make_args[@]}" syncconfig

audit_fragment_drops() {
  local fragment_file="$1"
  local final_config="$2"
  awk '
    NR == FNR {
      sub(/\r$/, "")
      if ($0 ~ /^CONFIG_[A-Za-z0-9_]+=/) {
        idx = index($0, "=")
        actual[substr($0, 1, idx - 1)] = substr($0, idx + 1)
      } else if ($0 ~ /^# CONFIG_[A-Za-z0-9_]+ is not set$/) {
        actual[$2] = "n"
      }
      next
    }
    {
      sub(/\r$/, "")
      sym = ""
      req = ""
      if ($0 ~ /^CONFIG_[A-Za-z0-9_]+=/) {
        idx = index($0, "=")
        sym = substr($0, 1, idx - 1)
        req = substr($0, idx + 1)
      } else if ($0 ~ /^# CONFIG_[A-Za-z0-9_]+ is not set$/) {
        sym = $2
        req = "n"
      }
      if (sym != "") {
        got = (sym in actual) ? actual[sym] : "missing"
        if (got != req && !(req == "n" && got == "missing")) {
          printf "warning: config fragment requested %s=%s, final .config has %s\n", sym, req, got > "/dev/stderr"
        }
      }
    }
  ' "$final_config" "$fragment_file"
}

audit_fragment_drops "$repo_root/config/cloudturbo-vps.config" ".config"

bash "$repo_root/scripts/check-kernel-config.sh" .config

kernel_version="$(make -s kernelversion)"
kernel_release="$(make -s "${make_args[@]}" kernelrelease LOCALVERSION="$localversion")"
if [[ "$kernel_release" =~ -g[0-9a-f]{7,} ]]; then
  echo "kernel release unexpectedly contains a git suffix: $kernel_release" >&2
  echo "CONFIG_LOCALVERSION_AUTO must stay disabled for deterministic CloudTurbo package names." >&2
  exit 20
fi

built_at="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
{
  printf '%s=%q\n' \
    source "$resolved_source_name" \
    source_repo "$source_repo" \
    requested_ref "$requested_ref" \
    resolved_ref "$resolved_ref" \
    resolved_sha "$resolved_sha" \
    kernel_version "$kernel_version" \
    kernel_release "$kernel_release" \
    target_arch "$target_arch" \
    deb_arch "$deb_arch" \
    localversion "$localversion" \
    build_debs "$build_debs" \
    built_at "$built_at"
} | tee "$out_dir/metadata.env"
cp -- .config "$out_dir/config-$target_arch"

verify_bbrplus() {
  if [[ ! -f vmlinux ]] || ! grep -a -q 'bbrplus' vmlinux; then
    echo "built vmlinux does not contain the bbrplus registration string" >&2
    exit 21
  fi
  if [[ ! -f net/ipv4/tcp_bbrplus.o ]]; then
    echo "net/ipv4/tcp_bbrplus.o was not produced" >&2
    exit 22
  fi
}

if [[ "$build_debs" == "true" ]]; then
  deb_upstream="${kernel_version//-rc/~rc}"
  export KDEB_PKGVERSION="${KDEB_PKGVERSION:-${deb_upstream}-${KDEB_REV:-1}}"
  export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}"
  export KDEB_CHANGELOG_DIST="${KDEB_CHANGELOG_DIST:-unstable}"
  make "${make_args[@]}" -j"$jobs" bindeb-pkg LOCALVERSION="$localversion" 2>&1 | tee "$out_dir/build.log"
  verify_bbrplus
  shopt -s nullglob
  debs=( "$work_dir"/*.deb "$work_dir"/*.ddeb )
  shopt -u nullglob
  if (( ${#debs[@]} == 0 )); then
    echo "no .deb or .ddeb packages were produced in $work_dir" >&2
    exit 23
  fi
  declare -A copied_debs=()
  for deb in "${debs[@]}"; do
    src_name="$(basename "$deb")"
    dest_name="${src_name//\~/.}"
    if [[ -n "${copied_debs[$dest_name]+x}" || -e "$out_dir/$dest_name" ]]; then
      echo "destination package filename collision in $out_dir: $dest_name (from $src_name)" >&2
      exit 25
    fi
    copied_debs["$dest_name"]=1
    echo "$out_dir/$dest_name"
    cp -- "$deb" "$out_dir/$dest_name"
  done
else
  make "${make_args[@]}" -j"$jobs" "$image_target" modules LOCALVERSION="$localversion" 2>&1 | tee "$out_dir/build.log"
  verify_bbrplus
  if [[ ! -f "$image_path" ]]; then
    echo "expected kernel image was not produced: $image_path" >&2
    exit 24
  fi
  cp -- "$image_path" "$out_dir/"
fi

if [[ "$ccache_enabled" == "true" ]]; then
  ccache -s || true
fi

echo "Artifacts written to $out_dir"
