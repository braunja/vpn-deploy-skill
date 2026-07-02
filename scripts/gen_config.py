#!/usr/bin/env python3
"""
Generate Xray config JSON and subscription links for VPS + IPRoyal VPN setup.

Usage:
  python3 gen_config.py --vps-ip 1.2.3.4 --proxy-host 5.6.7.8 --proxy-port 12345 \
    --proxy-user username --proxy-pass password --mode personal

  python3 gen_config.py --vps-ip 1.2.3.4 --proxy-host 5.6.7.8 --proxy-port 0 \
    --proxy-user "" --proxy-pass "" --mode team --team-members "alice:12324,bob:12325"
"""

import json, uuid, base64, sys, os, argparse, subprocess
from urllib.parse import quote

def get_xray_keys():
    """Generate REALITY key pair. Uses Python cryptography (preferred) or xray binary."""
    try:
        from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey
        private_key = X25519PrivateKey.generate()
        private_bytes = private_key.private_bytes_raw()
        public_bytes = private_key.public_key().public_bytes_raw()
        pk_b64 = base64.b64encode(private_bytes).decode()
        pub_b64 = base64.b64encode(public_bytes).decode()
        return pk_b64, pub_b64
    except ImportError:
        pass

    out = subprocess.run(
        "xray x25519 2>/dev/null || ~/.xray/xray x25519 2>/dev/null",
        shell=True, capture_output=True, text=True, timeout=30
    ).stdout.strip()
    if not out:
        raise RuntimeError(
            "Cannot generate REALITY keys. "
            "Install: pip install cryptography"
        )
    private_key = public_key = None
    for line in out.splitlines():
        if line.startswith("PrivateKey:"):
            private_key = line.split(None, 1)[-1]
        elif line.startswith("Password (PublicKey):"):
            public_key = line.split(None, 1)[-1]
    if not (private_key and public_key):
        raise RuntimeError(f"Failed to parse xray keys output:\n{out}")
    return private_key, public_key

def generate_uuid():
    return str(uuid.uuid4())

