
# 🛡️ BWH VPS + IPRoyal VPN Deploy Skill

<div align="center">
<p><strong>🇨🇳 中文 · <a href="#english">🇬🇧 English</a></strong></p>
<p>一键部署搬瓦工 VPS + 住宅代理 VPN，绕过 Claude / OpenAI 封锁</p>
<p>One-click deploy BWH VPS + residential proxy VPN. Bypass Claude / OpenAI blocks.</p>
</div>

---

## 🇨🇳 中文说明

### 这个项目是做什么的？

你买了 **搬瓦工 (BandwagonHost) VPS**，但它自己搭的 VPN 连上后：

- ❌ Claude 说不让你访问（"Access denied"）
- ❌ OpenAI 也提示被封
- ❌ 因为你用的是机房 IP，Claude 能识别出来

**解决方案：** 在搬瓦工 VPS 上装一个叫 Xray 的代理软件，然后让所有流量**再从 IPRoyal 的住宅 IP 转发出去**。Claude 看到的就是真实家庭宽带的 IP，不是机房的，就不会封你。

```
手机/电脑 → 搬瓦工 VPS (Xray) → IPRoyal 住宅代理 → Claude / OpenAI
                                         ↑
                                  Claude 看到的是这个 IP
```

### 谁需要这个？

| 人群 | 说明 |
|------|------|
| 🧑 个人用户 | 自己用 Claude、ChatGPT，不想被封 |
| 👥 小团队 | 2-10 人共用一台 VPS，每人一个独立住宅 IP |
| 🏢 公司 | 需要稳定的 AI API 访问环境 |

### 你需要准备什么？

**① 一台搬瓦工 VPS**

