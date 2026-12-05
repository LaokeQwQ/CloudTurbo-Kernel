#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

config_path="${1:-.config}"

if [[ ! -f "$config_path" || ! -r "$config_path" ]]; then
  echo "config file not found or not readable: $config_path" >&2
  exit 2
fi

declare -A config_values=()

parsed_config="$(
  awk '
    {
      sub(/\r$/, "")
      if ($0 ~ /^CONFIG_[A-Za-z0-9_]+=/) {
        idx = index($0, "=")
        sym = substr($0, 1, idx - 1)
        val = substr($0, idx + 1)
        vals[sym] = val
      } else if ($0 ~ /^# CONFIG_[A-Za-z0-9_]+ is not set$/) {
        vals[$2] = "n"
      }
    }
    END {
      for (sym in vals) {
        printf "%s=%s\n", sym, vals[sym]
      }
    }
  ' "$config_path"
)"

if [[ -n "$parsed_config" ]]; then
  while IFS='=' read -r key value; do
    [[ -n "$key" ]] || continue
    config_values["$key"]="$value"
  done <<< "$parsed_config"
fi

get_config_value() {
  local symbol="$1"
  if [[ -n "${config_values[$symbol]+x}" ]]; then
    printf '%s' "${config_values[$symbol]}"
  else
    printf 'missing'
  fi
}

require_value() {
  local symbol="$1"
  local expected="$2"
  local actual="missing"
  if [[ -n "${config_values[$symbol]+x}" ]]; then
    actual="${config_values[$symbol]}"
  fi
  if [[ "$actual" != "$expected" ]]; then
    echo "required $symbol=$expected, got $actual" >&2
    return 1
  fi
}

require_enabled() {
  local symbol="$1"
  local actual="missing"
  if [[ -n "${config_values[$symbol]+x}" ]]; then
    actual="${config_values[$symbol]}"
  fi
  if [[ "$actual" != "y" && "$actual" != "m" ]]; then
    echo "required $symbol enabled, got $actual" >&2
    return 1
  fi
}

require_conditional_enabled() {
  local symbol="$1"
  local actual="missing"
  if [[ -n "${config_values[$symbol]+x}" ]]; then
    actual="${config_values[$symbol]}"
  fi
  if [[ "$actual" == "missing" ]]; then
    return 0
  fi
  if [[ "$actual" != "y" && "$actual" != "m" ]]; then
    echo "required $symbol enabled when present in Kconfig, got $actual" >&2
    return 1
  fi
}

required_builtin=(
  CONFIG_TCP_CONG_BBR
  CONFIG_TCP_CONG_BBRPLUS
  CONFIG_NET_SCH_FQ
  CONFIG_NET_SCH_DEFAULT
  CONFIG_DEFAULT_FQ
  CONFIG_NET
  CONFIG_NET_CORE
  CONFIG_PACKET
  CONFIG_UNIX
  CONFIG_TUN
  CONFIG_BPF_SYSCALL
  CONFIG_SYN_COOKIES
  CONFIG_PCI
  CONFIG_PCI_MSI
  CONFIG_VIRTIO
  CONFIG_VIRTIO_PCI
  CONFIG_VIRTIO_PCI_LEGACY
  CONFIG_VIRTIO_NET
  CONFIG_VIRTIO_BLK
  CONFIG_VIRTIO_CONSOLE
  CONFIG_SCSI_VIRTIO
  CONFIG_BLK_DEV_NVME
  CONFIG_NVME_CORE
  CONFIG_FAILOVER
  CONFIG_NET_FAILOVER
  CONFIG_EXT4_FS
  CONFIG_XFS_FS
  CONFIG_TMPFS
  CONFIG_NF_CONNTRACK
  CONFIG_NF_NAT
  CONFIG_NF_TABLES
  CONFIG_NF_TABLES_INET
  CONFIG_NF_TABLES_IPV4
  CONFIG_NF_TABLES_IPV6
  CONFIG_NFT_CT
  CONFIG_NFT_NAT
  CONFIG_NFT_MASQ
  CONFIG_NFT_REDIR
  CONFIG_BRIDGE
  CONFIG_BRIDGE_NETFILTER
  CONFIG_VETH
  CONFIG_OVERLAY_FS
  CONFIG_NET_NS
  CONFIG_CGROUPS
  CONFIG_CGROUP_BPF
  CONFIG_MEMCG
  CONFIG_SECCOMP
  CONFIG_SECCOMP_FILTER
)

