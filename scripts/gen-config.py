#!/usr/bin/env python3
"""
VPN Config Generator — BWH + IPRoyal
Phase 2: Read Xray config, generate vless:// URIs, QR codes, subscription files, HTML pages.

Usage:
  python3 gen-config.py                          # Uses cached deploy-meta.json
  python3 gen-config.py --vps-ip 1.2.3.4 ...     # Override params
  python3 gen-config.py --serve                  # Start HTTP server for subscription sharing
"""

import json
import os
import sys
import base64
import hashlib

try:
    import qrcode
except ImportError:
    print("⚠️  qrcode 库未安装，正在安装...")
    os.system("pip3 install qrcode")
    import qrcode

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(SCRIPT_DIR)
CACHE_FILE = os.path.join(SKILL_DIR, ".cache", "deploy-meta.json")

# =============================================================================
# Generate vless:// URI
# =============================================================================

def build_vless_ws_uri(vps_ip, port, uuid, name="BWH-IPRoyal"):
    """Build VLESS+WebSocket URI compatible with QX, Shadowrocket, Loon."""
    params = {
        "encryption": "none",
        "type": "ws",
        "path": "/ws",
        "host": "www.microsoft.com",
        "security": "none",
    }
    qs = "&".join(f"{k}={v}" for k, v in params.items())
    return f"vless://{uuid}@{vps_ip}:{port}?{qs}#{name}"


def build_vless_reality_uri(vps_ip, port, uuid, pk, sid, sni, name="BWH-IPRoyal"):
    """Build VLESS+REALITY URI (Shadowrocket compatible)."""
    params = {
        "encryption": "none",
        "security": "reality",
        "flow": "xtls-rprx-vision",
        "pbk": pk,
        "fp": "chrome",
        "sid": sid,
        "sni": sni,
        "type": "tcp",
        "headerType": "none",
    }
    qs = "&".join(f"{k}={v}" for k, v in params.items())
    return f"vless://{uuid}@{vps_ip}:{port}?{qs}#{name}"


# =============================================================================
# Generate QR code
# =============================================================================

def generate_qr(uri, output_path):
    """Generate QR code PNG from vless:// URI."""
    img = qrcode.make(uri, box_size=10, border=2)
    img.save(output_path)
    return output_path


# =============================================================================
# Generate HTML config page
# =============================================================================

