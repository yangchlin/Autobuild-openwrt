#!/bin/sh
#
# One-shot non-interactive wrapper for /usr/sbin/headscale-setup.
# Reads the domain and Aliyun DNS credentials from the UCI setup section
# (/etc/config/headscale, section 'setup').
#

MARK=/etc/headscale-setup.done
LOG=/var/log/headscale-setup.log

DOMAIN="$(uci -q get headscale.setup.domain)"
HTTPS_PORT="$(uci -q get headscale.setup.https_port)"
ACME_EMAIL="$(uci -q get headscale.setup.acme_email)"
TAILNET_DOMAIN="$(uci -q get headscale.setup.tailnet_domain)"
ALIYUN_ACCESS_KEY_ID="$(uci -q get headscale.setup.aliyun_access_key_id)"
ALIYUN_ACCESS_KEY_SECRET="$(uci -q get headscale.setup.aliyun_access_key_secret)"

[ -n "$DOMAIN" ] || exit 0
[ -n "$ALIYUN_ACCESS_KEY_ID" ] || exit 0
[ -n "$ALIYUN_ACCESS_KEY_SECRET" ] || exit 0

SETUP_HASH="$(printf '%s|%s|%s|%s|%s|%s' \
    "$DOMAIN" "$HTTPS_PORT" "$ACME_EMAIL" "$TAILNET_DOMAIN" \
    "$ALIYUN_ACCESS_KEY_ID" "$ALIYUN_ACCESS_KEY_SECRET" | md5sum | awk '{print $1}')"

if [ -f "$MARK" ] && [ "$(cat "$MARK" 2>/dev/null)" = "$SETUP_HASH" ]; then
    exit 0
fi

mkdir -p /var/log
umask 077
exec >>"$LOG" 2>&1
echo "=== $(date '+%Y-%m-%d %H:%M:%S') headscale auto setup start"

# Wait for a default route (up to 120 s) before asking ACME for a certificate.
i=0
while [ "$i" -lt 60 ]; do
    if ip route 2>/dev/null | grep -q '^default' || \
       ip -6 route 2>/dev/null | grep -q '^default'; then
        break
    fi
    i=$((i + 1))
    sleep 2
done

HTTPS_PORT="${HTTPS_PORT:-8443}"
ACME_EMAIL="${ACME_EMAIL:-admin@$DOMAIN}"
if [ -z "${TAILNET_DOMAIN:-}" ]; then
    ROOT="$(printf '%s' "$DOMAIN" | awk -F. '{ if (NF >= 2) print $(NF-1)"."$NF; else print $0 }')"
    TAILNET_DOMAIN="tailnet.$ROOT"
fi

export DOMAIN HTTPS_PORT ACME_EMAIL TAILNET_DOMAIN
export ALIYUN_ACCESS_KEY_ID ALIYUN_ACCESS_KEY_SECRET

if /usr/sbin/headscale-setup; then
    printf '%s\n' "$SETUP_HASH" > "$MARK"
    echo "=== $(date '+%Y-%m-%d %H:%M:%S') headscale auto setup ok"
    logger -t headscale-setup "Headscale 自动初始化完成"
    exit 0
else
    rc=$?
    echo "=== $(date '+%Y-%m-%d %H:%M:%S') headscale auto setup failed, rc=$rc"
    logger -t headscale-setup "Headscale 自动初始化失败，rc=$rc，查看 $LOG"
    exit "$rc"
fi
