#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

kernel_dir="${1:-.}"
bbrplus_patch_commit="${BBRPLUS_PATCH_COMMIT:-a4edf963a20915948f1e92f15eada488e0030e4a}"
bbrplus_patch_url="${BBRPLUS_PATCH_URL:-https://raw.githubusercontent.com/UJX6N/bbrplus-6.x_stable/${bbrplus_patch_commit}/convert_official_linux-6.9.x_src_to_bbrplus.patch}"
bbrplus_patch_fallback_url="${BBRPLUS_PATCH_FALLBACK_URL:-https://gh-proxy.org/https://raw.githubusercontent.com/UJX6N/bbrplus-6.x_stable/${bbrplus_patch_commit}/convert_official_linux-6.9.x_src_to_bbrplus.patch}"
bbrplus_patch_sha256="${BBRPLUS_PATCH_SHA256:-45dd238beddcecac15fad2d64c2cb1344f6ddb4b0a0c9419b4250ad5cecee7d9}"

bbrplus_patch_sha256="${bbrplus_patch_sha256,,}"
if [[ ! "$bbrplus_patch_sha256" =~ ^[0-9a-f]{64}$ ]]; then
  echo "invalid BBRPLUS_PATCH_SHA256: expected a 64-character hex SHA-256 digest" >&2
  exit 15
fi

cd "$kernel_dir"

for required in net/ipv4/Kconfig net/ipv4/Makefile include/net/tcp.h net/ipv4/tcp_bbr.c; do
  if [[ ! -f "$required" ]]; then
    echo "missing kernel source file: $required" >&2
    exit 11
  fi
done

echo "CloudTurbo TCP CC integration: BBRPlus from UJX6N patch source (commit ${bbrplus_patch_commit})"
if grep -Eq '#define[[:space:]]+BBR_VERSION[[:space:]]+3' net/ipv4/tcp_bbr.c; then
  echo "CloudTurbo TCP CC integration: upstream tcp_bbr.c reports BBR_VERSION 3; algorithm name remains bbr"
fi

perl -0pi -e 's/\r\n/\n/g' net/ipv4/Kconfig net/ipv4/Makefile

if ! grep -q 'config TCP_CONG_BBRPLUS' net/ipv4/Kconfig; then
  perl -0pi -e 's/\nchoice\n\tprompt "Default TCP congestion control"/\nconfig TCP_CONG_BBRPLUS\n\ttristate "BBRPlus TCP"\n\tdefault n\n\thelp\n\t  BBRPlus is an enhanced BBR-derived TCP congestion control\n\t  originally introduced by dog250 and cx9208. Like BBR, it benefits\n\t  from fq pacing.\n\nchoice\n\tprompt "Default TCP congestion control"/' net/ipv4/Kconfig
fi

if ! grep -q 'config DEFAULT_BBRPLUS' net/ipv4/Kconfig; then
  perl -0pi -e 's/(\n\tconfig DEFAULT_BBR\n\t\tbool "BBR" if TCP_CONG_BBR=y\n)/$1\n\tconfig DEFAULT_BBRPLUS\n\t\tbool "BBRPlus" if TCP_CONG_BBRPLUS=y\n/' net/ipv4/Kconfig
fi

if ! grep -q 'default "bbrplus" if DEFAULT_BBRPLUS' net/ipv4/Kconfig; then
  perl -0pi -e 's/(\n\tdefault "bbr" if DEFAULT_BBR\n)/$1\tdefault "bbrplus" if DEFAULT_BBRPLUS\n/' net/ipv4/Kconfig
fi

if ! grep -q 'CONFIG_TCP_CONG_BBRPLUS' net/ipv4/Makefile; then
  perl -0pi -e 's/(obj-\$\(CONFIG_TCP_CONG_BBR\)[[:blank:]]+\+=[[:blank:]]+tcp_bbr\.o\n)/$1obj-\$\(CONFIG_TCP_CONG_BBRPLUS\) += tcp_bbrplus.o\n/' net/ipv4/Makefile
fi

if ! grep -q 'config TCP_CONG_BBRPLUS' net/ipv4/Kconfig ||
   ! grep -q 'config DEFAULT_BBRPLUS' net/ipv4/Kconfig ||
   ! grep -q 'default "bbrplus" if DEFAULT_BBRPLUS' net/ipv4/Kconfig ||
   ! grep -q 'CONFIG_TCP_CONG_BBRPLUS' net/ipv4/Makefile; then
  echo "failed to inject BBRPlus Kconfig/Makefile entries" >&2
  exit 14