def generate_html_page(ws_uri, reality_uri, ws_qr_rel, reality_qr_rel, member_name, output_path):
    """Generate a mobile-friendly HTML page with QR codes and config details."""

    html = f"""<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<title>VPN 配置 — {member_name}</title>
<style>
* {{ margin: 0; padding: 0; box-sizing: border-box; }}
body {{ font-family: -apple-system, BlinkMacSystemFont, "SF Pro", "Helvetica Neue", sans-serif; background: #f5f5f7; color: #1d1d1f; padding: 20px; }}
.container {{ max-width: 500px; margin: 0 auto; }}
h1 {{ font-size: 24px; font-weight: 600; margin-bottom: 6px; }}
.subtitle {{ font-size: 14px; color: #86868b; margin-bottom: 24px; }}
.card {{ background: white; border-radius: 16px; padding: 20px; margin-bottom: 16px; box-shadow: 0 1px 3px rgba(0,0,0,0.08); }}
.card h2 {{ font-size: 18px; font-weight: 600; margin-bottom: 4px; }}
.badge {{ display: inline-block; font-size: 12px; padding: 2px 10px; border-radius: 12px; margin-bottom: 12px; }}
.badge-green {{ background: #e8f5e9; color: #2e7d32; }}
.badge-orange {{ background: #fff3e0; color: #e65100; }}
.qr-container {{ text-align: center; margin: 16px 0; }}
.qr-container img {{ width: 220px; height: 220px; border-radius: 8px; }}
.uri-box {{ background: #f5f5f7; border-radius: 8px; padding: 12px; font-size: 11px; font-family: "SF Mono", "Menlo", monospace; word-break: break-all; color: #515154; margin: 12px 0; }}
.copy-btn {{ width: 100%; padding: 12px; border: none; border-radius: 12px; font-size: 15px; font-weight: 500; cursor: pointer; color: white; }}
.copy-btn.green {{ background: #34c759; }}
.copy-btn.orange {{ background: #ff9500; }}
.copy-btn:active {{ opacity: 0.8; }}
.arch {{ margin-top: 16px; padding: 14px; background: #f5f5f7; border-radius: 12px; font-size: 13px; line-height: 1.6; }}
.arch code {{ background: #e8e8ed; padding: 1px 6px; border-radius: 4px; font-size: 12px; }}
.steps {{ margin: 12px 0; padding-left: 20px; }}
.steps li {{ font-size: 14px; line-height: 1.8; }}
.text-small {{ font-size: 13px; color: #86868b; margin-top: 8px; }}
.status-dot {{ display: inline-block; width: 8px; height: 8px; border-radius: 50%; margin-right: 6px; }}
.status-green {{ background: #34c759; }}
</style>
</head>
<body>
<div class="container">
  <h1>{member_name}</h1>
  <p class="subtitle">BWH VPS + IPRoyal 住宅代理</p>

  <div class="arch">
    <strong>架构</strong><br>
    iPhone <code>→</code> Shadowrocket/QX/Loon <code>→</code> BWH VPS <code>→</code> IPRoyal 住宅代理 <code>→</code> Claude<br>
    <span style="color:#86868b">Claude 看到的是住宅 IP，非机房 IP</span>
  </div>

  <div class="card">
    <h2>方案一：VLESS + WebSocket ✅</h2>
    <span class="badge badge-green">推荐，兼容性最好</span>
    <p class="text-small" style="margin-top:-8px">QX / Shadowrocket / Loon 均可用</p>
    <div class="qr-container">
      <img src="{ws_qr_rel}" alt="WS QR">
    </div>
    <p class="text-small" style="text-align:center">扫码导入</p>
    <div class="uri-box">{ws_uri}</div>
    <button class="copy-btn green" onclick="navigator.clipboard.writeText('{ws_uri}').then(() => {{ this.textContent='✅ 已复制'; setTimeout(() => this.textContent='复制链接', 2000); }})">复制链接</button>
  </div>

  <div class="card">
    <h2>方案二：VLESS + REALITY</h2>
    <span class="badge badge-orange">Shadowrocket 可用，QX 不支持</span>
    <p class="text-small" style="margin-top:-8px">更隐蔽，伪装 Microsoft 流量</p>
    <div class="qr-container">
      <img src="{reality_qr_rel}" alt="REALITY QR">
    </div>
    <p class="text-small" style="text-align:center">扫码导入</p>
    <div class="uri-box">{reality_uri}</div>
    <button class="copy-btn orange" onclick="navigator.clipboard.writeText('{reality_uri}').then(() => {{ this.textContent='✅ 已复制'; setTimeout(() => this.textContent='复制链接', 2000); }})">复制链接</button>
  </div>

  <div class="card">
    <h2>导入步骤</h2>
    <ol class="steps">
      <li>iPhone 打开 <strong>Shadowrocket / QX / Loon</strong></li>
      <li>点右上角 <strong>+</strong> → 选择 <strong>扫码</strong></li>
      <li>扫上面的二维码即可导入</li>
      <li>回到首页，选中节点，打开开关</li>
    </ol>
  </div>

  <div class="card">
    <h2>手动配置参数</h2>
    <div class="text-small" style="line-height: 1.8">
      <strong>WS 方案：</strong><br>
      类型: VLESS · 地址: 见二维码 · 端口: 见二维码<br>
      UUID: 见二维码 · 传输: ws · 路径: /ws<br>
      Host: www.microsoft.com · TLS: 关闭<br><br>
      <strong>REALITY 方案：</strong><br>
      类型: VLESS · 传输: tcp · 安全: reality<br>
      SNI: www.microsoft.com · Fingerprint: chrome
    </div>
  </div>
</div>
</body>
</html>"""
    with open(output_path, "w") as f:
        f.write(html)
    return output_path


# =============================================================================
# Main
# =============================================================================

