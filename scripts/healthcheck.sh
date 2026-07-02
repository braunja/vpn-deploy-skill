#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"

source "${SCRIPT_DIR}/utils.sh"

# Load env
[ -f "${SKILL_DIR}/env.sh" ] && source "${SKILL_DIR}/env.sh"

require_env "VPS_IP"
require_env "VPS_PASSWORD"

echo ""
echo "================================================"
echo "  VPN 健康检查"
echo "  VPS: ${VPS_IP}:${VPS_SSH_PORT:-22}"
echo "  时间: $(date '+%Y-%m-%d %H:%M:%S')"
echo "================================================"
echo ""

# 1. SSH connectivity
log_info "SSH 连接..."
if ssh_vps "echo OK" | grep -q "OK"; then
    log_ok "SSH 连接正常"
else
    log_error "SSH 连接失败"
    exit 1
fi

# 2. Xray status
log_info "Xray 服务状态..."
XRAY_STATUS=$(ssh_vps "systemctl is-active xray 2>/dev/null || echo inactive")
if [ "$XRAY_STATUS" = "active" ]; then
    log_ok "Xray 运行中"
else
    log_warn "Xray 未运行，尝试启动..."
    ssh_vps "systemctl restart xray 2>/dev/null || service xray restart 2>/dev/null || true"
    sleep 2
    XRAY_STATUS=$(ssh_vps "systemctl is-active xray 2>/dev/null || echo inactive")
    if [ "$XRAY_STATUS" = "active" ]; then
        log_ok "Xray 已重新启动"
    else
        log_error "Xray 启动失败，请检查配置"
    fi
fi

# 3. BBR status
log_info "BBR 状态..."
BBR_STATUS=$(ssh_vps "sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print \$3}'")
if [ "$BBR_STATUS" = "bbr" ]; then
    log_ok "BBR 已启用"
else
    log_warn "BBR 未启用，当前: ${BBR_STATUS:-未知}"
fi

# 4. Kernel buffer
log_info "内核缓冲区..."
RMEM=$(ssh_vps "sysctl -n net.core.rmem_max 2>/dev/null || echo 0")
if [ "$RMEM" -ge 2097152 ]; then
    log_ok "内核缓冲区: $(echo "$RMEM" | awk '{printf "%.1f MB", $1/1048576}')"
else
    log_warn "内核缓冲区较小: ${RMEM} bytes"
fi

# 5. Port listening
log_info "端口监听..."
PORTS=$(ssh_vps "ss -tlnp | grep -E 'xray|v2ray' | head -10" 2>/dev/null || true)
if [ -n "$PORTS" ]; then
    PORT_COUNT=$(echo "$PORTS" | wc -l)
    log_ok "Xray 监听端口数: ${PORT_COUNT}"
    echo "$PORTS" | while read -r line; do
        PORT=$(echo "$line" | awk '{print $4}' | awk -F: '{print $NF}')
        echo "  - 端口 ${PORT}"
    done
else
    log_warn "未检测到 Xray 监听端口"
fi

# 6. DNS
log_info "DNS 配置..."
DNS=$(ssh_vps "cat /etc/resolv.conf 2>/dev/null | grep nameserver | head -3" 2>/dev/null || true)
if echo "$DNS" | grep -q "1.1.1.1"; then
    log_ok "DNS: Cloudflare 1.1.1.1"
else
    log_warn "DNS 非 Cloudflare:"
    echo "$DNS" | while read -r line; do echo "  $line"; done
fi

# 7. Disk usage
log_info "磁盘使用..."
DISK=$(ssh_vps "df -h / | tail -1 | awk '{print \$5 \" (\" \$3 \"/\" \$2 \")\"}'" 2>/dev/null || true)
log_ok "磁盘: ${DISK}"

# 8. Memory
log_info "内存使用..."
MEM=$(ssh_vps "free -h | grep Mem | awk '{print \$3 \"/\" \$2}'" 2>/dev/null || true)
log_ok "内存: ${MEM}"

# 9. Load average
LOAD=$(ssh_vps "cat /proc/loadavg | awk '{print \$1\", \"\$2\", \"\$3}'" 2>/dev/null || true)
log_ok "负载: ${LOAD}"

echo ""
echo "================================================"
echo "  ✅ 健康检查完成"
echo "================================================"
