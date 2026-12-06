#!/usr/bin/env bash
set -u

CONFIG="/etc/sing-box/config.json"
PASS=0
WARN=0
FAIL=0

ok()   { echo -e "\033[32m[通过]\033[0m $*"; PASS=$((PASS+1)); }
warn() { echo -e "\033[33m[警告]\033[0m $*"; WARN=$((WARN+1)); }
fail() { echo -e "\033[31m[失败]\033[0m $*"; FAIL=$((FAIL+1)); }

echo "========== sing-box 重启后最终巡检 =========="
echo "时间：$(date '+%F %T %Z')"
echo

# 1. 配置文件
echo "========== 1. sing-box 配置 =========="

if [[ -f "$CONFIG" ]]; then
    ok "配置文件存在"

    if sing-box check -c "$CONFIG" >/dev/null 2>&1; then
        ok "sing-box 配置校验通过"
    else
        fail "sing-box 配置校验失败"
        sing-box check -c "$CONFIG"
    fi

    if grep -q '"ignore_client_bandwidth"' "$CONFIG"; then
        fail "仍然存在 ignore_client_bandwidth"
    else
        ok "未配置 ignore_client_bandwidth"
    fi

    grep -q '"up_mbps": 240' "$CONFIG" \
        && ok "服务端上传带宽 240 Mbps" \
        || fail "服务端上传带宽不是预期的 240 Mbps"

    grep -q '"down_mbps": 240' "$CONFIG" \
        && ok "服务端下载带宽 240 Mbps" \
        || fail "服务端下载带宽不是预期的 240 Mbps"

    grep -q '"listen_port": 443' "$CONFIG" \
        && ok "配置包含 443 监听端口" \
        || fail "未找到预期的 443 监听端口"

    grep -q '"type": "vless"' "$CONFIG" \
        && ok "VLESS 入站存在" \
        || fail "未找到 VLESS 入站"

    grep -q '"type": "hysteria2"' "$CONFIG" \
        && ok "Hysteria2 入站存在" \
        || fail "未找到 Hysteria2 入站"
else
    fail "配置文件不存在"
fi
echo

# 2. systemd 服务
echo "========== 2. 服务状态 =========="

for svc in sing-box sing-box-hop; do
    if systemctl is-active --quiet "$svc"; then
        ok "$svc 正在运行"
    else
        fail "$svc 未运行"
        systemctl --no-pager --full status "$svc" | tail -10
    fi

    if systemctl is-enabled --quiet "$svc"; then
        ok "$svc 已设置开机启动"
    else
        fail "$svc 未设置开机启动"
    fi
done
echo

# 3. 端口监听
echo "========== 3. 端口监听 =========="

ss -lntH 'sport = :443' | grep -q . \
    && ok "TCP 443 正在监听" \
    || fail "TCP 443 未监听"

ss -lnuH 'sport = :443' | grep -q . \
    && ok "UDP 443 正在监听" \
    || fail "UDP 443 未监听"

echo "-- TCP 443 --"
ss -lntp 'sport = :443'
echo "-- UDP 443 --"
ss -lnup 'sport = :443'
echo

# 4. Hysteria2 端口跳跃
echo "========== 4. Hysteria2 Hop =========="

if nft list table inet singbox_hy2hop >/dev/null 2>&1; then
    ok "nftables 跳跃表存在"

    if nft list table inet singbox_hy2hop |
        grep -Eq 'udp dport 50000-51000 redirect to :443'; then
        ok "UDP 50000-51000 转发到 UDP 443"
    else
        fail "端口跳跃规则不符合预期"
    fi

    nft list table inet singbox_hy2hop
else
    fail "nftables 跳跃表不存在"
fi
echo

# 5. 网络参数
echo "========== 5. 网络优化 =========="

CC=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo unknown)
QDISC=$(sysctl -n net.core.default_qdisc 2>/dev/null || echo unknown)
SWAPPINESS=$(sysctl -n vm.swappiness 2>/dev/null || echo unknown)
RBUF=$(sysctl -n net.core.rmem_max 2>/dev/null || echo 0)
WBUF=$(sysctl -n net.core.wmem_max 2>/dev/null || echo 0)

