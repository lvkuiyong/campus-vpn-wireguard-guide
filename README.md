# 回校园网 VPN 指南：无公网 IP 的 WireGuard 中转方案

人在外面（比如手机流量），想连回校园网里的内网，但接校园网的 OpenWrt 路由器在 NAT 后面、没有公网 IP，端口转发走不通。

这个仓库讲怎么做：**路由器和手机都主动向外连到一台有公网 IP 的中转服务器（VPS），在中间会合**，从而绕过 NAT，手机就像接进了校园内网一样。

> ⚠️ 这是一份通用指南和配置模板，不是针对某一台设备或某一个校园写的。
> 所有配置文件里的地址、网段、密钥都是占位符，**请按自己的实际情况填写，不要把填好真实值的配置公开**。

## 适用场景

- 路由器在校园网 NAT 后面，没有公网 IP，无法从外网直接连入
- 路由器跑 OpenWrt，资源有限，装不了重的 VPN 软件
- 手头有一台有公网 IP 的 VPS（任何云厂商的都行），愿意自己维护一个中转节点
- 只想在需要时连回内网访问内网服务，不想全量流量都走 VPN

不适用：路由器本身有公网 IP（直接在路由器上开 WireGuard 服务端更简单）；只想访问一台内网设备（用 SSH 端口转发就够了）；学校明确禁止私自搭建内网穿透——请先确认规定。

## 方案总览

### 为什么 NAT 后面连不回

```
手机（外网）──✕──▶ 校园网 NAT ──▶ OpenWrt 路由器（无公网 IP）
```

外网的包到了校园网出口就不知道该发给哪台内网设备，端口转发也无从谈起。所以办法不是“从外面打进来”，而是**让路由器主动连出去**，和手机在中间点会合。

### 架构图（文字版）

```
手机（流量 / Wi-Fi）
    │  WireGuard，主动连出
    ▼
中转 VPS（有公网 IP，监听 WireGuard 端口）
    ▲
    │  WireGuard，主动连出，PersistentKeepalive 保持在线
OpenWrt 路由器（校园网 NAT 后面）
    │
    ▼
校园内网（内网服务、内网设备）
```

两边都主动向外连，NAT 两端都不用开端口。VPS 只负责转发 WireGuard 隧道里的流量，不跑别的服务。

### 三种方案对比

| 方案 | 需要 VPS | 路由器资源占用 | 搭建难度 | 延迟 | 适用情况 |
|---|---|---|---|---|---|
| **WireGuard 经 VPS 中转（首选）** | 需要一台有公网 IP 的 VPS | 很小（内核模块 + 轻量工具） | 中等，要自己配密钥、路由、防火墙 | 多一跳中转，取决于 VPS 位置 | 资源有限的路由器；想自己掌控中转节点 |
| **ZeroTier（备选）** | 不需要，用 ZeroTier 的中转网络 | 中等 | 简单，加同一个网络就行 | 走第三方中转，一般比自建 VPS 高 | 没有 VPS；路由器装得下 ZeroTier |
| **Tailscale（备选）** | 不需要，用 Tailscale 的协调与中转 | 相对较大 | 最简单，装客户端、批子网路由 | 打洞成功时低，直连失败走中继 | 路由器资源充足、追求开箱即用 |

更详细的对比见 [docs/comparison.md](docs/comparison.md)。

**为什么首选 WireGuard 经 VPS 中转：** 最轻、最省资源，适合低内存路由器；不依赖第三方账号体系，密钥和路由都在自己手里；代价是要自己维护 VPS、自己分发密钥，手机和路由器两端配置改动都要手动同步。

## 快速开始（首选方案）

下面用一个贯穿全篇的示例网段讲步骤：WireGuard 内网用 `10.200.200.0/24`（**示例**，请换成你自己的、且不与校园网段、路由器 LAN 冲突的私有网段），三方地址分配如下：

| 节点 | WireGuard 内网地址（示例） |
|---|---|
| VPS（中转） | `10.200.200.1` |
| OpenWrt 路由器 | `10.200.200.2` |
| 手机 | `10.200.200.3` |

### 第 1 步：生成密钥（三方各一对）

在 VPS 上执行，每对只生成一次，私钥只留给自己，**绝不要公开**：

```bash
# VPS 自己的
wg genkey | tee vps-private.key | wg pubkey > vps-public.key
# 路由器的
wg genkey | tee router-private.key | wg pubkey > router-public.key
# 手机的
wg genkey | tee phone-private.key | wg pubkey > phone-public.key
```

三对密钥的对应关系：

| 谁的私钥 | 放在哪 | 对应公钥要给谁 |
|---|---|---|
| VPS 私钥 | VPS 配置 | 路由器、手机配置里填 VPS 公钥 |
| 路由器私钥 | 路由器配置 | VPS 配置里填路由器公钥 |
| 手机私钥 | 手机配置 | VPS 配置里填手机公钥 |

### 第 2 步：配 VPS（中转）

模板在 [wireguard/vps-server.conf.example](wireguard/vps-server.conf.example)，按里面注释把占位符换成真值，重点三项：