fi

tso_api=""
cong_control_api=""

detect_tcp_api() {
  local api_info
  api_info="$(perl -0777 -ne '
    s{/\*.*?\*/}{}gs;
    s{//[^\n]*}{}g;
    if (/struct\s+tcp_congestion_ops\s*\{((?:[^{}]|\{[^{}]*\})*)\}/s) {
      my $body = $1;
      my $tso = "";
      if ($body =~ /\(\s*\*\s*tso_segs\s*\)\s*\(/) {
        $tso = "tso_segs";
      } elsif ($body =~ /\(\s*\*\s*min_tso_segs\s*\)\s*\(/) {
        $tso = "min_tso_segs";
      }
      my $cc = "";
      if ($body =~ /\(\s*\*\s*cong_control\s*\)\s*\(([^)]*)\)/s) {
        my $args = $1;
        if ($args =~ /\bu32\b.*\bint\b.*\brate_sample\b/s) {
          $cc = "4arg";
        } elsif ($args =~ /\bstruct\s+sock\b.*\brate_sample\b/s) {
          $cc = "2arg";
        }
      }
      print "$tso $cc\n";
    }
  ' include/net/tcp.h)"
  read -r tso_api cong_control_api <<< "$api_info"
  if [[ -z "$tso_api" || -z "$cong_control_api" ]]; then
    echo "unable to detect struct tcp_congestion_ops API in include/net/tcp.h (tso=${tso_api:-unknown}, cong_control=${cong_control_api:-unknown})" >&2
    exit 16
  fi
}

detect_tcp_api
echo "CloudTurbo TCP CC integration: detected kernel API (tso=${tso_api}, cong_control=${cong_control_api})"

validate_tcp_bbrplus() {
  local target_file="$1"
  if [[ ! -s "$target_file" ]]; then
    return 1
  fi
  if grep -Eq '\.tso_segs_goal|register_btf_kfunc_id_set|BTF_SET8|BTF_KFUNCS|__bpf_kfunc|tcp_tso_autosize' "$target_file"; then
    return 1
  fi
  if ! grep -Fq 'static u32 bbrplus_tso_autosize(' "$target_file" ||
     ! grep -Fq 'if (unlikely(!mss_now))' "$target_file" ||
     ! grep -Eq '^[[:blank:]]*u64[[:blank:]]+cycle_mstamp;' "$target_file" ||
     ! grep -Eq '^[[:blank:]]*u64[[:blank:]]+ack_epoch_mstamp;' "$target_file" ||
     ! grep -Eq '\.name[[:blank:]]*=[[:blank:]]*"bbrplus"' "$target_file" ||
     ! grep -Fq 'BUILD_BUG_ON(sizeof(struct bbr) > ICSK_CA_PRIV_SIZE);' "$target_file"; then
    return 1
  fi
  if [[ "$tso_api" == "tso_segs" ]]; then
    if ! grep -Fq 'static u32 bbr_tso_segs(' "$target_file" ||
       ! grep -Eq '\.tso_segs[[:blank:]]*=[[:blank:]]*bbr_tso_segs,' "$target_file"; then
      return 1
    fi
  else
    if ! grep -Fq 'static u32 bbr_min_tso_segs(' "$target_file" ||
       ! grep -Eq '\.min_tso_segs[[:blank:]]*=[[:blank:]]*bbr_min_tso_segs,' "$target_file"; then
      return 1
    fi
  fi
  if [[ "$cong_control_api" == "4arg" ]]; then
    if ! grep -Fq 'static void bbr_main(struct sock *sk, u32 ack, int flag,' "$target_file"; then
      return 1
    fi
  else
    if ! grep -Fq 'static void bbr_main(struct sock *sk, const struct rate_sample *rs)' "$target_file"; then
      return 1
    fi
  fi
  return 0
}

if validate_tcp_bbrplus net/ipv4/tcp_bbrplus.c; then
  echo "CloudTurbo TCP CC integration: net/ipv4/tcp_bbrplus.c already integrated"
  exit 0
fi

tmp_patch=""
tmp_c=""
trap 'rm -f "${tmp_patch:-}" "${tmp_c:-}"' EXIT
tmp_patch="$(mktemp)"
tmp_c="$(mktemp)"

used_url=""
download_patch() {
  local url
  for url in "$bbrplus_patch_url" "$bbrplus_patch_fallback_url"; do
    [[ -n "$url" ]] || continue
    echo "CloudTurbo TCP CC integration: downloading BBRPlus patch from $url"
    if curl -fsSL --proto '=https' --proto-redir '=https' \
      --retry 5 --retry-all-errors --connect-timeout 20 --max-time 180 \
      "$url" -o "$tmp_patch"; then
      if printf '%s  %s\n' "$bbrplus_patch_sha256" "$tmp_patch" | sha256sum -c - >/dev/null 2>&1; then
        used_url="$url"
        echo "CloudTurbo TCP CC integration: verified BBRPlus patch SHA-256 ($bbrplus_patch_sha256)"
        return 0
      fi
      echo "warning: BBRPlus patch SHA-256 mismatch from $url (expected $bbrplus_patch_sha256)" >&2
      : > "$tmp_patch"
    fi
  done
  echo "failed to download and verify BBRPlus patch from configured URLs" >&2
  return 1
}

download_patch

perl -0pi -e 's/\r\n/\n/g' "$tmp_patch"

awk '
  /^diff .* b\/net\/ipv4\/tcp_bbrplus\.c$/ { in_file = 1; in_hunk = 0; next }
  in_file && /^diff / { exit }
  in_file && /^@@/ { in_hunk = 1; next }
  in_file && !in_hunk && (/^--- / || /^\+\+\+ /) { next }
  in_file && in_hunk {
    if (substr($0, 1, 1) == "+") {
      print substr($0, 2)
    }
  }
' "$tmp_patch" > "$tmp_c"

if [[ ! -s "$tmp_c" ]]; then
  echo "failed to extract tcp_bbrplus.c from $used_url" >&2
  exit 12
fi

# Pack struct bbr to 104 bytes (<= mainline ICSK_CA_PRIV_SIZE) by placing both
# u64 timestamp fields at the top to eliminate 8 bytes of alignment padding.
perl -0pi -e '
  s/^[ \t]*u64[ \t]+cycle_mstamp;[^\n]*\n//m or die "missing cycle_mstamp in struct bbr\n";
  s/^[ \t]*u64[ \t]+ack_epoch_mstamp;[^\n]*\n//m or die "missing ack_epoch_mstamp in struct bbr\n";
  s/(struct bbr \{\n)/$1    u64 cycle_mstamp;        \/* time of this cycle phase start *\/\n    u64 ack_epoch_mstamp;    \/* start of ACK sampling epoch *\/\n/
    or die "missing struct bbr definition\n";
' "$tmp_c"

# Adapt the UJX6N 6.9 BBRPlus source for the TCP congestion-control API
# detected in the target kernel tree.
perl -0pi -e 's/\n#include <linux\/btf\.h>\n/\n/; s/\n#include <linux\/btf_ids\.h>\n/\n/' "$tmp_c"
perl -0pi -e 's/__bpf_kfunc\s+//g' "$tmp_c"
perl -0pi -e 's/^u32 bbr_max_bw/static u32 bbr_max_bw/mg; s/^u32 bbr_inflight/static u32 bbr_inflight/mg' "$tmp_c"
perl -0pi -e 's/tcp_tso_autosize/bbrplus_tso_autosize/g or die "missing tcp_tso_autosize reference\n"' "$tmp_c"

perl -0pi -e '
  s@(/\* Return count of segments we want in the skbs we send, or 0 for default\. \*/\nstatic u32 bbr_tso_segs_goal)@static u32 bbrplus_tso_autosize(const struct sock *sk, unsigned int mss_now,\n\t\t\t\t       int min_tso_segs)\n{\n\tunsigned long bytes;\n\tu32 r;\n\n\tif (unlikely(!mss_now))\n\t\treturn max_t(u32, min_tso_segs, 1);\n\n\tbytes = READ_ONCE(sk->sk_pacing_rate) >> READ_ONCE(sk->sk_pacing_shift);\n\tr = tcp_min_rtt(tcp_sk(sk)) >> READ_ONCE(sock_net(sk)->ipv4.sysctl_tcp_tso_rtt_log);\n\tif (r < BITS_PER_TYPE(sk->sk_gso_max_size))\n\t\tbytes += sk->sk_gso_max_size >> r;\n\n\tbytes = min_t(unsigned long, bytes, sk->sk_gso_max_size);\n\n\treturn max_t(u32, bytes / mss_now, min_tso_segs);\n}\n\n$1@
    or die "failed to inject bbrplus_tso_autosize\n";
' "$tmp_c"

if [[ "$tso_api" == "tso_segs" ]]; then
  perl -0pi -e '
    s@(static u32 bbr_tso_segs_goal\(struct sock \*sk\)\n\{\n[ \t]*struct bbr \*bbr = inet_csk_ca\(sk\);\n\n[ \t]*return bbr->tso_segs_goal;\n\}\n)@$1\nstatic u32 bbr_tso_segs(struct sock *sk, unsigned int mss_now)\n{\n    u32 min_segs;\n\n    min_segs = READ_ONCE(sk->sk_pacing_rate) < (bbr_min_tso_rate >> 3) ? 1 : 2;\n    return min(bbrplus_tso_autosize(sk, mss_now, min_segs), 0x7FU);\n}\n@
      or die "failed to inject bbr_tso_segs\n";
  ' "$tmp_c"
  perl -0pi -e 's/\.tso_segs_goal\s*=\s*bbr_tso_segs_goal,/.tso_segs   = bbr_tso_segs,/ or die "failed to wire .tso_segs\n"' "$tmp_c"
else
  perl -0pi -e '
    s@(static u32 bbr_tso_segs_goal\(struct sock \*sk\)\n\{\n[ \t]*struct bbr \*bbr = inet_csk_ca\(sk\);\n\n[ \t]*return bbr->tso_segs_goal;\n\}\n)@$1\nstatic u32 bbr_min_tso_segs(struct sock *sk)\n{\n    return READ_ONCE(sk->sk_pacing_rate) < (bbr_min_tso_rate >> 3) ? 1 : 2;\n}\n@
      or die "failed to inject bbr_min_tso_segs\n";
  ' "$tmp_c"
  perl -0pi -e 's/\.tso_segs_goal\s*=\s*bbr_tso_segs_goal,/.min_tso_segs = bbr_min_tso_segs,/ or die "failed to wire .min_tso_segs\n"' "$tmp_c"
fi

if [[ "$cong_control_api" == "4arg" ]]; then
  perl -0pi -e '
    s/static void bbr_main\(struct sock \*sk, const struct rate_sample \*rs\)/static void bbr_main(struct sock *sk, u32 ack, int flag,\n\t\t\t     const struct rate_sample *rs)/
      or die "failed to update bbr_main signature\n";
  ' "$tmp_c"
  perl -0pi -e '
    s/(static void bbr_main\(struct sock \*sk, u32 ack, int flag,\n\t\t\t     const struct rate_sample \*rs\)\n\{\n[ \t]*struct bbr \*bbr = inet_csk_ca\(sk\);\n[ \t]*u32 bw;\n\n)/$1    (void)ack;\n    (void)flag;\n\n/
      or die "failed to silence unused bbr_main parameters\n";
  ' "$tmp_c"
fi

perl -0pi -e 's/BTF_SET8_START\(tcp_bbr_check_kfunc_ids\).*?static int __init bbr_register/static int __init bbr_register/s or die "failed to strip BTF kfunc set\n"' "$tmp_c"
perl -0pi -e '
  s/static int __init bbr_register\(void\)\n\{\n[ \t]*int ret;\n\n[ \t]*BUILD_BUG_ON\(sizeof\(struct bbr\) > ICSK_CA_PRIV_SIZE\);\n\n[ \t]*ret = register_btf_kfunc_id_set\(BPF_PROG_TYPE_STRUCT_OPS, &tcp_bbr_kfunc_set\);\n[ \t]*if \(ret < 0\)\n[ \t]*return ret;\n[ \t]*return tcp_register_congestion_control\(&tcp_bbr_cong_ops\);\n\}/static int __init bbr_register(void)\n{\n    BUILD_BUG_ON(sizeof(struct bbr) > ICSK_CA_PRIV_SIZE);\n\n    return tcp_register_congestion_control(\&tcp_bbr_cong_ops);\n}/
    or die "failed to update bbr_register\n";
' "$tmp_c"
perl -0pi -e 's/MODULE_DESCRIPTION\("TCP BBR \(Bottleneck Bandwidth and RTT\)"\);/MODULE_DESCRIPTION("TCP BBRPlus (Bottleneck Bandwidth and RTT)");/' "$tmp_c"

if ! validate_tcp_bbrplus "$tmp_c"; then
  echo "tcp_bbrplus.c failed post-transform API validation (tso=${tso_api}, cong_control=${cong_control_api})" >&2
  grep -En '\.tso_segs_goal|register_btf_kfunc_id_set|BTF_SET8|BTF_KFUNCS|__bpf_kfunc|tcp_tso_autosize' "$tmp_c" >&2 || true
  exit 13
fi

install -m 0644 "$tmp_c" net/ipv4/tcp_bbrplus.c
echo "CloudTurbo TCP CC integration: added net/ipv4/tcp_bbrplus.c"
