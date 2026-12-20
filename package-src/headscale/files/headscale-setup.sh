#!/bin/sh
#
# 一次性初始化 Headscale + ACME(阿里云 DNS-01)，之后可在 LuCI 中管理。
# 用法：/usr/sbin/headscale-setup
#
set -eu

if [ "$(id -u)" != "0" ]; then
  echo "请用 root 运行。" >&2
  exit 1
fi

for f in /etc/init.d/headscale /etc/init.d/acme /usr/lib/acme/client/dnsapi/dns_ali.sh; do
  [ -e "$f" ] || {
    echo "缺少 $f，请先安装 headscale、acme-acmesh、acme-acmesh-dnsapi。" >&2
    exit 1
  }
done

valid_domain() {
  printf '%s\n' "$1" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$'
}

DOMAIN="${DOMAIN:-}"
if [ -z "$DOMAIN" ]; then
  printf 'Headscale 域名（例如 hs.example.com）: '
  read -r DOMAIN
fi
if [ -z "${DOMAIN:-}" ] || ! valid_domain "$DOMAIN"; then
  echo "错误：域名格式不正确。" >&2
  exit 1
fi

HTTPS_PORT="${HTTPS_PORT:-}"
if [ -z "$HTTPS_PORT" ]; then
  printf 'HTTPS 高位端口（默认 8443，不要用 80/443）[8443]: '
  read -r INPUT_PORT
  HTTPS_PORT="${INPUT_PORT:-8443}"
fi
case "$HTTPS_PORT" in
  ''|*[!0-9]*)
    echo "错误：端口格式不正确。" >&2
    exit 1
    ;;
esac
if [ "$HTTPS_PORT" -lt 1 ] || [ "$HTTPS_PORT" -gt 65535 ]; then
  echo "错误：端口范围应为 1-65535。" >&2
  exit 1
fi
if [ "$HTTPS_PORT" -eq 80 ] || [ "$HTTPS_PORT" -eq 443 ]; then
  echo "错误：80/443 无法放行，请使用 8443 等高位端口。" >&2
  exit 1
fi

ACME_EMAIL="${ACME_EMAIL:-}"
if [ -z "$ACME_EMAIL" ]; then
  printf 'ACME 账号邮箱 [admin@%s]: ' "$DOMAIN"
  read -r INPUT_EMAIL
  ACME_EMAIL="${INPUT_EMAIL:-admin@$DOMAIN}"
fi

if [ -z "${TAILNET_DOMAIN+x}" ]; then
  ROOT="$(printf '%s' "$DOMAIN" | awk -F. '{ if (NF >= 2) print $(NF-1)"."$NF; else print $0 }')"
  DEFAULT_TAILNET="tailnet.${ROOT}"
  printf 'MagicDNS 基础域名 [%s]: ' "$DEFAULT_TAILNET"
  read -r INPUT_TAILNET
  TAILNET_DOMAIN="${INPUT_TAILNET:-$DEFAULT_TAILNET}"
fi
if [ -z "${TAILNET_DOMAIN:-}" ] || ! valid_domain "$TAILNET_DOMAIN"; then
  echo "错误：MagicDNS 基础域名格式不正确。" >&2
  exit 1
fi
INVALID_TAILNET=0
if [ "$TAILNET_DOMAIN" = "$DOMAIN" ]; then
  INVALID_TAILNET=1
fi
case "$DOMAIN" in
  *."$TAILNET_DOMAIN") INVALID_TAILNET=1 ;;
esac
if [ "$INVALID_TAILNET" -eq 1 ]; then
  echo "错误：MagicDNS 基础域名不能与 Headscale 域名相同，也不能是它的父域名。" >&2
  exit 1
fi

ALIYUN_ACCESS_KEY_ID="${ALIYUN_ACCESS_KEY_ID:-}"
if [ -z "$ALIYUN_ACCESS_KEY_ID" ]; then
  printf '阿里云 DNS AccessKey ID（建议使用仅有 DNS 权限的 RAM 子账号）: '
  read -r ALIYUN_ACCESS_KEY_ID
fi
ALIYUN_ACCESS_KEY_SECRET="${ALIYUN_ACCESS_KEY_SECRET:-}"
if [ -z "$ALIYUN_ACCESS_KEY_SECRET" ]; then
  printf '阿里云 DNS AccessKey Secret（输入不显示）: '
  stty -echo 2>/dev/null || true
  read -r ALIYUN_ACCESS_KEY_SECRET
  stty echo 2>/dev/null || true
  printf '\n'
