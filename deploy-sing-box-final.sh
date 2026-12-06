
#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================
# sing-box: VLESS Reality + Hysteria2 + Hysteria2 Port Hopping
# Ubuntu 22.04 / IPv4 only
# ============================================================

# ---------- 固定参数 ----------
VLESS_PORT=443
HY2_PORT=443

# Hysteria2 服务端最大带宽（Mbps）
HY2_UP_MBPS=240
HY2_DOWN_MBPS=240

# Mihomo 客户端默认带宽（Mbps）
CLIENT_UP_MBPS=100
CLIENT_DOWN_MBPS=100

VLESS_SNI="www.apple.com"
HY2_SNI="addons.mozilla.org"

HOP_START=50000
HOP_END=51000
HOP_INTERVAL=30

SWAP_SIZE="2G"

CONFIG_DIR="/etc/sing-box"
CERT_DIR="${CONFIG_DIR}/cert"
CLIENT_FILE="/root/mihomo-proxies.yaml"

log() {
    printf '\n========== %s ==========\n' "$*"
}

warn() {
    echo "警告：$*" >&2
}

die() {
    echo "错误：$*" >&2
    exit 1
}

trap 'rc=$?; echo "部署中断，退出码：$rc" >&2' ERR

# ============================================================
# 1. 基础检查
# ============================================================

[[ $EUID -eq 0 ]] || die "请使用 root 执行"

[[ -r /etc/os-release ]] || die "无法识别系统"
. /etc/os-release

[[ "$ID" == "ubuntu" && "$VERSION_ID" == "22.04" ]] ||
    die "仅支持 Ubuntu 22.04"

[[ ! -e "${CONFIG_DIR}/config.json" ]] ||
    die "已存在 sing-box 配置，停止以避免覆盖"

if systemctl is-active --quiet sing-box 2>/dev/null; then
    die "sing-box 已在运行"
fi

# ============================================================
# 2. 安装基础依赖
# ============================================================

log "安装基础依赖"

export DEBIAN_FRONTEND=noninteractive

apt-get update

apt-get install -y \
    curl \
    ca-certificates \
    openssl \
    nftables \
    iproute2 \
    python3

command -v ss >/dev/null || die "缺少 ss 命令"
command -v python3 >/dev/null || die "缺少 Python3"

nft list table inet singbox_hy2hop >/dev/null 2>&1 &&
    die "nftables 表 singbox_hy2hop 已存在，停止以避免覆盖"


# ============================================================
# 3. 端口检查
# ============================================================

log "检查端口占用"

python3 - <<'PY'
import subprocess
import re
import sys

out = subprocess.check_output(
    ["ss", "-H", "-lntu"], text=True
)

conflicts = []

for line in out.splitlines():
    fields = line.split()

    if len(fields) < 5:
        continue

    proto = fields[0]
    local = fields[4]

    match = re.search(r":(\d+)$", local)

    if not match:
        continue

    port = int(match.group(1))

    if proto == "tcp" and port == 443:
        conflicts.append(line)

    if proto == "udp" and (
        port == 443 or 50000 <= port <= 51000
    ):
        conflicts.append(line)

if conflicts:
    print("发现端口占用：")
    print("\n".join(conflicts))
    sys.exit(1)

print("TCP 443 检查通过")
print("UDP 443 检查通过")
print("UDP 50000-51000 检查通过")
PY

# ============================================================
# 4. 获取公网 IPv4
# ============================================================

log "获取公网 IPv4"

PUBLIC_IP="$(
    curl -4fsS \
    --connect-timeout 5 \
    --max-time 10 \
    https://api.ipify.org || true
)"

if [[ -z "$PUBLIC_IP" ]]; then
    read -rp "请输入 VPS 公网 IPv4：" PUBLIC_IP
fi

python3 - "$PUBLIC_IP" <<'PY'
import ipaddress
import sys

try:
    ip = ipaddress.ip_address(sys.argv[1])
    assert ip.version == 4 and ip.is_global
except Exception:
    print("公网 IPv4 无效")
    sys.exit(1)
PY

echo "公网 IPv4：$PUBLIC_IP"

# ============================================================
# 5. 安装官方 sing-box
# ============================================================

log "安装 sing-box 官方稳定版"

install -d -m 0755 /etc/apt/keyrings

