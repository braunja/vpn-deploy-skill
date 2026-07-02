---
name: vpn-deploy
description: "BWH VPS + IPRoyal 住宅代理 VPN 部署与订阅生成 Skill。支持个人模式和团队模式，自动部署 Xray、配置 IPRoyal 转发、生成 QX/Loon/Shadowrocket 兼容的订阅节点和二维码。"
version: 1.0.0
author: Codex
---

# VPN 部署 Skill：BWH VPS + IPRoyal 住宅代理

## 概述

本 Skill 用于将搬瓦工 VPS + IPRoyal 住宅代理快速部署为可用的 VPN 节点，并自动生成供 Quantumult X、Loon、Shadowrocket 等客户端导入的订阅链接和二维码。

### 架构

```
手机/电脑 → Shadowrocket/QX/Loon
  → BWH VPS（中转层）
    → Xray（VLESS+WS 或 VLESS+REALITY）
      → IPRoyal 住宅代理出口
        → Claude / OpenAI / 目标网站
```

Claude 看到的是 IPRoyal 的住宅 IP，不是 VPS 机房 IP，不会被封锁。

### 两种模式

| 模式 | 场景 | 说明 |
|------|------|------|
| personal | 个人自用 | 1 台 VPS + 1 个 IPRoyal 出口，生成 1 个节点 |
| team | 小团队（≤10 人） | 1 台 VPS + N 个独立 IPRoyal 出口，每人 1 个独立 IP，生成 N 个节点 |

## 前置条件

### 必备资源

| 资源 | 说明 | 获取方式 |
|------|------|---------|
| 搬瓦工 VPS | CN2 GIA 线路优先，推荐 USCA_9 机房 | bandwagonhost.com |
| IPRoyal 住宅代理 | 个人模式 1 个端口，团队模式每人 1 个独立订单 | dashboard.iproyal.com |
| VPS root 密码 | SSH 登录用 | 搬瓦工 KiwiVM 控制面板 |

### 客户端（任选其一）

- **Quantumult X**（iOS）— 支持 VLESS+WS，不支持 Hysteria 2
- **Shadowrocket**（iOS）— 支持 VLESS+WS 和 VLESS+REALITY
- **Loon**（iOS）— 支持 VLESS+WS
- **Stash / sing-box**（全平台）— 支持 Hysteria 2

## 快速开始（个人模式）

```bash
# 1. 设置环境变量
export VPS_IP="你的搬瓦工 IP"
export VPS_PASSWORD="你的 root 密码"
export IPROYAL_HOST="你的 IPRoyal 地址"
export IPROYAL_PORT="端口"
export IPROYAL_USER="用户名"
export IPROYAL_PASS="密码"
export NODE_MODE="personal"
export MEMBER_NAME="your-name"

# 2. 一键部署
bash <skill_dir>/scripts/deploy.sh

# 3. 生成配置
python3 <skill_dir>/scripts/gen-config.py

# 4. 打开 outputs/ 目录下的 HTML 配置页，扫码导入
```

## 快速开始（团队模式）

```bash
# 1. 准备成员 CSV 文件
# 格式: name,host,port,user,password
# 张三,89.40.82.148,12323,user1,pass1
# 李四,89.40.82.149,12323,user2,pass2

# 2. 设置环境变量
export VPS_IP="你的搬瓦工 IP"
export VPS_PASSWORD="你的 root 密码"
export NODE_MODE="team"
export MEMBER_CSV="team.csv"

# 3. 一键部署
bash <skill_dir>/scripts/deploy.sh

# 4. 生成所有成员的配置
python3 <skill_dir>/scripts/gen-config.py

# 5. 打开 outputs/ 目录，每个成员有独立的 HTML 配置页
```

## 详细参数说明

### 环境变量

| 变量 | 必填 | 默认值 | 说明 |
|------|------|--------|------|
| VPS_IP | ✅ | - | 搬瓦工 VPS IP 地址 |
| VPS_PASSWORD | ✅ | - | SSH root 密码 |
| VPS_SSH_PORT | - | 22 | SSH 端口 |
| NODE_MODE | ✅ | personal | personal 或 team |
| IPROYAL_HOST | 个人模式必填 | - | IPRoyal 代理地址 |
| IPROYAL_PORT | 个人模式必填 | - | IPRoyal 端口 |
| IPROYAL_USER | 个人模式必填 | - | IPRoyal 用户名 |
| IPROYAL_PASS | 个人模式必填 | - | IPRoyal 密码 |
| MEMBER_CSV | 团队模式必填 | - | 成员 CSV 文件路径 |
| MEMBER_NAME | 可选 | BWH-IPRoyal | 节点名称标识 |
| XRAY_VERSION | 可选 | latest | Xray 版本 |
| OUTPUT_DIR | 可选 | ./outputs | 配置输出目录 |

