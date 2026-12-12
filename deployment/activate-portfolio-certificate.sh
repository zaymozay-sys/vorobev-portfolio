#!/usr/bin/env bash
# Fix TLS for the already deployed portfolio only.
set -Eeuo pipefail
umask 022
domain=asvorobev.ru
ip=194.147.114.248
base=/srv/asvorobev-portfolio
conf=/etc/nginx/sites-available/asvorobev-portfolio
enabled=/etc/nginx/sites-enabled/asvorobev-portfolio
[[ $EUID -eq 0 ]] || { echo "Run on the VPS as root"; exit 1; }
[[ -f "$conf" && ! -L "$conf" && -L "$enabled" && "$(readlink -f "$enabled")" == "$conf" ]]
grep -Fxq '# Managed by asvorobev portfolio deploy' "$conf"
grep -Fq '<title>Александр Воробьев' "$base/current/index.html"
# Stop only our earlier automatic deployment, to prevent conflicting edits.
systemctl stop asvorobev-finish.service 2>/dev/null || true
nginx -t
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cert=/etc/letsencrypt/live/asvorobev.ru
# Check the actual local HTTPS response first; never ignore certificate errors.
if curl --noproxy '*' -fsS --max-time 10 --resolve "$domain:443:$ip" "https://$domain/" -o "$tmp/live" 2>/dev/null && cmp -s "$tmp/live" "$base/current/index.html"; then
    echo "HTTPS PORTFOLIO OK"; exit 0
fi
# Check only the main domain; www is not required for initial launch.
python3 - "$ip" <<'PY'
import socket, sys
ok=True
for h in ("asvorobev.ru",):
    try: ips={a[4][0] for a in socket.getaddrinfo(h,80)}
    except OSError: ips=set()
    print(h, ", ".join(sorted(ips)) or "not resolved")
    ok=ok and ips=={sys.argv[1]}
sys.exit(0 if ok else 1)
PY
# Confirm that the HTTP vhost serves the portfolio, not FotoKot.
curl --noproxy '*' -fsS --max-time 10 --resolve "$domain:80:$ip" "http://$domain/" -o "$tmp/http"
if ! cmp -s "$tmp/http" "$base/current/index.html"; then
    echo "HTTP vhost does not serve the expected portfolio; stopped."; exit 1
fi
# Use the certificate already issued; no new ACME request.
[[ -s "$cert/fullchain.pem" && -s "$cert/privkey.pem" ]]
openssl x509 -in "$cert/fullchain.pem" -noout -checkhost "$domain" -checkend 0
nginx -T > "$tmp/nginx-all.conf" 2> "$tmp/nginx-dump.err"
# Match an explicit IP listener only if already in use by nginx.
# Introducing a new IP-specific listener could shadow other sites.
backup="$base/nginx-before-tls-$(date +%Y%m%d-%H%M%S)-$$.conf"
cp -p "$conf" "$backup"
cat > "$tmp/site.conf" <<'NGINX'
# Managed by asvorobev portfolio deploy
server {
    listen 80;
    server_name asvorobev.ru www.asvorobev.ru;
    location ^~ /.well-known/acme-challenge/ { root /srv/asvorobev-portfolio/acme; try_files $uri =404; }
    location / { return 301 https://asvorobev.ru$request_uri; }
}
server {
    listen 443 ssl;
    server_name www.asvorobev.ru;
    ssl_reject_handshake on;
}
server {
    listen 443 ssl;
    server_name asvorobev.ru;
    ssl_certificate /etc/letsencrypt/live/asvorobev.ru/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/asvorobev.ru/privkey.pem;
    root /srv/asvorobev-portfolio/current;
    index index.html;
    location ~ /\. { deny all; }
    location / { try_files $uri $uri/ =404; }
    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options DENY always;
    add_header Referrer-Policy strict-origin-when-cross-origin always;
}
NGINX
if grep -Eq '^[[:space:]]*listen[[:space:]]+194\.147\.114\.248:443([[:space:];]|$)' "$tmp/nginx-all.conf"; then
    sed -i '/^[[:space:]]*listen 443 ssl;$/a\    listen 194.147.114.248:443 ssl;' "$tmp/site.conf"
    echo "Matching existing explicit IPv4 HTTPS listener."
fi
rollback() {
    cp -p "$backup" "$conf"
    nginx -t && systemctl reload nginx
    echo "Verification failed; previous portfolio config restored."
}
install -m 644 "$tmp/site.conf" "$conf"
if ! nginx -t || ! systemctl reload nginx; then rollback; exit 1; fi
# A graceful reload is asynchronous. Wait for the new workers and verify.
for attempt in {1..15}; do
    if curl --noproxy '*' -fsS --max-time 5 --resolve "$domain:443:$ip" "https://$domain/" -o "$tmp/live" 2>"$tmp/curl.err" && cmp -s "$tmp/live" "$base/current/index.html"; then
        echo "HTTPS PORTFOLIO OK: https://asvorobev.ru/"
        echo "Existing certificate used. www TLS intentionally disabled."
        exit 0
    fi
    sleep 1
done
cat "$tmp/curl.err"
echo "Certificate presented by nginx (diagnostics only):"
timeout 5 openssl s_client -connect "$ip:443" -servername "$domain" </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer -dates -ext subjectAltName || true
echo "Expected certificate:"
openssl x509 -in "$cert/fullchain.pem" -noout -subject -issuer -dates -ext subjectAltName
rollback
exit 1