def main():
    # Load deploy meta
    if not os.path.exists(CACHE_FILE):
        print(f"❌ 未找到部署缓存文件: {CACHE_FILE}")
        print("请先运行 deploy.sh 部署 VPS，或手动创建该文件")
        sys.exit(1)

    with open(CACHE_FILE) as f:
        meta = json.load(f)

    mode = meta.get("mode", "personal")
    vps_ip = meta["vps_ip"]
    uuid = meta["uuid"]
    reality_pk = meta.get("reality_pk", "")
    reality_sid = meta.get("reality_sid", "c274f146")
    reality_sni = meta.get("reality_sni", "www.microsoft.com")
    members = meta.get("members", [])

    output_dir = os.getenv("OUTPUT_DIR", os.path.join(SKILL_DIR, "outputs"))
    os.makedirs(output_dir, exist_ok=True)

    print(f"📁 输出目录: {output_dir}")
    print(f"👤 模式: {mode}")
    print(f"🔗 VPS: {vps_ip}")
    print(f"🆔 UUID: {uuid}")
    print(f"👥 成员数: {len(members)}")
    print()

    if mode == "personal":
        member = members[0] if members else {"name": "BWH-IPRoyal"}
        name = member.get("name", "BWH-IPRoyal")

        # Build URIs
        ws_port = meta.get("ws_port", 8443)
        ws_uri = build_vless_ws_uri(vps_ip, ws_port, uuid, name)
        reality_uri = build_vless_reality_uri(vps_ip, 443, uuid, reality_pk, reality_sid, reality_sni, name)

        # Generate QR codes
        ws_qr = os.path.join(output_dir, "qr-ws.png")
        reality_qr = os.path.join(output_dir, "qr-reality.png")
        generate_qr(ws_uri, ws_qr)
        generate_qr(reality_uri, reality_qr)
        print(f"✅ QR: {ws_qr}")
        print(f"✅ QR: {reality_qr}")

        # Generate HTML
        html_path = os.path.join(output_dir, "config.html")
        generate_html_page(ws_uri, reality_uri, "qr-ws.png", "qr-reality.png", name, html_path)
        print(f"✅ HTML: {html_path}")

        # Generate subscription files
        sub_path = os.path.join(output_dir, "subscription.txt")
        with open(sub_path, "w") as f:
            f.write(f"{ws_uri}\n{reality_uri}\n")
        print(f"✅ 订阅: {sub_path}")

        sub_b64 = os.path.join(output_dir, "subscription-base64.txt")
        with open(sub_b64, "w") as f:
            encoded = base64.b64encode(f"{ws_uri}\n{reality_uri}".encode()).decode()
            f.write(encoded)
        print(f"✅ Base64 订阅: {sub_b64}")

        print()
        print(f"📱 打开此文件扫码导入:")
        print(f"   file://{html_path}")

    elif mode == "team":
        team_dir = os.path.join(output_dir, "team")
        os.makedirs(team_dir, exist_ok=True)

        all_uris = []

        for i, member in enumerate(members):
            name = member.get("name", f"成员{i+1}")
            ws_port = member.get("ws_port", 8442 + i)
            m_host = member.get("iproyal_host", "")
            m_port = member.get("iproyal_port", "")

            member_dir = os.path.join(team_dir, name)
            os.makedirs(member_dir, exist_ok=True)

            # Build URIs
            ws_uri = build_vless_ws_uri(vps_ip, ws_port, uuid, name)
            reality_uri = build_vless_reality_uri(vps_ip, 443, uuid, reality_pk, reality_sid, reality_sni, name)

            # Generate QR codes
            ws_qr = os.path.join(member_dir, "qr-ws.png")
            reality_qr = os.path.join(member_dir, "qr-reality.png")
            generate_qr(ws_uri, ws_qr)
            generate_qr(reality_uri, reality_qr)

            # Generate HTML
            html_path = os.path.join(member_dir, "config.html")
            generate_html_page(ws_uri, reality_uri, "qr-ws.png", "qr-reality.png", name, html_path)

            # Generate subscription
            sub_path = os.path.join(member_dir, "subscription.txt")
            with open(sub_path, "w") as f:
                f.write(f"{ws_uri}\n")
            sub_path_b64 = os.path.join(member_dir, "subscription-base64.txt")
            with open(sub_path_b64, "w") as f:
                f.write(base64.b64encode(f"{ws_uri}\n".encode()).decode())

            all_uris.append(ws_uri)

            print(f"✅ [{name}] WS端口: {ws_port} | IPRoyal: {m_host}:{m_port}")
            print(f"   HTML: {html_path}")
            print(f"   WS:  {ws_uri[:60]}...")
            print()

        # Generate team-wide subscription file (all members)
        team_sub = os.path.join(team_dir, "_all-subscription.txt")
        with open(team_sub, "w") as f:
            for uri in all_uris:
                f.write(f"{uri}\n")
        team_sub_b64 = os.path.join(team_dir, "_all-subscription-base64.txt")
        encoded_all = base64.b64encode("\n".join(all_uris).encode()).decode()
        with open(team_sub_b64, "w") as f:
            f.write(encoded_all)
        print(f"✅ 团队汇总订阅: {team_sub}")
        print()

        # Generate team index HTML
        index_html = os.path.join(team_dir, "index.html")
        with open(index_html, "w") as f:
            f.write("""<!DOCTYPE html>
<html lang="zh-CN">
<head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>团队 VPN 配置</title>
<style>
body { font-family: -apple-system, sans-serif; background: #f5f5f7; padding: 20px; }
.container { max-width: 500px; margin: 0 auto; }
h1 { font-size: 24px; margin-bottom: 16px; }
.member { background: white; border-radius: 12px; padding: 16px; margin-bottom: 12px; box-shadow: 0 1px 3px rgba(0,0,0,0.08); }
.member h2 { font-size: 18px; margin-bottom: 8px; }
.member a { display: inline-block; padding: 8px 16px; background: #007aff; color: white; border-radius: 8px; text-decoration: none; font-size: 14px; }
</style>
</head>
<body>
<div class="container">
  <h1>团队 VPN 配置</h1>
  <p style="color: #86868b; margin-bottom: 20px;">每人独立 IP，扫码即可导入</p>
""")
            for member in members:
                name = member.get("name", "成员")
                safe_name = name.replace(" ", "_")
                f.write(f"""  <div class="member">
    <h2>{name}</h2>
    <a href="{safe_name}/config.html">打开配置页</a>
  </div>
""")
            f.write("</div></body></html>")
        print(f"✅ 团队索引页: {index_html}")

    print()
    print("=" * 48)
    print("  ✅ 配置生成完成！")
    print("=" * 48)


if __name__ == "__main__":
    main()