1. VPS 自己的私钥、监听端口（默认 `51820/UDP`）
2. 两个 Peer：路由器和手机的公钥、各自的 WireGuard 内网地址
3. **给路由器配子网路由**：VPS 上要允许并转发路由器后面的网段（路由器 LAN、校园网段），否则手机只能到路由器，到不了内网

VPS 还要做两件事（见 [scripts/setup-vps.sh](scripts/setup-vps.sh)）：

```bash
# 开 IP 转发（重启后仍生效）
echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf
sysctl -p
# 防火墙放行 WireGuard 端口（示例为 UFW，请按自己 VPS 的防火墙换）
ufw allow <YOUR_WG_PORT>/udp
```

### 第 3 步：配 OpenWrt 路由器

模板在 [wireguard/openwrt-router.conf.example](wireguard/openwrt-router.conf.example)，要点：

- 路由器上装 WireGuard：`opkg update && opkg install wireguard-tools luci-proto-wireguard`（按自己 OpenWrt 版本和源换包名）
- 填 VPS 公钥、VPS 公网地址、自己的私钥和 `10.200.200.2`
- `PersistentKeepalive = 25`，让路由器一直在线，NAT 映射不断
- `MTU = 1420`（WireGuard 常用值，见排障）
- AllowedIPs 只写 WireGuard 内网网段，不要写 `0.0.0.0/0`，否则路由器自己的上网流量也会进隧道

配置持久化：OpenWrt 的 WireGuard 配置写进 `/etc/config/network`（UCI）才会随重启保留，模板里给了 UCI 写法和纯 `wg` 配置两种形式，任选其一。

### 第 4 步：配手机

模板在 [wireguard/phone.conf.example](wireguard/phone.conf.example)，手机装官方 WireGuard App，导入配置文件或扫码：

- **分流（推荐）**：AllowedIPs 只写 WireGuard 内网网段、路由器 LAN、校园网段，平时上网不走 VPN，省流量
- **全量（偶尔用）**：想让手机看起来像校园网 IP 时，临时把 AllowedIPs 改成 `0.0.0.0/0`，用完改回来
- 平时只在需要回校园网时打开，用完关掉

### 第 5 步：验证

按顺序逐项确认，见 [docs/troubleshooting.md](docs/troubleshooting.md)：

1. VPS 上 `wg show` 能看到路由器和手机两个 Peer，都有最近握手时间
2. 手机 ping `10.200.200.1`（VPS）和 `10.200.200.2`（路由器）通
3. 手机能打开路由器 LAN 里的内网服务（如路由器管理页）
4. 手机能访问校园网段里的内网服务

哪一步不通，先看排障文档里对应的条目。

## 目录结构

```
campus-vpn-wireguard-guide/
├── README.md                      # 本文件：总览、对比、部署步骤
├── LICENSE                        # MIT
├── wireguard/
│   ├── README.md                  # 密钥生成、占位符说明、三方配置关系
│   ├── vps-server.conf.example    # VPS 端模板（中转）
│   ├── openwrt-router.conf.example # OpenWrt 路由器端模板
│   └── phone.conf.example         # 手机端模板（分流版）
├── scripts/
│   └── setup-vps.sh               # VPS 端一键准备脚本模板（装 WireGuard、开转发、放行端口）
└── docs/
    ├── comparison.md              # 三种方案详细对比与取舍
    └── troubleshooting.md         # 验证步骤与常见排障
```

## 安全提醒

- **只连自己的内网。** 这套方案是给自己回自己内网用的，不要把校园内网暴露给外人，不要替别人搭桥。
- **密钥不要公开。** 私钥只放在它所属的设备上；填好真实值的配置文件不要提交到公开仓库、不要发到群里、不要截图外传。密钥一旦泄露，立刻在三方重新生成并替换。
- **VPS 防火墙只开 WireGuard 一个端口。** 不要顺手多开管理端口；SSH 建议改成密钥登录。
- **遵守学校网络管理规定。** 搭内网穿透之前，先确认学校是否允许，避免给自己找麻烦。
- **VPS 是单点。** VPS 到期、挂了或换 IP，中转就断了，手机和路由器两端配置都要跟着改；建议提前准备好 ZeroTier 之类的备用路线（见对比文档）。

## 常见问题

**Q：路由器有公网 IP，还需要 VPS 中转吗？**
不需要。直接在路由器上开 WireGuard 服务端，手机直连路由器就行，本仓库的 VPS 模板用不上。

**Q：为什么不用 Tailscale / ZeroTier 当首选？**
它们更省事，但要装客户端、走第三方中转，资源占用也更大。低内存路由器可能装不下、跑不稳；WireGuard 是最轻的，所以是首选。资源充足的路由器直接用 Tailscale 更省事，见对比文档。

**Q：手机全量走 VPN 有什么坏处？**
所有流量都绕中转，费流量、延迟高，还可能让常用服务觉得 IP 异常。平时用分流，只在需要时切全量。

**Q：VPS 换 IP 了怎么办？**
VPS 公钥和密钥不用换，只改路由器和手机配置里的 Endpoint（VPS 地址），改完重启各自的 WireGuard 接口。

**Q：能同时连多部手机吗？**
能。每部手机单独生成一对密钥，在 VPS 配置里加一个 Peer（地址依次往后排），不要共用同一套密钥和地址。

## 许可证

MIT，见 [LICENSE](LICENSE)。
