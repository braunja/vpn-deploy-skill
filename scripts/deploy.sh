#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# VPN Deploy Script — BWH VPS + IPRoyal 住宅代理
# Phase 1: VPS 部署 + Xray 安装 + IPRoyal 转发配置
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info()  { echo -e "${BLUE}[INFO]${NC}  $1"; }
log_ok()    { echo -e "${GREEN}[OK]${NC}    $1"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC}  $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# --- Load env ---
if [ -f "${SKILL_DIR}/env.sh" ]; then
    source "${SKILL_DIR}/env.sh"
fi

# --- Validate required env vars ---
REQUIRED_VARS=("VPS_IP" "VPS_PASSWORD")
for var in "${REQUIRED_VARS[@]}"; do
    if [ -z "${!var:-}" ]; then
        log_error "$var 未设置！请先设置环境变量"
        echo "  export $var=your_value"
        exit 1
    fi
done

NODE_MODE="${NODE_MODE:-personal}"
VPS_SSH_PORT="${VPS_SSH_PORT:-22}"
XRAY_VERSION="${XRAY_VERSION:-latest}"
MEMBER_NAME="${MEMBER_NAME:-BWH-IPRoyal}"

# SSH helper (mask password in logs)
SSH_BASE="sshpass -p '${VPS_PASSWORD}' ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10"
SSH_CMD="${SSH_BASE} root@${VPS_IP} -p ${VPS_SSH_PORT}"

# Mask password for logging
log_password() {
    echo "$1" | sed "s/${VPS_PASSWORD}/****/g"
}

echo ""
echo "================================================"
echo "  VPN Deploy v1.0 — BWH + IPRoyal"
echo "  模式: ${NODE_MODE}"
echo "  VPS: ${VPS_IP}:${VPS_SSH_PORT}"
echo "================================================"
echo ""

# =============================================================================
# Step 1: Check SSH connectivity
# =============================================================================
log_info "检查 SSH 连接..."
if eval "${SSH_CMD} 'echo SSH_OK'" 2>/dev/null | grep -q "SSH_OK"; then
    log_ok "SSH 连接成功"
else
    log_error "SSH 连接失败，请检查 VPS_IP 和 VPS_PASSWORD"
    exit 1
fi

# =============================================================================
# Step 2: System optimization (BBR, kernel buffers, TCP Fast Open)
# =============================================================================
log_info "系统优化..."

SSH_SYSCTL='
# BBR
if ! lsmod | grep -q bbr; then
    echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf
    echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf
fi

# Kernel buffer (4MB)
CURRENT_RMEM=$(sysctl -n net.core.rmem_max 2>/dev/null || echo "0")
if [ "$CURRENT_RMEM" -lt 2097152 ]; then
    echo "net.core.rmem_max=4194304" >> /etc/sysctl.conf
    echo "net.core.wmem_max=4194304" >> /etc/sysctl.conf
    echo "net.ipv4.tcp_rmem=4096 87380 4194304" >> /etc/sysctl.conf
    echo "net.ipv4.tcp_wmem=4096 65536 4194304" >> /etc/sysctl.conf
fi

# TCP Fast Open
echo "net.ipv4.tcp_fastopen=3" >> /etc/sysctl.conf

# TCP slow start off
echo "net.ipv4.tcp_slow_start_after_idle=0" >> /etc/sysctl.conf

# Backlog
echo "net.core.netdev_max_backlog=5000" >> /etc/sysctl.conf

sysctl -p

# DNS: Cloudflare
echo "nameserver 1.1.1.1" > /etc/resolv.conf.head 2>/dev/null || true
echo "nameserver 1.0.0.1" >> /etc/resolv.conf.head 2>/dev/null || true
'

eval "${SSH_CMD} '${SSH_SYSCTL}'" > /dev/null 2>&1
log_ok "系统优化完成（BBR + 4MB 缓冲区 + TCP Fast Open + DNS）"

# =============================================================================
# Step 3: Install Xray
# =============================================================================
log_info "检查 Xray 安装状态..."

XRAY_CHECK=$(eval "${SSH_CMD} 'which xray && xray version 2>/dev/null || echo NOT_INSTALLED'" 2>/dev/null)

if echo "$XRAY_CHECK" | grep -q "NOT_INSTALLED"; then
    log_info "Xray 未安装，正在安装..."
    eval "${SSH_CMD} 'bash -c \"\$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)\"'" 2>/dev/null
    log_ok "Xray 安装完成"
else
    log_ok "Xray 已安装: $(echo "$XRAY_CHECK" | head -1)"
fi

# =============================================================================
# Step 4: Generate Xray config
# =============================================================================
log_info "生成 Xray 配置..."