- 去 [bandwagonhost.com](https://bandwagonhost.com) 购买，推荐 **USCA_9 机房**（CN2 GIA 线路，国内速度快）
- 你会在 KiwiVM 面板看到你的 VPS IP 和 root 密码

**② 一组 IPRoyal 住宅代理**

- 去 [dashboard.iproyal.com](https://dashboard.iproyal.com) 购买 **Static Residential Proxies**
- 个人用买 1 个端口，团队用每人买 1 个端口
- 你会拿到：`地址`、`端口`、`用户名`、`密码`

**③ 一个手机/电脑上的代理客户端**

| 客户端 | 平台 | 推荐指数 |
|--------|------|---------|
| Quantumult X | iOS | ⭐⭐⭐ |
| Shadowrocket | iOS | ⭐⭐⭐⭐⭐ |
| Loon | iOS | ⭐⭐⭐⭐ |
| Stash / sing-box | 全平台 | ⭐⭐⭐⭐ |

### 怎么用？（手把手小白版）

#### 方法一：用 Codex 自动部署（推荐）

如果你在用 **Codex（万能码桌面版）**，直接在聊天里说：

> "帮我搭 VPN，搬瓦工 IP 是 x.x.x.x，root 密码是 xxx，IPRoyal 地址是 xxx"

Codex 会自动读取本 Skill 的说明，一步步帮你部署完，最后给你二维码和订阅链接。

#### 方法二：手动部署

<details>
<summary>点击展开详细步骤</summary>

**Step 1：SSH 登录到你的 VPS**

```bash
ssh root@你的VPS_IP
# 输入 root 密码
```

**Step 2：安装 Xray**

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh)
```

**Step 3：上传配置文件**

本地运行本项目的脚本生成配置：

```bash
# 先设置环境变量
export VPS_IP="你的搬瓦工 IP"
export VPS_PASSWORD="你的 root 密码"
export IPROYAL_HOST="你的 IPRoyal 地址"
export IPROYAL_PORT="端口"
export IPROYAL_USER="用户名"
export IPROYAL_PASS="密码"
export NODE_MODE="personal"
export MEMBER_NAME="my-node"

# 部署
bash scripts/setup_vpn.sh

# 生成配置
python3 scripts/gen_config.py
```

**Step 4：在你的手机上导入**

运行完后会在 `outputs/` 目录生成一个 HTML 页面，打开它，扫码导入你的客户端。

如果嫌扫码麻烦，也有订阅链接：`http://你的VPS_IP:8080/sub`

> 📱 **Quantumult X 用户注意：** QX 不支持 REALITY 协议，请用方案 2（WS 节点）
> 📱 **Shadowrocket 用户推荐：** 用方案 1（REALITY 节点），速度更快

</details>

### 两种方案对比

| 方案 | 协议 | 端口 | QX | Shadowrocket | Loon | 速度 |
|------|------|------|:--:|:-----------:|:----:|:----:|
| 方案 1 | VLESS + REALITY | 443 | ❌ | ✅ | ✅ | ⚡快 |
| 方案 2 | VLESS + WebSocket | 8443 | ✅ | ✅ | ✅ | 🐢稍慢但兼容好 |

### 团队模式怎么配？

准备一个 CSV 文件 `team.csv`：

```csv
name,host,port,user,password
张三,89.40.82.148,12323,user1,pass1
李四,89.40.82.149,12323,user2,pass2
```

然后运行：

```bash
export NODE_MODE="team"
export MEMBER_CSV="team.csv"
bash scripts/setup_vpn.sh
python3 scripts/gen_config.py
```

每个人会拿到自己的独立节点和二维码，互不影响。

### 常见问题

| 问题 | 原因 | 解决 |
|------|------|------|
| SSH 连不上 | IP 或密码错了 | 去 KiwiVM 面板查看 |
| Xray 启动失败 | 端口被占用 | 改一个端口，关防火墙 |
| QX 导入后连不上 | QX 不支持 REALITY | 用 WS 方案（方案 2）|
| 速度慢 | 没开 BBR | 运行 `sysctl -w net.ipv4.tcp_congestion_control=bbr` |
| IPRoyal 没流量了 | 月流量用完 | 去 IPRoyal 充值 |

### 安全提醒

- ⚠️ 不要在仓库里提交任何包含 IP、密码、Token 的文件
- ⚠️ 环境变量传密码比脚本里写死更安全
- ⚠️ 每个月跑一次 `scripts/healthcheck.sh` 检查服务状态

---

## 🇬🇧 English

<a id="english"></a>

### What is this?

You bought a **BandwagonHost (BWH) VPS** and set up a VPN, but:

- ❌ Claude says "Access denied"
- ❌ OpenAI blocks your IP
- ❌ Because you're using a datacenter IP that AI services can detect

**Solution:** Install Xray on your BWH VPS, then **route all traffic through IPRoyal residential proxy**. Claude sees a real home broadband IP, not a datacenter one.

```
Phone/PC → BWH VPS (Xray) → IPRoyal Residential Proxy → Claude / OpenAI
                                      ↑
                              Claude sees this IP
```

### Who needs this?

| Who | Why |
|-----|-----|
| 🧑 Individual | Use Claude/ChatGPT without getting blocked |
| 👥 Small team (2-10) | Share one VPS, each has a dedicated residential IP |
| 🏢 Company | Stable AI API access for the team |

### Prerequisites

**① A BandwagonHost VPS**

- Buy at [bandwagonhost.com](https://bandwagonhost.com), **USCA_9** (CN2 GIA) is recommended for best speeds from Asia
- You'll find the IP and root password in your KiwiVM panel

**② An IPRoyal Residential Proxy**

- Buy at [dashboard.iproyal.com](https://dashboard.iproyal.com) → **Static Residential Proxies**
- 1 port for personal use, 1 port per person for team use
- You'll get: `host`, `port`, `username`, `password`

**③ A proxy client on your phone/computer**

| Client | Platform | Rating |
|--------|----------|--------|
| Quantumult X | iOS | ⭐⭐⭐ |
| Shadowrocket | iOS | ⭐⭐⭐⭐⭐ |
| Loon | iOS | ⭐⭐⭐⭐ |
| Stash / sing-box | All platforms | ⭐⭐⭐⭐ |

### How to Use

#### Option 1: Auto-deploy with Codex (Recommended)

If you're using **Codex Desktop**, just say:

> "Set up my VPN. VPS IP is x.x.x.x, root password is xxx, IPRoyal host is xxx"

Codex will read this skill, deploy everything for you, and give you QR codes and subscription links.

#### Option 2: Manual Deploy

<details>
<summary>Click to expand detailed steps</summary>

**Step 1: SSH into your VPS**

```bash
ssh root@YOUR_VPS_IP
# Enter your root password
```

**Step 2: Install Xray**

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh)
```

**Step 3: Generate & upload config**

```bash
# Set environment variables
export VPS_IP="your-vps-ip"
export VPS_PASSWORD="your-root-password"
export IPROYAL_HOST="your-iproyal-host"
export IPROYAL_PORT="port"
export IPROYAL_USER="username"
export IPROYAL_PASS="password"
export NODE_MODE="personal"

# Deploy
bash scripts/setup_vpn.sh

# Generate config
python3 scripts/gen_config.py
```

**Step 4: Import on your phone**

After the script finishes, open `outputs/config.html` in your browser. Scan the QR code with your proxy client.

Alternatively, use the subscription URL: `http://YOUR_VPS_IP:8080/sub`

> 📱 **Quantumult X users:** QX doesn't support REALITY. Use the WS node (Scheme 2).
> 📱 **Shadowrocket users:** Use REALITY (Scheme 1) — it's faster.

</details>

### Scheme Comparison

| Scheme | Protocol | Port | QX | Shadowrocket | Loon | Speed |
|--------|----------|:----:|:--:|:-----------:|:----:|:-----:|
| 1 | VLESS + REALITY | 443 | ❌ | ✅ | ✅ | ⚡ Fast |
| 2 | VLESS + WebSocket | 8443 | ✅ | ✅ | ✅ | 🐢 Slower but compatible |

### Team Mode

Prepare a CSV file `team.csv`:

```csv
name,host,port,user,password
Alice,89.40.82.148,12323,user1,pass1
Bob,89.40.82.149,12323,user2,pass2
```

Then run:

```bash
export NODE_MODE="team"
export MEMBER_CSV="team.csv"
bash scripts/setup_vpn.sh
python3 scripts/gen_config.py
```

Each member gets their own node and QR code.

### FAQ

| Problem | Cause | Fix |
|---------|-------|-----|
| SSH connection fails | Wrong IP or password | Check KiwiVM panel |
| Xray won't start | Port in use | Change inbound port, check firewall |
| QX can't connect | QX doesn't support REALITY | Use WS scheme (Scheme 2) |
| Slow speed | BBR not enabled | Run `sysctl -w net.ipv4.tcp_congestion_control=bbr` |
| IPRoyal quota empty | Monthly traffic used up | Top up at IPRoyal dashboard |

### Security Notes

- ⚠️ Never commit files containing IPs, passwords, or tokens
- ⚠️ Use environment variables for credentials, don't hardcode them
- ⚠️ Run `scripts/healthcheck.sh` monthly to verify service health

### License

MIT — use freely, modify freely. No warranty.
