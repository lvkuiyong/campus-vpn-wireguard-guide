#!/usr/bin/env bash
# ============================================================
# VPS 端 WireGuard 中转准备脚本（模板）
# 用途：在一台有公网 IP 的 VPS 上装 WireGuard、开 IP 转发、
#       放行 WireGuard 端口。跑完再按 wireguard/ 里的模板
#       手工配 /etc/wireguard/wg0.conf。
#
# 这是模板脚本：里面只有占位符，没有任何真实地址、网段或密钥。
# 用法：
#   1. 把 <YOUR_WG_PORT> 换成你要用的端口（默认 51820）
#   2. chmod +x setup-vps.sh && sudo ./setup-vps.sh
#   3. 再按 wireguard/README.md 生成三方密钥、填好配置
# 适用：Debian / Ubuntu（apt）；其他发行版把 apt 换成自己的包管理器。
# ============================================================
set -euo pipefail

WG_PORT="${WG_PORT:-<YOUR_WG_PORT>}"

echo "== 1. 安装 WireGuard =="
apt update
apt install -y wireguard wireguard-tools

echo "== 2. 开 IP 转发（重启后仍生效） =="
if ! grep -q "^net.ipv4.ip_forward=1" /etc/sysctl.conf 2>/dev/null; then
  echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf
fi
sysctl -p

echo "== 3. 防火墙放行 WireGuard 端口（UFW 示例） =="
# 如果你的 VPS 用的是云厂商安全组，记得在控制台里也放行这个 UDP 端口；
# 如果没装 UFW，下面这行会报错，跳过即可，改用自己的防火墙放行。
if command -v ufw >/dev/null 2>&1; then
  ufw allow "${WG_PORT}"/udp || true
else
  echo "未安装 ufw，请用自己的防火墙放行 ${WG_PORT}/udp"
fi

echo "== 完成 =="
echo "下一步："
echo "  1. 按 wireguard/README.md 生成 VPS / 路由器 / 手机三对密钥"
echo "  2. 按 wireguard/vps-server.conf.example 写好 /etc/wireguard/wg0.conf"
echo "  3. 启动：systemctl enable --now wg-quick@wg0"
echo "  4. 检查：wg show（应看到路由器和手机两个 Peer 的握手）"
