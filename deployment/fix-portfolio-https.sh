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
# Check both names against current DNS and show any discrepancy.
python3 - "$ip" <<'PY'
import socket, sys
ok=True
for h in ("asvorobev.ru","www.asvorobev.ru"):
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
# Verify ACME routing with a disposable probe on both domain names.
probe="portfolio-check-$(date +%s)-$$"
install -d -m 755 "$base/acme/.well-known/acme-challenge"
printf '%s' "$probe" > "$base/acme/.well-known/acme-challenge/$probe"
trap 'rm -f -- "$base/acme/.well-known/acme-challenge/$probe"; rm -rf -- "$tmp"' EXIT
for h in "$domain" "www.$domain"; do
    [[ "$(curl --noproxy '*' -fsS --max-time 10 --resolve "$h:80:$ip" "http://$h/.well-known/acme-challenge/$probe")" == "$probe" ]]
done
# Certbot validates domain ownership publicly; no changes to other certificates.
certbot certonly --webroot -w "$base/acme" --cert-name "$domain" --keep-until-expiring --non-interactive --agree-tos -d "$domain" -d "www.$domain"
[[ -s "$cert/fullchain.pem" && -s "$cert/privkey.pem" ]]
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
    ssl_certificate /etc/letsencrypt/live/asvorobev.ru/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/asvorobev.ru/privkey.pem;
    return 301 https://asvorobev.ru$request_uri;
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
install -m 644 "$tmp/site.conf" "$conf"
if ! nginx -t || ! systemctl reload nginx || ! curl --noproxy '*' -fsS --max-time 15 --resolve "$domain:443:$ip" "https://$domain/" -o "$tmp/live" || ! cmp -s "$tmp/live" "$base/current/index.html"; then
    cp -p "$backup" "$conf"
    nginx -t && systemctl reload nginx
    echo "TLS configuration failed verification; portfolio config rolled back."
    exit 1
fi
echo "HTTPS PORTFOLIO OK: https://asvorobev.ru/"