### CSV 格式（团队模式）

```csv
name,host,port,user,password
张三,89.40.82.148,12323,user1,pass1
李四,89.40.82.149,12323,user2,pass2
```

## 部署流程详解

### Phase 1：VPS 部署（deploy.sh）

1. SSH 连接检查 — 测试 VPS 可达性
2. 系统优化 — 启用 BBR、调整内核缓冲区、TCP Fast Open
3. 安装 Xray — 如果未安装，执行官方一键脚本
4. 生成配置 — 根据模式生成 Xray config.json
5. 配置 IPRoyal 转发 — 将 IPRoyal 住宅代理设为 Xray 的默认出口
6. 启动验证 — 检查 Xray 是否正常运行，端口是否监听

### Phase 2：订阅生成（gen-config.py）

1. 读取 Xray 配置 — 从 VPS 获取 config.json 中的 UUID、端口等参数
2. 生成 vless:// URI — 为每个节点生成标准 URI
3. 生成二维码 — 使用 qrcode 库生成 PNG 二维码
4. 生成订阅文件 — 生成 base64 编码的订阅文件
5. 生成 HTML 配置页 — 可视化配置页面，含扫码入口和手动配置说明

### Phase 3：健康检查（healthcheck.sh）

1. Xray 服务状态
2. BBR 是否启用
3. IPRoyal 代理可达性
4. 端口监听状态
5. 磁盘和内存使用

## 输出产物

```
outputs/
├── config.html               # 个人模式配置页
├── qr-ws.png                 # WS 方案二维码
├── qr-reality.png            # REALITY 方案二维码
├── subscription.txt          # 明文订阅链接
├── subscription-base64.txt   # Base64 编码订阅链接
└── team/                     # 团队模式
    ├── 张三/
    │   ├── config.html
    │   ├── qr-ws.png
    │   └── subscription.txt
    └── 李四/
```

## 节点类型

| 节点 | 协议 | 端口 | 说明 |
|------|------|------|------|
| WS 方案 | VLESS + WebSocket | 8442 + i | 兼容性最好，QX/Loon/Shadowrocket 均可用 |
| REALITY 方案 | VLESS + REALITY | 443 | 更隐蔽（伪装 Microsoft 流量），Shadowrocket 可用 |

## 安全注意事项

1. 密码通过环境变量传入，不在脚本中硬编码
2. 脚本日志中自动过滤密码字段
3. 订阅链接发布到网络时添加 Token 鉴权
4. VPS 防火墙仅开放必要端口
5. 每月运行 healthcheck.sh 检查更新

## 故障排查

| 问题 | 可能原因 | 解决方法 |
|------|---------|---------|
| SSH 连接失败 | VPS IP 或密码错误 | 检查 KiwiVM 面板 |
| Xray 启动失败 | 端口被占用 | 修改 inbound 端口，检查防火墙 |
| 客户端无法连接 | 防火墙未开放端口 | 运行 ufw allow 端口/tcp 或关防火墙 |
| 代理无流量 | IPRoyal 凭证错误 | 检查 IPRoyal 面板 |
| 速度慢 | 未开启 BBR | 运行 deploy.sh --optimize-only |
| IPRoyal 配额耗尽 | 月度流量用完 | 登录 IPRoyal 充值 |

## 维护建议

| 频率 | 操作 |
|------|------|
| 每周 | 健康检查：bash healthcheck.sh |
| 每月 | 检查 IPRoyal 配额，检查 Xray 版本 |
| 季度 | 更新 Xray 到最新版本 |
| 按需 | 新成员加入时运行团队模式部署 |

## 相关文件

| 文件 | 说明 |
|------|------|
| scripts/deploy.sh | VPS 部署脚本 |
| scripts/gen-config.py | 配置/订阅/二维码生成器 |
| scripts/healthcheck.sh | 健康检查脚本 |
| scripts/utils.sh | 共享工具函数 |
| templates/config-page.html | HTML 配置页模板 |
| env.sh | 环境变量模板 |
