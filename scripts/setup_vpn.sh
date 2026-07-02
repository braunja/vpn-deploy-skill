#!/bin/bash
# ============================================================
# setup_vpn.sh - Automate Xray + IPRoyal VPN deployment on VPS
# ============================================================
# Usage:
#   Personal mode:
#     ./setup_vpn.sh --vps-ip <IP> --vps-password <PASS> \
#       --proxy-host <HOST> --proxy-port <PORT> \
#       --proxy-user <USER> --proxy-pass <PASS>
#
#   Team mode:
#     ./setup_vpn.sh --vps-ip <IP> --vps-password <PASS> \
#       --proxy-host <HOST> --mode team \
#       --team-members "alice:12324,bob:12325"
#
# Required: sshpass, curl, xray (for key generation)
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GEN_CONFIG="${SCRIPT_DIR}/gen_config.py"
OUTPUT_DIR="/tmp/vpn-deploy-$$"

# Defaults
VPS_PORT=22
MODE="personal"
TEAM_MEMBERS=""

# Parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --vps-ip) VPS_IP="$2"; shift 2 ;;
    --vps-port) VPS_PORT="$2"; shift 2 ;;
    --vps-password) VPS_PASS="$2"; shift 2 ;;
    --proxy-host) PROXY_HOST="$2"; shift 2 ;;
    --proxy-port) PROXY_PORT="$2"; shift 2 ;;
    --proxy-user) PROXY_USER="$2"; shift 2 ;;
    --proxy-pass) PROXY_PASS="$2"; shift 2 ;;
    --mode) MODE="$2"; shift 2 ;;
    --team-members) TEAM_MEMBERS="$2"; shift 2 ;;
    --help|-h)
      echo "Usage: $0 --vps-ip <IP> --vps-password <PASS> --proxy-host <HOST> ..."
      exit 0 ;;
    *) echo "Unknown: $1"; exit 1 ;;
  esac
done

# Validate
for var in VPS_IP VPS_PASS PROXY_HOST; do
  if [ -z "${!var:-}" ]; then echo "Error: $var is required"; exit 1; fi
done
if [ "$MODE" = "personal" ] && [ -z "${PROXY_PORT:-}" ]; then
  echo "Error: --proxy-port is required for personal mode"
  exit 1
fi
if [ "$MODE" = "personal" ] && [ -z "${PROXY_USER:-}" ]; then
  echo "Error: --proxy-user is required for personal mode"
  exit 1
fi
if [ "$MODE" = "personal" ] && [ -z "${PROXY_PASS:-}" ]; then
  echo "Error: --proxy-pass is required for personal mode"
  exit 1
fi
if [ "$MODE" = "team" ] && [ -z "$TEAM_MEMBERS" ]; then
  echo "Error: --team-members required for team mode"
  exit 1
fi

SSH_CMD="sshpass -p '${VPS_PASS}' ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 root@${VPS_IP} -p ${VPS_PORT}"
SCP_CMD="sshpass -p '${VPS_PASS}' scp -o StrictHostKeyChecking=no -P ${VPS_PORT}"

echo "============================================"
echo "  VPN 部署脚本 v1.0"
echo "  VPS: ${VPS_IP}:${VPS_PORT}"
echo "  代理: ${PROXY_HOST}"
echo "  模式: ${MODE}"
echo "============================================"
echo ""

# Step 1: Generate config
echo "📝 [1/6] 生成 Xray 配置..."
mkdir -p "$OUTPUT_DIR"

GEN_ARGS=(
  --vps-ip "$VPS_IP"
  --proxy-host "$PROXY_HOST"
  --proxy-port "${PROXY_PORT:-0}"
  --proxy-user "${PROXY_USER:-}"
  --proxy-pass "${PROXY_PASS:-}"
  --mode "$MODE"
  --output-dir "$OUTPUT_DIR"
)
if [ -n "$TEAM_MEMBERS" ]; then
  GEN_ARGS+=(--team-members "$TEAM_MEMBERS")
fi

python3 "$GEN_CONFIG" "${GEN_ARGS[@]}" 2>&1 | tee "$OUTPUT_DIR/setup.log"
CONFIG_JSON=$(python3 -c "import json; print(json.loads(open('$OUTPUT_DIR/setup.log').read().split('{',1)[-1].rsplit('}',1)[0].strip().rstrip(','))" 2>/dev/null || echo "{}")

# Extract info from gen_config output
GEN_INFO=$(cat "$OUTPUT_DIR/setup.log" | grep -A1 '^{' | tail -1)
echo ""
echo "✅ 配置已生成"
echo ""

# Step 2: Install Xray on VPS
echo "🛠️  [2/6] 检测并安装 Xray..."
eval "$SSH_CMD" 'which xray 2>/dev/null && echo "XRAY_EXISTS" || echo "XRAY_MISSING"' > /tmp/xray_check.txt 2>&1 || true

if grep -q "XRAY_MISSING" /tmp/xray_check.txt 2>/dev/null; then
  echo "   Xray 未安装，正在安装..."
  eval "$SSH_CMD" '
    bash <(curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh) 2>&1
  ' 2>&1 | tail -3
  echo "   ✅ Xray 安装完成"
else
  echo "   ✅ Xray 已安装"