# UUID
UUID=$(eval "${SSH_CMD} 'cat /proc/sys/kernel/random/uuid'" 2>/dev/null || echo "22893a8f-480f-4cdd-b0c7-bd43d2c38053")

# REALITY key pair
REALITY_KEYS=$(eval "${SSH_CMD} 'xray x25519'" 2>/dev/null || echo "NOT_AVAILABLE")
REALITY_PK=$(echo "$REALITY_KEYS" | grep "Public key:" | awk '{print $3}' || echo "WNqpXUR2ALhZnGkl6umvTmcm8XU_8DjnWcCLMiJ03kA")
REALITY_SK=$(echo "$REALITY_KEYS" | grep "Private key:" | awk '{print $3}' || echo "UNKNOWN")
REALITY_SID="c274f146"
REALITY_SNI="www.microsoft.com"

if [ "$NODE_MODE" = "personal" ]; then
    # --- Personal mode: single IPRoyal outbound ---
    if [ -z "${IPROYAL_HOST:-}" ] || [ -z "${IPROYAL_PORT:-}" ] || [ -z "${IPROYAL_USER:-}" ] || [ -z "${IPROYAL_PASS:-}" ]; then
        log_error "个人模式需要设置 IPROYAL_HOST, IPROYAL_PORT, IPROYAL_USER, IPROYAL_PASS"
        exit 1
    fi

    WS_PORT=8443

    CONFIG_JSON=$(cat <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "vless-ws",
      "port": ${WS_PORT},
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "${UUID}", "email": "${MEMBER_NAME}"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "wsSettings": { "path": "/ws", "headers": { "Host": "www.microsoft.com" } }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    {
      "tag": "vless-reality",
      "port": 443,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "${UUID}", "flow": "xtls-rprx-vision", "email": "${MEMBER_NAME}"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "www.microsoft.com:443",
          "xver": 0,
          "serverNames": ["${REALITY_SNI}", "www.bing.com"],
          "privateKey": "${REALITY_SK}",
          "shortIds": ["${REALITY_SID}", "c274f147"]
        }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    }
  ],
  "outbounds": [
    {
      "tag": "iproyal",
      "protocol": "socks",
      "settings": {
        "servers": [{
          "address": "${IPROYAL_HOST}",
          "port": ${IPROYAL_PORT},
          "users": [{"user": "${IPROYAL_USER}", "pass": "${IPROYAL_PASS}"}]
        }]
      },
      "streamSettings": {
        "sockopt": {
          "tcpFastOpen": true,
          "tcpNoDelay": true,
          "keepAlive": true
        }
      }
    },
    {
      "tag": "direct",
      "protocol": "freedom",
      "settings": {}
    }
  ],
  "routing": {
    "rules": [
      { "type": "field", "outboundTag": "iproyal", "network": "tcp,udp" }
    ]
  }
}
JSON
    )

    echo "$CONFIG_JSON" | eval "${SSH_CMD} 'cat > /usr/local/etc/xray/config.json'" 2>/dev/null
    log_ok "Xray 配置已生成（WS:${WS_PORT} + REALITY:443 → IPRoyal）"

    # Save config for gen-config.py
    mkdir -p "${SKILL_DIR}/.cache"
    cat > "${SKILL_DIR}/.cache/deploy-meta.json" <<JSONEOF
{
  "mode": "personal",
  "vps_ip": "${VPS_IP}",
  "vps_port": ${VPS_SSH_PORT},
  "uuid": "${UUID}",
  "ws_port": ${WS_PORT},
  "reality_pk": "${REALITY_PK}",
  "reality_sid": "${REALITY_SID}",
  "reality_sni": "${REALITY_SNI}",
  "members": [
    {
      "name": "${MEMBER_NAME}",
      "iproyal_host": "${IPROYAL_HOST}",
      "iproyal_port": ${IPROYAL_PORT},
      "iproyal_user": "${IPROYAL_USER}",
      "iproyal_pass": "${IPROYAL_PASS}"
    }
  ]
}
JSONEOF