[[ "$CC" == "bbr" ]] \
    && ok "TCP 拥塞控制为 BBR" \
    || fail "TCP 拥塞控制异常：$CC"

[[ "$QDISC" == "fq" ]] \
    && ok "默认队列算法为 FQ" \
    || fail "默认队列算法异常：$QDISC"

[[ "$SWAPPINESS" == "10" ]] \
    && ok "swappiness 为 10" \
    || warn "swappiness 当前为 $SWAPPINESS"

(( RBUF >= 16777216 )) \
    && ok "接收缓冲区符合预期" \
    || warn "rmem_max=$RBUF"

(( WBUF >= 16777216 )) \
    && ok "发送缓冲区符合预期" \
    || warn "wmem_max=$WBUF"

echo

# 6. Swap
echo "========== 6. Swap =========="

SWAP_TOTAL=$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)

if (( SWAP_TOTAL >= 1800000 )); then
    ok "Swap 容量约 2GB"
else
    fail "Swap 容量不足 2GB"
fi

if swapon --show | grep -q '/swapfile'; then
    ok "/swapfile 已启用"
else
    fail "/swapfile 未启用"
fi

free -h
swapon --show
echo

# 7. 证书
echo "========== 7. Hysteria2 证书 =========="

CERT=$(sed -n 's/.*"certificate_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$CONFIG" | head -1)
KEY=$(sed -n 's/.*"key_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$CONFIG" | head -1)

if [[ -n "$CERT" && -f "$CERT" ]]; then
    ok "证书文件存在：$CERT"

    if openssl x509 -in "$CERT" -noout -checkend 2592000 >/dev/null 2>&1; then
        ok "证书至少还有 30 天有效期"
    else
        fail "证书无效或将在 30 天内过期"
    fi

    openssl x509 -in "$CERT" -noout -subject -dates -fingerprint -sha256
else
    fail "证书文件不存在或路径读取失败"
fi

if [[ -n "$KEY" && -f "$KEY" ]]; then
    ok "证书私钥文件存在"

    if diff <(openssl x509 -in "$CERT" -pubkey -noout 2>/dev/null) \
             <(openssl pkey -in "$KEY" -pubout 2>/dev/null) >/dev/null; then
        ok "证书与私钥匹配"
    else
        fail "证书与私钥不匹配"
    fi

    PERM=$(stat -c '%a' "$KEY")
    [[ "$PERM" == "600" ]] \
        && ok "私钥权限为 600" \
        || warn "私钥权限为 $PERM，建议检查"
else
    fail "证书私钥不存在"
fi
echo

# 8. 防火墙
echo "========== 8. 防火墙 =========="

if command -v ufw >/dev/null 2>&1; then
    UFW_STATUS=$(ufw status 2>/dev/null | head -1)

    if [[ "$UFW_STATUS" == "Status: active" ]]; then
        warn "UFW 已启用，请确认相关端口规则"
    elif [[ "$UFW_STATUS" == "Status: inactive" ]]; then
        ok "UFW 未启用"
    else
        warn "无法识别 UFW 状态：$UFW_STATUS"
    fi
else
    ok "未安装 UFW"
fi
echo

# 9. 开机启动与最近启动时间
echo "========== 9. 系统启动信息 =========="

echo "本次启动时间：$(uptime -s)"
echo "运行时间：$(uptime -p)"

echo
echo "========== 巡检汇总 =========="
echo "通过：$PASS"
echo "警告：$WARN"
echo "失败：$FAIL"

if (( FAIL == 0 && WARN == 0 )); then
    echo -e "\033[32m最终结果：全部检查通过，可以断开 SSH。\033[0m"
    exit 0
elif (( FAIL == 0 )); then
    echo -e "\033[33m最终结果：无失败项，但存在警告，请确认后再结束。\033[0m"
    exit 0
else
    echo -e "\033[31m最终结果：存在失败项，请先排查。\033[0m"
    exit 1
fi