if [[ ! -s /etc/apt/keyrings/sagernet.asc ]]; then
    curl -fsSL \
        https://sing-box.app/gpg.key \
        -o /etc/apt/keyrings/sagernet.asc
fi

chmod 0644 /etc/apt/keyrings/sagernet.asc

if [[ ! -f /etc/apt/sources.list.d/sagernet.sources ]]; then
    cat > /etc/apt/sources.list.d/sagernet.sources <<'EOF'
Types: deb
URIs: https://deb.sagernet.org/
Suites: *
Components: *
Enabled: yes
Signed-By: /etc/apt/keyrings/sagernet.asc
EOF
fi

apt-get update
apt-get install -y sing-box

command -v sing-box >/dev/null ||
    die "sing-box 安装失败"

sing-box version | head -n 1

# 固定服务运行用户，确保 443 监听及配置文件权限正常
install -d -m 0755 \
    /etc/systemd/system/sing-box.service.d

cat > /etc/systemd/system/sing-box.service.d/override.conf <<'EOF'
[Service]
User=root
Group=root
DynamicUser=no
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
EOF

systemctl daemon-reload

# ============================================================
# 6. 生成认证信息
# ============================================================

log "生成随机密钥"

UUID="$(cat /proc/sys/kernel/random/uuid)"

HY2_PASSWORD="$(openssl rand -hex 24)"
OBFS_PASSWORD="$(openssl rand -hex 24)"

SHORT_ID="$(openssl rand -hex 8)"

REALITY_KEYS="$(sing-box generate reality-keypair)"

PRIVATE_KEY="$(
    awk '/PrivateKey:/ {print $2}' <<< "$REALITY_KEYS"
)"

PUBLIC_KEY="$(
    awk '/PublicKey:/ {print $2}' <<< "$REALITY_KEYS"
)"

[[ -n "$PRIVATE_KEY" && -n "$PUBLIC_KEY" ]] ||
    die "Reality 密钥生成失败"

install -d -m 0700 "$CONFIG_DIR" "$CERT_DIR"

# ============================================================
# 7. 生成 Hysteria2 自签名证书
# ============================================================

log "生成 Hysteria2 TLS 证书"

openssl req -x509 -newkey ec \
    -pkeyopt ec_paramgen_curve:P-256 \
    -nodes \
    -keyout "${CERT_DIR}/server.key" \
    -out "${CERT_DIR}/server.crt" \
    -days 3650 \
    -subj "/CN=${HY2_SNI}" \
    -addext "subjectAltName=DNS:${HY2_SNI}"

chmod 0600 "${CERT_DIR}/server.key"
chmod 0644 "${CERT_DIR}/server.crt"

# ============================================================
# 8. 生成 sing-box 配置
# ============================================================

log "生成 sing-box 服务端配置"

cat > "${CONFIG_DIR}/config.json" <<EOF
{
  "log": {
    "level": "info",
    "timestamp": true
  },
  "inbounds": [
    {
      "type": "vless",
      "tag": "vless-reality",
      "listen": "0.0.0.0",
      "listen_port": ${VLESS_PORT},
      "users": [
        {
          "uuid": "${UUID}",
          "flow": "xtls-rprx-vision"
        }
      ],
      "tls": {
        "enabled": true,
        "server_name": "${VLESS_SNI}",
        "reality": {
          "enabled": true,
          "handshake": {
            "server": "${VLESS_SNI}",
            "server_port": 443
          },
          "private_key": "${PRIVATE_KEY}",
          "short_id": ["${SHORT_ID}"]
        }
      }
    },
    {
      "type": "hysteria2",
      "tag": "hysteria2",
      "listen": "0.0.0.0",
      "listen_port": ${HY2_PORT},
      "up_mbps": ${HY2_UP_MBPS},
      "down_mbps": ${HY2_DOWN_MBPS},
      "users": [
        {
          "password": "${HY2_PASSWORD}"
        }
      ],
      "obfs": {
        "type": "salamander",
        "password": "${OBFS_PASSWORD}"
      },
      "tls": {
        "enabled": true,
        "server_name": "${HY2_SNI}",
        "alpn": ["h3"],
        "certificate_path": "${CERT_DIR}/server.crt",
        "key_path": "${CERT_DIR}/server.key"
      }
    }
  ]
}
EOF