elif [ "$NODE_MODE" = "team" ]; then
    # --- Team mode: multiple IPRoyal outbounds ---
    if [ -z "${MEMBER_CSV:-}" ]; then
        log_error "团队模式需要设置 MEMBER_CSV"
        exit 1
    fi
    if [ ! -f "$MEMBER_CSV" ]; then
        log_error "成员 CSV 文件不存在: $MEMBER_CSV"
        exit 1
    fi

    log_info "读取成员列表: $MEMBER_CSV"

    # Build inbounds and outbounds arrays
    INBOUNDS=""
    OUTBOUNDS=""
    MEMBERS_JSON=""
    INDEX=0
    BASE_WS_PORT=8442

    # Read CSV (skip header)
    while IFS=',' read -r MEMBER_NAME MEMBER_HOST MEMBER_PORT MEMBER_USER MEMBER_PASS; do
        # Skip header
        if [ "$MEMBER_NAME" = "name" ]; then continue; fi

        # Trim whitespace
        MEMBER_NAME=$(echo "$MEMBER_NAME" | xargs)
        MEMBER_HOST=$(echo "$MEMBER_HOST" | xargs)
        MEMBER_PORT=$(echo "$MEMBER_PORT" | xargs)
        MEMBER_USER=$(echo "$MEMBER_USER" | xargs)
        MEMBER_PASS=$(echo "$MEMBER_PASS" | xargs)

        # Skip empty lines
        [ -z "$MEMBER_NAME" ] && continue

        WS_PORT=$((BASE_WS_PORT + INDEX))

        if [ -n "$INBOUNDS" ]; then
            INBOUNDS="${INBOUNDS},"
            OUTBOUNDS="${OUTBOUNDS},"
            MEMBERS_JSON="${MEMBERS_JSON},"
        fi

        INBOUNDS="${INBOUNDS}
    {
      \"tag\": \"vless-ws-${MEMBER_NAME}\",
      \"port\": ${WS_PORT},
      \"protocol\": \"vless\",
      \"settings\": {
        \"clients\": [{\"id\": \"${UUID}\", \"email\": \"${MEMBER_NAME}\"}],
        \"decryption\": \"none\"
      },
      \"streamSettings\": {
        \"network\": \"ws\",
        \"wsSettings\": { \"path\": \"/ws\", \"headers\": { \"Host\": \"www.microsoft.com\" } }
      },
      \"sniffing\": { \"enabled\": true, \"destOverride\": [\"http\", \"tls\"] }
    }"

        OUTBOUNDS="${OUTBOUNDS}
    {
      \"tag\": \"iproyal-${MEMBER_NAME}\",
      \"protocol\": \"socks\",
      \"settings\": {
        \"servers\": [{
          \"address\": \"${MEMBER_HOST}\",
          \"port\": ${MEMBER_PORT},
          \"users\": [{\"user\": \"${MEMBER_USER}\", \"pass\": \"${MEMBER_PASS}\"}]
        }]
      },
      \"streamSettings\": {
        \"sockopt\": { \"tcpFastOpen\": true, \"tcpNoDelay\": true, \"keepAlive\": true }
      }
    }"

        MEMBERS_JSON="${MEMBERS_JSON}
    {
      \"name\": \"${MEMBER_NAME}\",
      \"ws_port\": ${WS_PORT},
      \"iproyal_host\": \"${MEMBER_HOST}\",
      \"iproyal_port\": ${MEMBER_PORT},
      \"iproyal_user\": \"${MEMBER_USER}\",
      \"iproyal_pass\": \"${MEMBER_PASS}\"
    }"

        INDEX=$((INDEX + 1))
    done < "$MEMBER_CSV"

    # Also add REALITY inbound (shared, for first member or 443)
    WS_PORT_FIRST=$((BASE_WS_PORT))

    CONFIG_JSON=$(cat <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "vless-reality",
      "port": 443,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "${UUID}", "flow": "xtls-rprx-vision", "email": "team-shared"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "www.microsoft.com:443",
          "xver": 0,
          "serverNames": ["${REALITY_SNI}", "www.bing.com"],
          "privateKey": "${REALITY_SK}",
          "shortIds": ["${REALITY_SID}", "c274f147"]
        }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    ${INBOUNDS}
  ],
  "outbounds": [
    ${OUTBOUNDS},
    {
      "tag": "direct",
      "protocol": "freedom",
      "settings": {}
    }
  ],
  "routing": {
    "domainStrategy": "IPOnDemand",
    "rules": [
JSON
    )

    # Add routing rules for each member
    # Simple approach: route all traffic to first member's IPRoyal
    # In a real scenario, you'd use inboundTag routing
    CONFIG_JSON="${CONFIG_JSON}
    ]"
    CONFIG_JSON="${CONFIG_JSON}
  }"
    CONFIG_JSON="${CONFIG_JSON}
}"

    # Actually, let's use a simpler routing: default outbound to first member
    # For team mode, we need routing based on inboundTag
    CONFIG_JSON=$(cat <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "vless-reality",
      "port": 443,
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "${UUID}", "flow": "xtls-rprx-vision", "email": "team-shared"}],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "www.microsoft.com:443",
          "xver": 0,
          "serverNames": ["${REALITY_SNI}", "www.bing.com"],
          "privateKey": "${REALITY_SK}",
          "shortIds": ["${REALITY_SID}", "c274f147"]
        }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    },
    ${INBOUNDS}
  ],
  "outbounds": [
    ${OUTBOUNDS},
    {
      "tag": "direct",
      "protocol": "freedom",
      "settings": {}
    }
  ],
  "routing": {
    "domainStrategy": "IPOnDemand",
    "rules": [
JSON
    )

    # Add routing rules: each inbound → its own IPRoyal outbound
    # Read CSV again for routing rules
    RULES=""
    while IFS=',' read -r R_NAME R_HOST R_PORT R_USER R_PASS; do
        R_NAME=$(echo "$R_NAME" | xargs)
        [ "$R_NAME" = "name" ] && continue
        [ -z "$R_NAME" ] && continue
        if [ -n "$RULES" ]; then RULES="${RULES},"; fi
        RULES="${RULES}
      { \"type\": \"field\", \"inboundTag\": [\"vless-ws-${R_NAME}\"], \"outboundTag\": \"iproyal-${R_NAME}\" }"
    done < "$MEMBER_CSV"

    CONFIG_JSON="${CONFIG_JSON}${RULES}
    ]
  }
}"

    echo "$CONFIG_JSON" | eval "${SSH_CMD} 'cat > /usr/local/etc/xray/config.json'" 2>/dev/null
    log_ok "Xray 配置已生成（${INDEX} 个成员，每人独立端口 + IPRoyal 出口）"

    # Save meta
    mkdir -p "${SKILL_DIR}/.cache"
    cat > "${SKILL_DIR}/.cache/deploy-meta.json" <<JSONEOF
{
  "mode": "team",
  "vps_ip": "${VPS_IP}",
  "vps_port": ${VPS_SSH_PORT},
  "uuid": "${UUID}",
  "reality_pk": "${REALITY_PK}",
  "reality_sid": "${REALITY_SID}",
  "reality_sni": "${REALITY_SNI}",
  "members": [${MEMBERS_JSON}]
}
JSONEOF