def gen_xray_config(vps_ip, proxy_host, proxy_port, proxy_user, proxy_pass,
                    uuid_str, private_key, public_key, short_id, mode,
                    team_members=None, proxy_pass_all=None):
    """Generate the full Xray config JSON."""

    default_proxy_port = int(proxy_port) if proxy_port not in ("0", "") else 12323

    inbounds = [
        # Inbound 1: VLESS + REALITY (port 443)
        {
            "port": 443,
            "protocol": "vless",
            "settings": {
                "clients": [{
                    "id": uuid_str,
                    "flow": "xtls-rprx-vision",
                    "email": "user@main"
                }],
                "decryption": "none"
            },
            "streamSettings": {
                "network": "tcp",
                "security": "reality",
                "realitySettings": {
                    "dest": "www.microsoft.com:443",
                    "serverNames": [
                        "www.microsoft.com", "www.bing.com",
                        "update.microsoft.com", "windowsupdate.microsoft.com"
                    ],
                    "privateKey": private_key,
                    "shortIds": [short_id]
                },
                "sockopt": {
                    "tcpFastOpen": True, "tcpKeepAlive": 300,
                    "tcpNoDelay": True, "mark": 255
                }
            }
        },
        # Inbound 2: VLESS + WebSocket (port 8443) — for QX
        {
            "port": 8443,
            "protocol": "vless",
            "settings": {
                "clients": [{"id": uuid_str}],
                "decryption": "none"
            },
            "streamSettings": {
                "network": "ws",
                "wsSettings": {
                    "path": "/ws",
                    "headers": {"Host": "www.microsoft.com"}
                },
                "security": "none",
                "sockopt": {
                    "tcpFastOpen": True, "tcpKeepAlive": 300,
                    "tcpNoDelay": True, "mark": 255
                }
            }
        },
        # Inbound 3: Shadowsocks (port 8388) — for Loon / old clients
        {
            "port": 8388,
            "protocol": "shadowsocks",
            "settings": {
                "method": "chacha20-ietf-poly1305",
                "password": uuid_str.replace("-", "")[:16],
                "email": "user@ss",
                "network": "tcp,udp"
            },
            "streamSettings": {
                "sockopt": {
                    "tcpFastOpen": True, "tcpKeepAlive": 300,
                    "tcpNoDelay": True, "mark": 255
                }
            }
        }
    ]

    # Team mode: add per-member inbounds
    member_entries = []
    if mode == "team" and team_members:
        for idx, member in enumerate(team_members):
            name, proxy_port_member = member.split(':')
            member_uuid = generate_uuid()
            member_entries.append({
                "name": name, "uuid": member_uuid,
                "port": 10000 + idx,
                "proxy_port": int(proxy_port_member),
                "proxy_pass": (proxy_pass_all.split(",")[idx]
                               if proxy_pass_all else proxy_pass)
            })
            inbounds.append({
                "port": 10000 + idx,
                "protocol": "vless",
                "settings": {
                    "clients": [{"id": member_uuid, "email": f"user_{name}"}],
                    "decryption": "none"
                },
                "streamSettings": {
                    "network": "ws",
                    "wsSettings": {
                        "path": f"/{name}",
                        "headers": {"Host": "www.microsoft.com"}
                    },
                    "security": "none",
                    "sockopt": {
                        "tcpFastOpen": True, "tcpKeepAlive": 300,
                        "tcpNoDelay": True, "mark": 255
                    }
                }
            })

    # Build IPRoyal outbound servers
    if mode == "team" and member_entries:
        iproyal_servers = [
            {
                "address": proxy_host,
                "port": m["proxy_port"],
                "users": [{"user": proxy_user, "pass": m["proxy_pass"]}]
            }
            for m in member_entries
        ]
    else:
        iproyal_servers = [{
            "address": proxy_host,
            "port": default_proxy_port,
            "users": [{"user": proxy_user, "pass": proxy_pass}]
        }]

    outbounds = [
        {
            "tag": "iproyal",
            "protocol": "http",
            "settings": {"servers": iproyal_servers},
            "streamSettings": {
                "sockopt": {
                    "tcpFastOpen": True, "tcpKeepAlive": 300,
                    "tcpNoDelay": True, "mark": 255
                }
            }
        },
        {"tag": "direct", "protocol": "freedom"},
        {"tag": "block", "protocol": "blackhole"}
    ]

    routing = {
        "rules": [
            {
                "type": "field",
                "outboundTag": "direct",
                "domain": [
                    "www.microsoft.com", "microsoft.com",
                    "www.bing.com", "bing.com",
                    "update.microsoft.com", "windowsupdate.microsoft.com"
                ]
            },
            {
                "type": "field",
                "outboundTag": "direct",
                "domain": ["geosite:cn", "geosite:private"]
            }
        ],
        "domainStrategy": "IPOnDemand"
    }

    return {
        "log": {
            "loglevel": "warning",
            "access": "/var/log/xray/access.log"
        },
        "inbounds": inbounds,
        "outbounds": outbounds,
        "routing": routing
    }, member_entries

def gen_sub_links(vps_ip, uuid_str, public_key, short_id, mode,
                  team_members=None, member_entries=None):
    """Generate subscription links for all supported clients."""

    reality_link = (
        f"vless://{uuid_str}@{vps_ip}:443"
        f"?encryption=none&security=reality"
        f"&flow=xtls-rprx-vision&sni=www.microsoft.com"
        f"&fp=chrome&pbk={public_key}&sid={short_id}"
        f"&type=tcp&headerType=none"
        f"#VPS-IPRoyal_REALITY"
    )

    ws_link = (
        f"vless://{uuid_str}@{vps_ip}:8443"
        f"?encryption=none&security=none"
        f"&type=ws&path={quote('/ws')}&host=www.microsoft.com"
        f"#VPS-IPRoyal_WS"
    )

    ss_password = uuid_str.replace("-", "")[:16]
    ss_link = (
        f"ss://{base64.b64encode(f'chacha20-ietf-poly1305:{ss_password}'.encode()).decode()}"
        f"@{vps_ip}:8388#VPS-IPRoyal_SS"
    )

    sub_general = f"{reality_link}\n{ws_link}\n{ss_link}"
    sub_qx = ws_link

    sub_team = {}
    if mode == "team" and member_entries:
        for m in member_entries:
            ws_params = (
                f"encryption=none&security=none"
                f"&type=ws&path={quote('/'+m['name'])}&host=www.microsoft.com"
            )
            sub_team[m["name"]] = (
                f"vless://{m['uuid']}@{vps_ip}:{m['port']}?{ws_params}#{m['name']}-VPS"
            )

    return {
        "reality": reality_link, "ws": ws_link, "ss": ss_link,
        "sub_general": sub_general, "sub_qx": sub_qx, "sub_team": sub_team
    }