chmod 0600 "${CONFIG_DIR}/config.json"

log "检查 sing-box 配置"

sing-box check -c "${CONFIG_DIR}/config.json"

# ============================================================
# 9. 配置 2GB Swap
# ============================================================

log "配置 ${SWAP_SIZE} Swap"

if [[ -e /swapfile ]]; then
    warn "/swapfile 已存在，不覆盖现有文件，请检查当前 Swap"
else
    if ! fallocate -l "$SWAP_SIZE" /swapfile; then
        rm -f /swapfile

        dd if=/dev/zero \
            of=/swapfile \
            bs=1M \
            count=2048 \
            status=progress
    fi

    chmod 0600 /swapfile

    mkswap /swapfile
    swapon /swapfile

    grep -Fqx '/swapfile none swap sw 0 0' /etc/fstab ||
        echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi


# ============================================================
# 10. BBR + FQ + TCP/UDP 缓冲区优化
# ============================================================

log "配置内核参数"

# 加载 BBR 模块（内核已内置时忽略错误）
modprobe tcp_bbr 2>/dev/null || true

cat > /etc/sysctl.d/99-sing-box.conf <<'EOF'
# 内存管理
vm.swappiness=10

# BBR + FQ
net.core.default_qdisc=fq

# TCP / UDP 缓冲区上限（16 MiB）
net.core.rmem_max=16777216
net.core.wmem_max=16777216

# TCP 自动缓冲区范围
net.ipv4.tcp_rmem=4096 87380 16777216
net.ipv4.tcp_wmem=4096 65536 16777216

# TCP 优化
net.ipv4.tcp_fastopen=3
net.ipv4.tcp_slow_start_after_idle=0
net.ipv4.tcp_mtu_probing=1
EOF

# 检查内核是否支持 BBR
AVAILABLE_CC="$(
    sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null || true
)"

if grep -qw bbr <<< "$AVAILABLE_CC"; then
    echo 'net.ipv4.tcp_congestion_control=bbr' \
        >> /etc/sysctl.d/99-sing-box.conf
else
    warn "当前内核不支持 BBR，跳过 BBR 设置"
fi

# 应用内核参数
sysctl -p /etc/sysctl.d/99-sing-box.conf >/dev/null

# 验证 BBR + FQ
CURRENT_CC="$(sysctl -n net.ipv4.tcp_congestion_control)"
CURRENT_QDISC="$(sysctl -n net.core.default_qdisc)"

if [[ "$CURRENT_CC" == "bbr" && "$CURRENT_QDISC" == "fq" ]]; then
    log "BBR + FQ 已成功启用"
else
    warn "BBR + FQ 未完全启用：CC=$CURRENT_CC QDISC=$CURRENT_QDISC"
fi


# ============================================================
# 11. Hysteria2 UDP 端口跳跃 NAT
# ============================================================

log "配置 UDP ${HOP_START}-${HOP_END} NAT 转发"

IFACE="$(
    ip -4 route get 1.1.1.1 |
    awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}'
)"

[[ -n "$IFACE" ]] || die "无法识别 IPv4 网卡"

[[ "$IFACE" =~ ^[A-Za-z0-9_.:-]+$ ]] ||
    die "网卡名称不合法"

echo "IPv4 网卡：$IFACE"

cat > "${CONFIG_DIR}/hy2-hop.nft" <<EOF
table inet singbox_hy2hop {
  chain prerouting {
    type nat hook prerouting priority dstnat; policy accept;
    iifname "${IFACE}" udp dport ${HOP_START}-${HOP_END} redirect to :${HY2_PORT}
  }
}
EOF

# 先检查规则语法，不清空任何现有规则
nft -c -f "${CONFIG_DIR}/hy2-hop.nft"

cat > /usr/local/sbin/sing-box-hop-up <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail

if nft list table inet singbox_hy2hop >/dev/null 2>&1; then
    exit 0
fi

nft -f ${CONFIG_DIR}/hy2-hop.nft
EOF

cat > /usr/local/sbin/sing-box-hop-down <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail

nft delete table inet singbox_hy2hop 2>/dev/null || true
EOF

chmod 0755 \
    /usr/local/sbin/sing-box-hop-up \
    /usr/local/sbin/sing-box-hop-down

