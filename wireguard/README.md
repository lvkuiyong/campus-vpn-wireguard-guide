# WireGuard 配置模板说明

本目录三个文件都是**模板**，不是能直接用的配置。先按下面步骤生成密钥、填占位符，再分别放到三台设备上。

## 密钥生成（在 VPS 上执行一次）

```bash
# VPS 自己的
wg genkey | tee vps-private.key | wg pubkey > vps-public.key
# 路由器的
wg genkey | tee router-private.key | wg pubkey > router-public.key
# 手机的
wg genkey | tee phone-private.key | wg pubkey > phone-public.key
```

密钥对应关系：**私钥只放在它所属的设备上，公钥要告诉对方**。

| 谁的私钥 | 放在哪 | 对应公钥填在谁的配置里 |
|---|---|---|
| VPS 私钥 | VPS | 路由器、手机配置里的 VPS 公钥 |
| 路由器私钥 | 路由器 | VPS 配置里的路由器公钥 |
| 手机私钥 | 手机 | VPS 配置里的手机公钥 |

## 占位符说明

| 占位符 | 填什么 |
|---|---|
| `<YOUR_VPS_IP>` | VPS 的公网 IP 或域名 |
| `<YOUR_WG_PORT>` | WireGuard 监听端口，默认 `51820` |
| `<YOUR_WG_NETWORK>` | WireGuard 内网网段，示例 `10.200.200.0/24`，必须不与校园网段、路由器 LAN 冲突 |
| `<WG_VPS_ADDRESS>` | VPS 在 WireGuard 内网的地址，示例 `10.200.200.1/24` |
| `<WG_ROUTER_ADDRESS>` | 路由器在 WireGuard 内网的地址，示例 `10.200.200.2/24` |
| `<WG_PHONE_ADDRESS>` | 手机在 WireGuard 内网的地址，示例 `10.200.200.3/24` |
| `<YOUR_ROUTER_LAN>` | 路由器 LAN 网段，例如 `192.168.x.0/24`（按自己 LAN 填） |
| `<YOUR_CAMPUS_SUBNET>` | 校园网段，例如 `10.x.0.0/16`（按自己校园网填） |
| `<YOUR_VPS_PRIVATE_KEY>` / `<YOUR_ROUTER_PRIVATE_KEY>` / `<YOUR_PHONE_PRIVATE_KEY>` | 各自用 `wg genkey` 现生成的私钥 |
| `<VPS_PUBLIC_KEY>` / `<ROUTER_PUBLIC_KEY>` / `<PHONE_PUBLIC_KEY>` | 各自用 `wg pubkey` 算出的公钥 |

## 三个文件

| 文件 | 放到哪 |
|---|---|
| `vps-server.conf.example` | VPS，`/etc/wireguard/wg0.conf` |
| `openwrt-router.conf.example` | OpenWrt 路由器，见文件内 UCI / 纯配置两种写法 |
| `phone.conf.example` | 手机，WireGuard App 导入（文件或扫码） |

## 分流说明（手机）

手机模板默认是分流：AllowedIPs 只写 WireGuard 内网、路由器 LAN、校园网段，平时上网不走 VPN。
想临时全量走 VPN 时，把手机 AllowedIPs 改成 `0.0.0.0/0`，用完改回来。