fi
if [ -z "${ALIYUN_ACCESS_KEY_ID:-}" ] || [ -z "${ALIYUN_ACCESS_KEY_SECRET:-}" ]; then
  echo "错误：阿里云 AccessKey ID/Secret 不能为空。" >&2
  exit 1
fi

# ---------- 配置 ACME（阿里云 DNS-01）----------
if ! uci -q get acme.@acme[0] >/dev/null 2>&1; then
  uci add acme acme >/dev/null
fi
uci set acme.@acme[0].account_email="$ACME_EMAIL"

uci set acme.headscale=cert
uci set acme.headscale.enabled='1'
uci -q delete acme.headscale.domains || true
uci add_list acme.headscale.domains="$DOMAIN"
uci set acme.headscale.validation_method='dns'
uci set acme.headscale.dns='dns_ali'
uci -q delete acme.headscale.credentials || true
uci add_list acme.headscale.credentials="Ali_Key=\"${ALIYUN_ACCESS_KEY_ID}\""
uci add_list acme.headscale.credentials="Ali_Secret=\"${ALIYUN_ACCESS_KEY_SECRET}\""
uci set acme.headscale.key_type='ec256'
uci set acme.headscale.staging='0'
uci commit acme

/etc/init.d/acme enable
/etc/init.d/acme start 2>/dev/null || true
/etc/init.d/acme renew

CERT="/etc/ssl/acme/${DOMAIN}.fullchain.crt"
KEY="/etc/ssl/acme/${DOMAIN}.key"
i=0
while [ ! -s "$CERT" ] || [ ! -s "$KEY" ]; do
  i=$((i + 1))
  if [ "$i" -ge 90 ]; then
    echo "错误：证书申请超时或失败，请查看 logread -e acme。" >&2
    exit 1
  fi
  sleep 2
done
echo "证书已就绪：$CERT"

# ---------- 配置 Headscale UCI ----------
uci -q get headscale.server >/dev/null 2>&1 || {
  echo "错误：缺少 /etc/config/headscale 的 server 配置。" >&2
  exit 1
}

uci set headscale.server.enabled='1'
uci set headscale.server.server_url="https://${DOMAIN}:${HTTPS_PORT}"
uci set headscale.server.listen_addr="0.0.0.0:${HTTPS_PORT}"
uci set headscale.server.use_system_cert='0'
uci set headscale.server.tls_cert_path="$CERT"
uci set headscale.server.tls_key_path="$KEY"
uci set headscale.server.open_firewall='1'
uci set headscale.derp.embedded_enabled='1'
uci -q delete headscale.derp.urls || true
uci set headscale.derp.stun_listen_addr='0.0.0.0:3478'
uci set headscale.dns.base_domain="$TAILNET_DOMAIN"
uci commit headscale

# ---------- OpenWrt 防火墙 ----------
if uci -q show firewall 2>/dev/null | grep -q "\.name='wan'"; then
  uci set firewall.headscale=rule
  uci set firewall.headscale.name='Allow-Headscale-HTTPS'
  uci set firewall.headscale.src='wan'
  uci set firewall.headscale.proto='tcp'
  uci set firewall.headscale.dest_port="$HTTPS_PORT"
  uci set firewall.headscale.target='ACCEPT'

  uci set firewall.headscale_stun=rule
  uci set firewall.headscale_stun.name='Allow-Headscale-STUN'
  uci set firewall.headscale_stun.src='wan'
  uci set firewall.headscale_stun.proto='udp'
  uci set firewall.headscale_stun.dest_port='3478'
  uci set firewall.headscale_stun.target='ACCEPT'

  uci commit firewall
  /etc/init.d/firewall reload
  echo "已放行 WAN 入站 TCP ${HTTPS_PORT} 和 UDP 3478。"
else
  echo "未找到 wan 防火墙区域（可能是旁路由模式）。"
  echo "请在主路由把外部 TCP ${HTTPS_PORT} 和 UDP 3478 转发到本机 LAN IP。"
fi

# ---------- 启动 Headscale ----------
/etc/init.d/headscale enable
/etc/init.d/headscale restart
sleep 2
if ! /etc/init.d/headscale running; then
  echo "错误：Headscale 启动失败，查看 /var/log/headscale/headscale.log。" >&2
  exit 1
fi

echo
echo "初始化完成。"
echo "在 LuCI 中进入：VPN -> HeadScale"
echo "  - Users：创建用户"
echo "  - Pre-Auth Keys：生成客户端加入密钥"
echo "  - Nodes：管理节点和子网路由"
echo "  - Settings：修改服务端配置"
echo "客户端登录命令示例："
echo "  tailscale up --login-server https://${DOMAIN}:${HTTPS_PORT} --auth-key <密钥>"