def main():
    parser = argparse.ArgumentParser(description="Generate Xray VPN config and subscription")
    parser.add_argument("--vps-ip", required=True)
    parser.add_argument("--vps-port", default="22")
    parser.add_argument("--proxy-host", required=True)
    parser.add_argument("--proxy-port", required=True)
    parser.add_argument("--proxy-user", required=True)
    parser.add_argument("--proxy-pass", required=True)
    parser.add_argument("--proxy-pass-all", help="Comma-separated passwords per team member")
    parser.add_argument("--mode", choices=["personal", "team"], default="personal")
    parser.add_argument("--team-members", help="comma-separated name:port e.g. alice:12324,bob:12325")
    parser.add_argument("--output-dir", default="./output")
    args = parser.parse_args()

    team_members = args.team_members.split(",") if args.team_members else None

    print("🔑 生成密钥...", file=sys.stderr)
    uuid_str = generate_uuid()
    private_key, public_key = get_xray_keys()
    short_id = uuid_str.replace("-", "")[:8]
    print(f"   UUID: {uuid_str}", file=sys.stderr)
    print(f"   Public Key: {public_key}", file=sys.stderr)

    print("📝 生成 Xray 配置...", file=sys.stderr)
    config, member_entries = gen_xray_config(
        args.vps_ip, args.proxy_host, args.proxy_port,
        args.proxy_user, args.proxy_pass,
        uuid_str, private_key, public_key, short_id, args.mode,
        team_members, args.proxy_pass_all
    )

    sub_links = gen_sub_links(
        args.vps_ip, uuid_str, public_key, short_id,
        args.mode, team_members, member_entries
    )

    os.makedirs(args.output_dir, exist_ok=True)
    with open(os.path.join(args.output_dir, "config.json"), "w") as f:
        json.dump(config, f, indent=2)
    with open(os.path.join(args.output_dir, "sub.txt"), "w") as f:
        f.write(sub_links["sub_general"])
    with open(os.path.join(args.output_dir, "sub_qx.txt"), "w") as f:
        f.write(sub_links["sub_qx"])

    if args.mode == "team" and member_entries:
        for m in member_entries:
            with open(os.path.join(args.output_dir, f"sub_{m['name']}.txt"), "w") as f:
                f.write(sub_links["sub_team"][m["name"]])

    print(f"✅ 配置已生成到 {args.output_dir}/", file=sys.stderr)
    print()
    print("=" * 60)
    print("  VPN 部署完成！")
    print("=" * 60)
    print()
    print("📱 订阅地址:")
    print(f"  通用: http://{args.vps_ip}:8080/sub")
    print(f"  QX:   http://{args.vps_ip}:8080/sub_qx")
    print()
    print("📋 节点说明:")
    print("  方案1 (REALITY:443):     Shadowrocket/Loon，速度最快")
    print("  方案2 (WS:8443):         QX/Shadowrocket/Loon，兼容性最好")
    print("  方案3 (Shadowsocks:8388): Loon 及旧版客户端")
    print()
    print("⚠️  QX 不兼容 REALITY，请使用方案2 (WS)")
    print("⚠️  Shadowrocket 建议使用方案1 (REALITY)，速度更快")
    if args.mode == "team" and member_entries:
        print()
        print("👥 团队成员:")
        for m in member_entries:
            print(f"  {m['name']}: http://{args.vps_ip}:8080/sub_{m['name']}")
    print()

    info = {
        "uuid": uuid_str, "private_key": private_key, "public_key": public_key,
        "short_id": short_id,
        "subscription_url": f"http://{args.vps_ip}:8080/sub",
        "subscription_url_qx": f"http://{args.vps_ip}:8080/sub_qx"
    }
    if args.mode == "team" and member_entries:
        info["team_members"] = {
            m["name"]: f"http://{args.vps_ip}:8080/sub_{m['name']}"
            for m in member_entries
        }
    json.dump(info, sys.stdout)

if __name__ == "__main__":
    main()