# 独立 systemd 服务，负责开机恢复 NAT 规则
cat > /etc/systemd/system/sing-box-hop.service <<'EOF'
[Unit]
Description=sing-box Hysteria2 UDP Port Hopping NAT
Wants=network-online.target
After=network-online.target nftables.service sing-box.service
Requires=sing-box.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/sing-box-hop-up
ExecStop=/usr/local/sbin/sing-box-hop-down

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload

# ============================================================
# 12. 生成 Mihomo 单行节点
# ============================================================

log "生成 Mihomo YAML"

CERT_FP="$(
    openssl x509 -noout -fingerprint -sha256 \
    -inform pem -in "${CERT_DIR}/server.crt" |
    cut -d= -f2
)"

cat > "$CLIENT_FILE" <<EOF
proxies:
  - {name: '🇸🇬 vless', type: vless, server: ${PUBLIC_IP}, port: ${VLESS_PORT}, uuid: ${UUID}, network: tcp, udp: true, tls: true, flow: xtls-rprx-vision, servername: ${VLESS_SNI}, client-fingerprint: chrome, reality-opts: {public-key: ${PUBLIC_KEY}, short-id: ${SHORT_ID}}}
  - {name: '🇸🇬 hysteria2', type: hysteria2, server: ${PUBLIC_IP}, port: ${HY2_PORT}, password: ${HY2_PASSWORD}, up: ${CLIENT_UP_MBPS}, down: ${CLIENT_DOWN_MBPS}, obfs: salamander, obfs-password: ${OBFS_PASSWORD}, sni: ${HY2_SNI}, skip-cert-verify: true, fingerprint: ${CERT_FP}, alpn: [h3]}
  - {name: '🇸🇬 hysteria2-hop', type: hysteria2, server: ${PUBLIC_IP}, port: ${HY2_PORT}, ports: ${HOP_START}-${HOP_END}, hop-interval: ${HOP_INTERVAL}, password: ${HY2_PASSWORD}, up: ${CLIENT_UP_MBPS}, down: ${CLIENT_DOWN_MBPS}, obfs: salamander, obfs-password: ${OBFS_PASSWORD}, sni: ${HY2_SNI}, skip-cert-verify: true, fingerprint: ${CERT_FP}, alpn: [h3]}
EOF

chmod 0600 "$CLIENT_FILE"

# ============================================================
# 13. 启动服务
# ============================================================

log "启动 sing-box"

systemctl enable --now sing-box

if ! systemctl is-active --quiet sing-box; then
    journalctl -u sing-box -n 80 --no-pager
    die "sing-box 启动失败"
fi

log "启用 UDP 端口跳跃"

systemctl enable --now sing-box-hop

systemctl is-active --quiet sing-box-hop ||
    die "端口跳跃 NAT 服务启动失败"

# ============================================================
# 14. 最终检查
# ============================================================

log "最终检查"

echo "---- 监听端口 ----"
ss -lntup | grep -E ':(443)([[:space:]]|$)' || true

echo
echo "---- NAT 规则 ----"
nft list table inet singbox_hy2hop

echo
echo "---- BBR / FQ ----"
sysctl net.ipv4.tcp_congestion_control
sysctl net.core.default_qdisc

echo
echo "---- UDP 缓冲区 ----"
sysctl net.core.rmem_max
sysctl net.core.wmem_max

echo
echo "---- Swap ----"
swapon --show

echo
echo "---- Mihomo 配置 ----"
echo "$CLIENT_FILE"

if command -v ufw >/dev/null 2>&1 &&
   ufw status 2>/dev/null | grep -q '^Status: active'; then
    warn "UFW 已启用，请确认 UDP 443 未被拦截。脚本没有修改防火墙规则。"
fi

echo
echo "=========================================="
echo "部署完成：服务端就绪"
echo "客户端配置：cat ${CLIENT_FILE}"
echo "Hysteria2 服务端带宽：${HY2_UP_MBPS}/${HY2_DOWN_MBPS} Mbps"
echo "Mihomo HY2 默认带宽：${CLIENT_UP_MBPS}/${CLIENT_DOWN_MBPS} Mbps"
echo "Hysteria2 Hop：UDP ${HOP_START}-${HOP_END}，间隔 ${HOP_INTERVAL} 秒"
echo "=========================================="
echo "注意：服务端就绪不代表客户端连接已经验证。"