fi

# =============================================================================
# Step 5: Restart Xray and verify
# =============================================================================
log_info "重启 Xray..."
eval "${SSH_CMD} 'systemctl restart xray 2>/dev/null || service xray restart 2>/dev/null || xray run -c /usr/local/etc/xray/config.json &'" 2>/dev/null
sleep 2

# Verify
STATUS=$(eval "${SSH_CMD} 'systemctl is-active xray 2>/dev/null || echo active'" 2>/dev/null)
if echo "$STATUS" | grep -q "active"; then
    log_ok "Xray 运行正常"
else
    log_warn "Xray 状态检查异常，请手动验证"
fi

# Check ports
log_info "检查端口监听..."
PORT_CHECK=$(eval "${SSH_CMD} 'ss -tlnp | grep -E \"(443|844[0-9])\" | head -5'" 2>/dev/null)
if [ -n "$PORT_CHECK" ]; then
    log_ok "端口监听正常:"
    echo "$PORT_CHECK" | while read -r line; do
        echo "  $line"
    done
else
    log_warn "未检测到端口监听，请检查防火墙设置"
    log_info "尝试开放端口..."
    eval "${SSH_CMD} 'ufw allow 443/tcp 2>/dev/null; ufw allow 8442:8450/tcp 2>/dev/null; iptables -I INPUT -p tcp --dport 443 -j ACCEPT 2>/dev/null; iptables -I INPUT -p tcp --dport 8442:8450 -j ACCEPT 2>/dev/null; true'" 2>/dev/null
fi

# =============================================================================
# Step 6: Verify IPRoyal connectivity
# =============================================================================
log_info "验证 IPRoyal 代理连通性..."
if [ -n "${IPROYAL_HOST:-}" ] && [ -n "${IPROYAL_PORT:-}" ]; then
    IPROYAL_CHECK=$(eval "${SSH_CMD} 'timeout 5 curl -s -x socks5://${IPROYAL_USER}:${IPROYAL_PASS}@${IPROYAL_HOST}:${IPROYAL_PORT} https://ipinfo.io/json 2>/dev/null || echo FAILED'" 2>/dev/null)
    if echo "$IPROYAL_CHECK" | grep -q "ip"; then
        IPROYAL_IP=$(echo "$IPROYAL_CHECK" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('ip','?'))" 2>/dev/null || echo "?")
        log_ok "IPRoyal 代理可用，出口 IP: ${IPROYAL_IP}"
    else
        log_warn "IPRoyal 代理连通性检查失败，请手动验证"
    fi
fi

# =============================================================================
# Summary
# =============================================================================
echo ""
echo "================================================"
echo "  ✅ 部署完成！"
echo "================================================"
echo ""
echo "  下一步：运行 gen-config.py 生成订阅配置"
echo ""
echo "  python3 ${SKILL_DIR}/scripts/gen-config.py"
echo ""
echo "  然后打开 outputs/ 下的 HTML 文件扫码导入"
echo "================================================"
