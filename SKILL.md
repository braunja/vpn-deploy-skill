---
name: vpn-deploy
description: Deploy Xray + IPRoyal residential proxy VPN on BandwagonHost VPS for Claude. Use when user provides VPS credentials (IP, SSH password) and IPRoyal proxy credentials, or when user says "搭VPN" / "部署VPN" / "setup VPN with proxy".
---

# VPN Deploy

Automate the full setup of a VPS-based VPN with residential proxy exit. The architecture:
```
Client (QX/Shadowrocket) → VPS (Xray) → IPRoyal Residential Proxy → Internet
                                                              ↑ Claude sees residential IP
```

## When to Use

User provides:
- VPS IP, port (default 22), root password (BandwagonHost KiwiVM)
- IPRoyal proxy host, port, username, password
- Mode: personal (single user) or team (multiple members, each with their own IPRoyal port)

## Workflow

### 1. Collect Credentials

Ask the user for these. At minimum: VPS IP + root password + IPRoyal host + port + credentials.

If the user hasn't bought IPRoyal yet, tell them: buy a **Static Residential** proxy from IPRoyal. For team mode, purchase multiple ports under one order.

### 2. Run the Setup Script

```bash
# Personal mode
python3 <skill-path>/scripts/gen_config.py \
  --vps-ip <VPS_IP> \
  --proxy-host <IPROYAL_HOST> \
  --proxy-port <IPROYAL_PORT> \
  --proxy-user <IPROYAL_USER> \
  --proxy-pass <IPROYAL_PASS> \
  --mode personal \
  --output-dir ./vpn_output

# Team mode
python3 <skill-path>/scripts/gen_config.py \
  --vps-ip <VPS_IP> \
  --proxy-host <IPROYAL_HOST> \
  --proxy-port 0 \
  --proxy-user "" \
  --proxy-pass "" \
  --mode team \
  --team-members "alice:12324,bob:12325" \
  --output-dir ./vpn_output
```

The script generates:
- `config.json` — Xray server config
- `sub.txt` — subscription (REALITY + WS)
- `sub_qx.txt` — QX-only subscription (WS only)
- `sub_<name>.txt` — per-member subscription (team mode only)

### 3. Deploy to VPS

SSH into the VPS and run the following commands. Use `sshpass` for password auth.

**A. Install Xray** (if not installed):
```bash
bash <(curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh)
```

**B. Upload config:**
```bash
scp ./vpn_output/config.json root@<VPS_IP>:/usr/local/etc/xray/config.json
```

**C. Restart Xray:**
```bash
systemctl restart xray
```

**D. Apply TCP/BBR optimizations:**
```bash
sysctl -w net.core.default_qdisc=fq
sysctl -w net.ipv4.tcp_congestion_control=bbr
sysctl -w net.ipv4.tcp_fastopen=3
sysctl -w net.ipv4.tcp_notsent_lowat=131072
sysctl -w net.ipv4.tcp_mtu_probing=1
sysctl -w net.ipv4.tcp_slow_start_after_idle=0
sysctl -w net.ipv4.tcp_fin_timeout=15
sysctl -w net.ipv4.tcp_tw_reuse=1
sysctl -w net.core.rmem_max=16777216
sysctl -w net.core.wmem_max=16777216
```

**E. Set up subscription server:**
```bash
mkdir -p /opt/subscription
# Upload sub.txt and sub_qx.txt to /opt/subscription/
# Then start the server:
cat > /opt/subscription/server.py << 'EOF'
import http.server, base64
class SubHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.rstrip("/")
        if path == "/sub" or path == "":
            content = open("/opt/subscription/sub.txt","r").read().strip()
        elif path == "/sub_qx":
            content = open("/opt/subscription/sub_qx.txt","r").read().strip()
        else:
            self.send_error(404); return
        b64 = base64.b64encode(content.encode()).decode()
        self.send_response(200)
        self.send_header("Content-Type","text/plain; charset=utf-8")
        self.send_header("Subscription-Userinfo","upload=0; download=0; total=0; expire=0")
        self.send_header("Cache-Control","no-cache")
        self.end_headers()
        self.wfile.write(b64.encode())
http.server.HTTPServer(("0.0.0.0", 8080), SubHandler).serve_forever()
EOF
nohup python3 /opt/subscription/server.py > /dev/null 2>&1 &
```

### 4. Give User the Subscription URLs

```
通用: http://<VPS_IP>:8080/sub
QX:   http://<VPS_IP>:8080/sub_qx
```

Tell the user:
- **Quantumult X**: 用 `/sub_qx` 地址，只导入 WS 节点（方案2）
- **Shadowrocket**: 用 `/sub` 地址，建议用 REALITY 节点（方案1，速度更快）
- **Loon**: 用 `/sub` 地址

## Client Compatibility

| Protocol | QX | Shadowrocket | Loon |
|----------|:--:|:------------:|:----:|
| VLESS+REALITY (443) | ❌ | ✅ | ✅ |
| VLESS+WS (8443) | ✅ | ✅ | ✅ |
| Hysteria2 | ❌ | ✅ | ✅ |

Hysteria2 通过 IPRoyal 不可行（HTTP 代理无法转发 UDP）。

## Architecture Reference

See [architecture.md](references/architecture.md) for details on why this setup avoids Claude detection.

## Team Mode

For team mode, gen_config.py creates one port per member (10000+):
- alice: 10000, bob: 10001, charlie: 10002, etc.
- Each member gets their own UUID and their own WS path (`/alice`, `/bob`, etc.)
- IPRoyal assigns each member a different residential IP via separate ports

The VPS is shared; each member's config is unique to them. Claude cannot correlate them.

## Scripts

- `scripts/gen_config.py` — generates Xray config JSON and subscription files
- `scripts/setup_vpn.sh` — full automation script (runs gen_config + deploys to VPS)

## Troubleshooting

### "方案1不可用" (REALITY not working on QX)
This is a QX limitation. QX does not support REALITY protocol. Use the WS node instead.

### REALITY client can't connect
Check that:
1. microsoft.com and bing.com are accessible from the VPS (REALITY needs to reach the dest)
2. The routing rule for microsoft.com/bing.com → direct is present
3. Port 443 is open (not blocked by firewall)

### Slow IPRoyal connection
Residential proxies add ~200-400ms latency. This is inherent. The VPS's CN2 GIA line is already optimal.
