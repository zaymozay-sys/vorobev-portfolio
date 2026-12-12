#!/usr/bin/env bash
# Deploy ONLY the public portfolio to the existing Hosting Russia VPS.
set -Eeuo pipefail
umask 022
domain=asvorobev.ru
ip=194.147.114.248
base=/srv/asvorobev-portfolio
conf=/etc/nginx/sites-available/asvorobev-portfolio
enabled=/etc/nginx/sites-enabled/asvorobev-portfolio
marker='# Managed by asvorobev portfolio deploy'
[[ $EUID -eq 0 ]] || { echo "Run on the VPS as root."; exit 1; }
for cmd in git nginx curl python3 systemctl; do command -v "$cmd" >/dev/null || { echo "Missing: $cmd"; exit 1; }; done
ip -4 addr show | grep -Fq "$ip/" || { echo "Wrong VPS or public address not configured locally; stopped."; exit 1; }
nginx -t
if [[ -e "$conf" || -L "$conf" ]]; then
    [[ -f "$conf" && ! -L "$conf" ]] && grep -Fxq "$marker" "$conf" || { echo "Existing unmanaged portfolio config; stopped."; exit 1; }
else
    if nginx -T 2>/dev/null | grep -E '^[[:space:]]*server_name[[:space:]]' | grep -Eq '(^|[[:space:]])(www\.)?asvorobev\.ru([[:space:];]|$)'; then
        echo "Domain already configured elsewhere; stopped."; exit 1
    fi
fi
if [[ -e "$enabled" || -L "$enabled" ]]; then
    [[ -L "$enabled" && "$(readlink -f "$enabled")" == "$conf" ]] || { echo "Unexpected nginx link; stopped."; exit 1; }
fi
if [[ -e "$base" || -L "$base" ]]; then
    [[ -d "$base" && ! -L "$base" && -f "$base/.managed-portfolio" ]] || { echo "Existing unmanaged directory; stopped."; exit 1; }
else
    install -d -m 755 "$base"
    touch "$base/.managed-portfolio"
fi
install -d -m 755 "$base/releases" "$base/acme"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --branch main https://github.com/zaymozay-sys/vorobev-portfolio.git "$tmp/repo"
sha="$(git -C "$tmp/repo" rev-parse HEAD)"
release="$(mktemp -d "$base/releases/${sha:0:12}.XXXXXX")"
chmod 755 "$release"
# Export tracked public site files, not Git metadata, workflow files or deployment scripts.
git -C "$tmp/repo" archive HEAD | tar -xf - -C "$release"
python3 - "$release" <<'PY'
from pathlib import Path
import sys, shutil
root = Path(sys.argv[1])
for p in sorted(root.rglob("*"), key=lambda x: len(x.parts), reverse=True):
    if p.is_symlink():
        p.unlink()
    elif any(x.startswith(".") for x in p.relative_to(root).parts):
        if p.is_dir():
            shutil.rmtree(p)
        elif p.exists():
            p.unlink()
for p in list(root.rglob("*")):
    if p.is_file() and p.suffix.lower() not in {".html",".htm",".css",".js",".mjs",".json",".xml",".txt",".svg",".png",".jpg",".jpeg",".webp",".gif",".avif",".ico",".pdf",".woff",".woff2",".ttf",".otf",".mp4",".webm",".mp3",".ogg"}:
        p.unlink()
old = "https://zaymozay-sys.github.io/vorobev-portfolio/"
new = "https://asvorobev.ru/"
for p in root.rglob("*"):
    if p.is_file() and p.suffix.lower() in {".html",".htm",".xml",".json",".txt"}:
        s = p.read_text(encoding="utf-8")
        if old in s:
            p.write_text(s.replace(old,new), encoding="utf-8")
for name in ("index.html","en.html","portrait.png","home-base.css"):
    if not (root/name).is_file():
        raise SystemExit("Missing site file: "+name)
PY
find "$release" -type d -exec chmod 755 {} +
find "$release" -type f -exec chmod 644 {} +
# Keep previous release for rollback. Never edit FotoKot's vhost.
old_target="$(readlink "$base/current" 2>/dev/null || true)"
if [[ -e "$base/current" && ! -L "$base/current" ]]; then echo "Unexpected current path"; exit 1; fi
if [[ -f "$conf" ]]; then cp -p "$conf" "$tmp/old.conf"; fi
was_enabled=0
[[ -L "$enabled" ]] && was_enabled=1
write_http() {
cat > "$tmp/site.conf" <<'NGINX'
# Managed by asvorobev portfolio deploy
server {
    listen 80;
    server_name asvorobev.ru www.asvorobev.ru;
    root /srv/asvorobev-portfolio/current;
    index index.html;
    location ^~ /.well-known/acme-challenge/ { root /srv/asvorobev-portfolio/acme; try_files $uri =404; }
    location ~ /\. { deny all; }
    location / { try_files $uri $uri/ =404; }
    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options DENY always;
    add_header Referrer-Policy strict-origin-when-cross-origin always;
}
NGINX
}
write_tls() {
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
}
activate() {
    install -m 644 "$tmp/site.conf" "$conf"
    [[ -L "$enabled" ]] || ln -s "$conf" "$enabled"
    if ! nginx -t || ! systemctl reload nginx; then
        if [[ -f "$tmp/old.conf" ]]; then cp -p "$tmp/old.conf" "$conf"; else rm -f "$conf"; fi
        if [[ "$was_enabled" == 0 ]]; then rm -f "$enabled"; fi
        if [[ -n "$old_target" ]]; then ln -sfn "$old_target" "$base/current"; else rm -f "$base/current"; fi
        nginx -t && systemctl reload nginx || true
        echo "Configuration failed; previous nginx settings restored."; return 1
    fi
}
ln -sfn "$release" "$base/current"
if [[ -f /etc/letsencrypt/live/asvorobev.ru/fullchain.pem && -f /etc/letsencrypt/live/asvorobev.ru/privkey.pem ]]; then
    write_tls
else
    write_http
fi
activate
# Both DNS names must point exclusively to this IPv4, no old IPv6.
if ! python3 - "$ip" <<'PY'
import socket, sys
expected = {sys.argv[1]}
ok = True
for host in ("asvorobev.ru", "www.asvorobev.ru"):
    try: ips = {i[4][0] for i in socket.getaddrinfo(host, 80)}
    except OSError: ips = set()
    print(host, ", ".join(sorted(ips)) or "not resolved")
    ok = ok and ips == expected
sys.exit(not ok)
PY
then
    echo "Site files deployed. DNS not ready: A @ and www -> $ip; remove stale AAAA for these names only. Then rerun."
    exit 0
fi
if ! command -v certbot >/dev/null; then echo "Site deployed; certbot missing; HTTPS not verified."; exit 0; fi
if ! certbot certonly --webroot -w "$base/acme" --cert-name "$domain" --keep-until-expiring --non-interactive --agree-tos -d "$domain" -d "www.$domain"; then
    echo "Site deployed; certificate request failed. DNS/ACME must be checked."; exit 1
fi
cp -p "$conf" "$tmp/old.conf"
was_enabled=1
old_target="$release"
write_tls
activate
curl --noproxy '*' --fail --silent --show-error --max-time 15 "https://$domain/" -o "$tmp/live.html"
cmp "$tmp/live.html" "$release/index.html"
echo "HTTPS OK: https://$domain/ ; deployed commit $sha"
echo "Check certificate renewal with existing certbot timer."