fi

# Step 3: Upload config
echo "📤 [3/6] 上传配置到 VPS..."
eval "$SCP_CMD" "${OUTPUT_DIR}/config.json" "root@${VPS_IP}:/usr/local/etc/xray/config.json" 2>&1
echo "   ✅ 配置已上传"

# Step 4: Restart Xray + apply TCP optimizations
echo "⚙️  [4/6] 重启 Xray 并应用系统优化..."
eval "$SSH_CMD" '
  systemctl restart xray 2>/dev/null || systemctl start xray 2>/dev/null || true
  sleep 2

  # TCP/BBR optimization
  sysctl -w net.core.default_qdisc=fq 2>/dev/null
  sysctl -w net.ipv4.tcp_congestion_control=bbr 2>/dev/null
  sysctl -w net.ipv4.tcp_fastopen=3 2>/dev/null
  sysctl -w net.ipv4.tcp_notsent_lowat=131072 2>/dev/null
  sysctl -w net.ipv4.tcp_mtu_probing=1 2>/dev/null
  sysctl -w net.ipv4.tcp_slow_start_after_idle=0 2>/dev/null
  sysctl -w net.ipv4.tcp_fin_timeout=15 2>/dev/null
  sysctl -w net.ipv4.tcp_tw_reuse=1 2>/dev/null
  sysctl -w net.core.rmem_max=16777216 2>/dev/null
  sysctl -w net.core.wmem_max=16777216 2>/dev/null

  # Persist
  grep -q "tcp_congestion_control=bbr" /etc/sysctl.conf 2>/dev/null || {
    cat >> /etc/sysctl.conf <<EOF
# VPN optimization - $(date +%Y-%m-%d)
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_notsent_lowat = 131072
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_tw_reuse = 1
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
EOF
  }

  # Verify Xray
  systemctl is-active xray
' 2>&1
echo ""

# Step 5: Set up subscription server
echo "🌐 [5/6] 配置订阅服务器..."

# Upload subscription files
eval "$SCP_CMD" "${OUTPUT_DIR}/sub.txt" "root@${VPS_IP}:/opt/subscription/sub.txt" 2>&1
eval "$SCP_CMD" "${OUTPUT_DIR}/sub_qx.txt" "root@${VPS_IP}:/opt/subscription/sub_qx.txt" 2>&1

# Set up subscription server
eval "$SSH_CMD" '
mkdir -p /opt/subscription

# Write subscription server
cat > /opt/subscription/server.py << '\''SERVEREOL'\''
import http.server, base64

class SubHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.rstrip("/")
        if path == "/sub" or path == "":
            content = open("/opt/subscription/sub.txt","r").read().strip()
        elif path == "/sub_qx":
            content = open("/opt/subscription/sub_qx.txt","r").read().strip()
        else:
            self.send_error(404)
            return
        b64 = base64.b64encode(content.encode()).decode()
        self.send_response(200)
        self.send_header("Content-Type","text/plain; charset=utf-8")
        self.send_header("Subscription-Userinfo","upload=0; download=0; total=0; expire=0")
        self.send_header("Cache-Control","no-cache")
        self.end_headers()
        self.wfile.write(b64.encode())

http.server.HTTPServer(("0.0.0.0", 8080), SubHandler).serve_forever()
SERVEREOL

# Kill old server, start new one
kill $(lsof -ti:8080) 2>/dev/null || true
nohup python3 /opt/subscription/server.py > /dev/null 2>&1 &
sleep 1
echo "SUB_SERVER_OK"
' 2>&1

echo "   ✅ 订阅服务器已启动"
echo ""

# Step 6: Final verification
echo "🔍 [6/6] 验证部署..."
eval "$SSH_CMD" '
  echo "Xray状态: $(systemctl is-active xray 2>/dev/null)"
  echo "端口监听: $(ss -tlnp | grep -cE "443|8443|8080")个端口"
  echo "BBR: $(lsmod | grep -c bbr)"
  echo "内存: $(free -h | grep Mem | awk "{print \$3\"/\"\$2}")"
' 2>&1

echo ""
echo "============================================"
echo "  ✅ 部署完成！"
echo "============================================"
echo ""
echo "📱 订阅地址:"
echo "  通用: http://${VPS_IP}:8080/sub"
echo "  QX:   http://${VPS_IP}:8080/sub_qx"
echo ""

if [ "$MODE" = "team" ] && [ -n "$TEAM_MEMBERS" ]; then
  echo "👥 团队成员节点:"
  IFS=',' read -ra MEMBERS <<< "$TEAM_MEMBERS"
  for member in "${MEMBERS[@]}"; do
    name="${member%%:*}"
    echo "  ${name}: http://${VPS_IP}:8080/sub_${name}"
  done
  echo ""
fi

echo "📋 节点说明:"
echo "  方案1 (REALITY:443): Shadowrocket/Loon 用，速度最快"
echo "  方案2 (WS:8443):     QX/Shadowrocket/Loon 用，兼容性最好"
echo ""
echo "⚠️  QX 不兼容 REALITY，请在 QX 中用方案2"
echo "⚠️  Shadowrocket 建议用方案1 (REALITY)，速度更快"

# Cleanup
rm -rf "$OUTPUT_DIR"