required_enabled=(
  CONFIG_NF_CONNTRACK_BRIDGE
  CONFIG_NFT_COMPAT
  CONFIG_IP_NF_IPTABLES
  CONFIG_IP_NF_FILTER
  CONFIG_IP_NF_NAT
  CONFIG_IP_NF_TARGET_REJECT
  CONFIG_IP_NF_TARGET_MASQUERADE
  CONFIG_IP6_NF_IPTABLES
  CONFIG_IP6_NF_FILTER
  CONFIG_IP6_NF_NAT
  CONFIG_IP6_NF_MATCH_RT
  CONFIG_IP6_NF_MATCH_HL
  CONFIG_IP6_NF_TARGET_REJECT
  CONFIG_NETFILTER_XTABLES
  CONFIG_NETFILTER_XT_NAT
  CONFIG_NETFILTER_XT_TARGET_MASQUERADE
  CONFIG_NETFILTER_XT_TARGET_LOG
  CONFIG_NETFILTER_XT_MATCH_ADDRTYPE
  CONFIG_NETFILTER_XT_MATCH_CONNTRACK
  CONFIG_NETFILTER_XT_MATCH_STATE
  CONFIG_NETFILTER_XT_MATCH_COMMENT
  CONFIG_NETFILTER_XT_MATCH_MULTIPORT
  CONFIG_NETFILTER_XT_MATCH_LIMIT
  CONFIG_NETFILTER_XT_MATCH_HL
  CONFIG_NETFILTER_XT_MATCH_PKTTYPE
  CONFIG_NETFILTER_XT_MATCH_RECENT
  CONFIG_NETFILTER_XT_MATCH_TCPMSS
  CONFIG_WIREGUARD
)

conditional_enabled=(
  CONFIG_NETFILTER_XTABLES_LEGACY
  CONFIG_IP_NF_IPTABLES_LEGACY
  CONFIG_IP6_NF_IPTABLES_LEGACY
)

recommended_enabled=(
  CONFIG_E1000
  CONFIG_E1000E
  CONFIG_ENA_ETHERNET
  CONFIG_GVE
  CONFIG_HYPERV_NET
  CONFIG_IGB
  CONFIG_I40E
  CONFIG_I40EVF
  CONFIG_IXGBE
  CONFIG_MLX4_EN
  CONFIG_MLX5_CORE
  CONFIG_TIGON3
  CONFIG_VMXNET3
  CONFIG_XEN_NETDEV_FRONTEND
)

failed=0

for symbol in "${required_builtin[@]}"; do
  require_value "$symbol" "y" || failed=1
done

for symbol in "${required_enabled[@]}"; do
  require_enabled "$symbol" || failed=1
done

for symbol in "${conditional_enabled[@]}"; do
  require_conditional_enabled "$symbol" || failed=1
done

for symbol in "${recommended_enabled[@]}"; do
  actual="$(get_config_value "$symbol")"
  if [[ "$actual" != "y" && "$actual" != "m" ]]; then
    echo "recommended $symbol enabled for broad cloud NIC compatibility, got $actual" >&2
  fi
done

require_value CONFIG_DEFAULT_TCP_CONG '"bbr"' || failed=1
require_value CONFIG_DEFAULT_NET_SCH '"fq"' || failed=1
require_value CONFIG_LOCALVERSION '""' || failed=1
require_value CONFIG_LOCALVERSION_AUTO "n" || failed=1
require_value CONFIG_PANIC_TIMEOUT "10" || failed=1
require_value CONFIG_DEBUG_INFO_NONE "y" || failed=1
require_value CONFIG_MODULE_SIG "n" || failed=1

if (( failed )); then
  echo "CloudTurbo kernel config audit failed." >&2
  exit 1
fi

echo "CloudTurbo kernel config audit passed."
