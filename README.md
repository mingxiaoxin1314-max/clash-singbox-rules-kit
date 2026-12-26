# clash-singbox-rules-kit

桌面与家庭网络代理配置与诊断工具集。提供开箱即用的 Clash Verge Rev (Mihomo) 防 DNS 泄漏覆写脚本、sing-box 1.10+ 标准配置模板、NAS Docker 守护进程 `systemd` 代理注入脚本，以及跨平台本地网络连通性与 TLS 握手自检工具。

---

## 目录

- [项目结构](#项目结构)
- [快速上手](#快速上手)
- [核心组件说明](#核心组件说明)
  - [1. Clash Verge Rev (Mihomo) 扩展覆写脚本](#1-clash-verge-rev-mihomo-扩展覆写脚本)
  - [2. sing-box 1.10+ 通用配置模板](#2-sing-box-110-通用配置模板)
  - [3. NAS / Linux Docker systemd 代理脚本](#3-nas--linux-docker-systemd-代理脚本)
  - [4. 跨平台网络与代理自检脚本](#4-跨平台网络与代理自检脚本)
- [常见问题 (FAQ)](#常见问题-faq)
- [延伸参考](#延伸参考)
- [开源协议](#开源协议)

---

## 项目结构

```text
clash-singbox-rules-kit/
├── clash-verge/
│   └── dns-fakeip-override.js       # Clash Verge Rev 全局扩展覆写脚本（Fake-IP + 防泄漏 + 局域网放行）
├── sing-box/
│   └── config-1.10-template.json    # sing-box 1.10+ 规范通用配置模板（rule_set + sniff/hijack-dns）
├── nas/
│   └── docker-systemd-proxy.sh      # 群晖 DSM 7.2+ / 飞牛 fnOS / Debian Docker 代理一键配置脚本
├── scripts/
│   ├── check-network.ps1            # Windows PowerShell 网络、Fake-IP 与 TLS 握手自检脚本
│   └── check-network.sh             # Linux / macOS Bash 网络、Fake-IP 与 TLS 握手自检脚本
├── .gitignore
├── LICENSE
└── README.md
```

---

## 快速上手

```bash
git clone https://github.com/mingxiaoxin1314-max/clash-singbox-rules-kit.git
cd clash-singbox-rules-kit
```

按需取用对应平台的配置文件或脚本：

- **Windows 桌面端自检**：
  ```powershell
  .\scripts\check-network.ps1 -ProxyHost 127.0.0.1 -ProxyPort 7890
  ```
- **Linux / macOS 终端自检**：
  ```bash
  chmod +x ./scripts/check-network.sh
  ./scripts/check-network.sh --host 127.0.0.1 --port 7890
  ```
- **NAS / 服务器 Docker 代理配置**：
  ```bash
  chmod +x ./nas/docker-systemd-proxy.sh
  sudo ./nas/docker-systemd-proxy.sh --proxy http://192.168.1.10:7890
  ```

---

## 核心组件说明

### 1. Clash Verge Rev (Mihomo) 扩展覆写脚本

文件位置：`clash-verge/dns-fakeip-override.js`

**主要特性**：
- **防 DNS 泄漏**：强制启用 `enhanced-mode: fake-ip`（网段 `198.18.0.1/16`）与 `respect-rules: true`，并配置 `nameserver-policy` 对国内域名 (`geosite:cn,private`) 与海外域名 (`geosite:geolocation-!cn`) 进行 DoH 分流解析。
- **TUN DNS 劫持**：自动补全 `tun.dns-hijack`（`any:53` 与 `tcp://any:53`），同时保留用户原有的 TUN 开关状态。
- **局域网与 macOS AirDrop 放行**：在规则列表最前端注入 `*.local`、`*.lan`、`*.home.arpa`、RFC1918 内网段及 `GEOIP,LAN,DIRECT,no-resolve`，并在 `fake-ip-filter` 与 `sniffer.skip-domain` 中排除本地域名，避免影响局域网设备发现与隔空投送。
- **策略组自适应**：自动识别订阅中的主策略组（如 `节点选择`、`PROXY` 等），不破坏原有节点列表。

**使用方式**：
1. 打开 Clash Verge Rev，进入 **订阅** 页面；
2. 右键目标订阅，选择 **编辑扩展脚本 (Script)**；
3. 将 `clash-verge/dns-fakeip-override.js` 的内容完整粘贴并保存，随后重载配置即可。

> 更多关于订阅导入、策略组编排与规则调试的完整流程，可参考梯云社网络性能独立审计实验室整理的 [2026 最新 Clash Verge Rev 零基础教程：从订阅导入到分流规则全配置](https://tiyunclub.com/posts/14-clash-verge-rev-complete-guide/)。

---

### 2. sing-box 1.10+ 通用配置模板

文件位置：`sing-box/config-1.10-template.json`

**规范适配说明**：
- 严格遵循 sing-box 1.10+（兼容 1.11+）配置格式，**不含任何已废弃字段**（如旧版 `inbound.sniff`、`geosite`/`geoip` 内联路由字段及 `dns` 类型 outbound）。
- 使用 `route.rules` 中的 `"action": "sniff"` 与 `"protocol": "dns", "action": "hijack-dns"` 完成流量嗅探与 DNS 劫持。
- 使用 `route.rule_set` 加载远程二进制规则集（`.srs`），实现国内直连 (`geosite-cn`、`geoip-cn`) 与海外分流 (`geosite-geolocation-!cn`)。
- 预置 `tun` 与 `mixed`（默认 `127.0.0.1:7890`）双入站，方便桌面端与旁路由场景灵活切换。

**使用前准备**：
将 `outbounds` 中 `tag: "node-example"` 节点内的 `server`、`server_port`、`uuid` 及 `tls.server_name` 替换为实际服务端参数后，使用官方命令校验合法性：

```bash
sing-box check -c sing-box/config-1.10-template.json
```

> 若需深入了解多平台客户端导入与规则集进阶配置，可参阅 [Sing-box 客户端使用指南：新一代全平台通用配置与规则分流](https://tiyunclub.com/posts/16-sing-box-cross-platform-guide/)。

---

### 3. NAS / Linux Docker systemd 代理脚本

文件位置：`nas/docker-systemd-proxy.sh`

**适用环境**：
- **群晖 Synology DSM 7.2+**（自动识别 `pkg-ContainerManager-dockerd.service` 及旧版 `pkg-Docker-dockerd.service`）
- **飞牛 fnOS / Debian / Ubuntu**（自动识别 `docker.service`）

**常用命令**：

```bash
# 查看当前检测到的 Docker 服务单元与代理状态
./nas/docker-systemd-proxy.sh --status

# 预演写入操作（不实际修改系统）
./nas/docker-systemd-proxy.sh --proxy http://192.168.1.10:7890 --dry-run

# 写入代理并自动放行内网段，随后重载并重启 Docker 守护进程
sudo ./nas/docker-systemd-proxy.sh --proxy http://192.168.1.10:7890

# 一键清理已配置的 systemd 代理
sudo ./nas/docker-systemd-proxy.sh --unset
```

脚本默认注入的 `NO_PROXY` 包含 `localhost,127.0.0.1,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,.local,.lan,.home.arpa`，确保局域网私有镜像仓库与容器间内网通信不经过代理。

> 关于群晖 Container Manager、飞牛 fnOS 以及容器内元信息刮削（如 TMDB）的网络排障细节，可参考 [群晖 NAS (DSM 7.2) 与飞牛 fnOS 代理配置指南](https://tiyunclub.com/posts/60-synology-nas-fnos-proxy-docker-tmdb-guide/)。

---

### 4. 跨平台网络与代理自检脚本

文件位置：
- Windows：`scripts/check-network.ps1`
- Linux / macOS：`scripts/check-network.sh`

**检测项目**：
1. **本地端口连通性**：验证代理监听端口（默认 `127.0.0.1:7890`）TCP 握手是否正常；
2. **环境与系统代理状态**：输出当前 Shell 环境变量及 Windows 注册表系统代理状态；
3. **DNS 解析与 Fake-IP 命中检测**：检查域名解析结果是否落入 `198.18.0.0/15` 网段，辅助判断 Fake-IP 是否接管成功；
4. **HTTPS/TLS 握手与延迟测试**：通过指定代理发起 `HEAD` 请求，校验 TLS 握手与响应状态码。

---

## 常见问题 (FAQ)

**1. 开启代理后，浏览器仍出现 DNS 泄漏或部分海外站点解析缓慢怎么办？**
- 确认客户端已开启 Fake-IP 模式与 `dns-hijack`，并检查本机网卡或路由器是否强制下发了本地运营商 IPv6 DNS。
- 可结合自检脚本确认海外域名是否返回 `198.18.x.x`，详细排查方法见 [开启代理后电脑 DNS 泄漏如何检测与修复](https://tiyunclub.com/posts/49-dns-leak-detection-fix/)。

**2. 在 macOS 上使用 Fake-IP 模式后，AirDrop 无法发现附近设备？**
- 本仓库的 `clash-verge/dns-fakeip-override.js` 已在 `fake-ip-filter`、`sniffer.skip-domain` 和前置 `rules` 中放行 `*.local` 与组播/私有网段（`224.0.0.0/4`、`169.254.0.0/16`），如仍异常请检查系统防火墙设置或关闭严格路由 (`strict-route`) 后重试。

**3. 群晖 DSM 7.2 执行脚本后拉取镜像仍超时？**
- 请确认局域网代理端（如旁路由或宿主机客户端）已开启 **允许局域网连接 (Allow LAN)**，且 NAS 防火墙未拦截出站端口；随后运行 `docker info | grep -i proxy` 确认环境变量已生效。

---

## 延伸参考

更多全平台客户端下载、版本对照与网络排障文档，可访问梯云社网络性能独立审计实验室聚合页：
- [全平台代理客户端配置与工具排障指南](https://tiyunclub.com/tools.html)

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
