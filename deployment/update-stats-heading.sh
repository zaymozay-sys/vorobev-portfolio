#!/usr/bin/env bash
# Update only portfolio header on the existing VPS; no nginx, DNS or TLS changes.
set -Eeuo pipefail
umask 022
rev="${1:?Pass the pinned commit SHA}"
[[ "$rev" =~ ^[0-9a-f]{40}$ ]]
base=/srv/asvorobev-portfolio
[[ -L "$base/current" ]]
old="$(readlink -f "$base/current")"
[[ "$old" == "$base/releases/"* && -f "$old/index.html" ]]
grep -Fq '<title>Александр Воробьев' "$old/index.html"
tmp="$(mktemp -d)"
new=""
swapped=0
link="$base/.current-header-$$"
cleanup() {
  code=$?
  if (( code != 0 && swapped )); then
    rm -f -- "$link"
    ln -s "$old" "$link" && mv -Tf "$link" "$base/current"
    echo "Previous portfolio release restored."
  fi
  rm -f -- "$link"
  rm -rf -- "$tmp"
  if (( code != 0 )) && [[ -n "$new" && "$(readlink -f "$base/current")" != "$new" ]]; then rm -rf -- "$new"; fi
}
trap cleanup EXIT
for f in portfolio-shell.css portfolio-shell.js; do
  curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/$rev/$f" -o "$tmp/$f"
done
grep -Fq 'Compact desktop header:' "$tmp/portfolio-shell.css"
grep -Fq '1279px' "$tmp/portfolio-shell.js"
grep -Fq 'Typography: keep ordinary words intact' "$tmp/portfolio-shell.css"
grep -Fq 'Use rendered word rectangles' "$tmp/portfolio-shell.js"
grep -Fq 'Compact section entry:' "$tmp/portfolio-shell.css"
grep -Fq 'Mobile interests:' "$tmp/portfolio-shell.css"
grep -Fq 'Preserve mobile disclosure choice' "$tmp/portfolio-shell.js"
# Refuse to overwrite unknown local CSS/JS modifications.
for f in portfolio-shell.css portfolio-shell.js; do
  if cmp -s "$old/$f" "$tmp/$f"; then continue; fi
  curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/76de330a747842b2db3d825373da3b2b4843460a/$f" -o "$tmp/old-$f"
  if ! cmp -s "$old/$f" "$tmp/old-$f"; then
    curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/2e8943f86273b45d97736baf537e0f8451a3a63e/$f" -o "$tmp/old-$f"
    if ! cmp -s "$old/$f" "$tmp/old-$f"; then
      curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/57e7655c1bceeecfa8258b71ba009296d4a9d220/$f" -o "$tmp/old-$f"
      if ! cmp -s "$old/$f" "$tmp/old-$f"; then
        curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/7e61853bad9ccd634f42a010aed50df6410e0b55/$f" -o "$tmp/old-$f"
        if ! cmp -s "$old/$f" "$tmp/old-$f"; then
          curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/c3b2a94e00c16bea35aed0480de630c3d846d900/$f" -o "$tmp/old-$f"
          if ! cmp -s "$old/$f" "$tmp/old-$f"; then
            curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/5d72d48d2ab5b8fd9839701a75624857105308ae/$f" -o "$tmp/old-$f"
            if ! cmp -s "$old/$f" "$tmp/old-$f"; then
              curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/6313b3d5cefc3f5b8aa912f2fa38c4d0cb9efad5/$f" -o "$tmp/old-$f"
              cmp -s "$old/$f" "$tmp/old-$f" || { echo "Unexpected local changes in $f; not overwritten."; exit 1; }
            fi
          fi
        fi
      fi
    fi
  fi
done
for f in index.html en.html; do
  curl -fsSL --max-time 30 "https://raw.githubusercontent.com/zaymozay-sys/vorobev-portfolio/$rev/$f" -o "$tmp/$f"
done
new="$(mktemp -d "$base/releases/stats-${rev:0:12}.XXXXXX")"
chmod 755 "$new"
cp -al "$old/." "$new/"
# Replace files atomically, never write through hardlinks to the previous release.
python3 - "$new" "$tmp" <<'PY'
from pathlib import Path
import os, re, sys, tempfile
root, source = map(Path, sys.argv[1:])
def put(path, data):
    fd, temp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, 'wb') as f: f.write(data)
        os.chmod(temp, 0o644)
        os.replace(temp, path)
    finally:
        if os.path.exists(temp): os.unlink(temp)
for name in ('portfolio-shell.css','portfolio-shell.js'):
    put(root/name,(source/name).read_bytes())
pages=['index.html','en.html','media.html','media-en.html','research.html','research-en.html','gallery.html','gallery-en.html','diplomas.html','diplomas-en.html','press.html','press-en.html']
for name in pages:
    p=root/name
    text=p.read_text(encoding='utf-8')
    result,n=re.subn(r"portfolio-shell\.(css|js)\?v=[^\x22\x27]+",r"portfolio-shell.\1?v=20261213-stats-heading",text)
    if n!=2: raise SystemExit(f"Unexpected stylesheet/script links in {name}")
    def reorder(m):
        a,b,c=m.groups()
        book=re.search(r'<a\b[^>]*href="[^"]*#books"[^>]*>[\s\S]*?</a>',b)
        if not book: raise SystemExit(f"Books link not found in {name}")
        item=book.group()
        rest=b[:book.start()]+b[book.end():]
        return a+rest.replace('</a>','</a>'+item,1)+c
    result,n=re.subn(r'(<nav class="shell-nav"[^>]*>)([\s\S]*?)(</nav>)',reorder,result)
    if n!=1: raise SystemExit(f"Unexpected navigation in {name}")
    if name in ('index.html','en.html'):
        # Match the complete known old or new stats block, preserving all other local content.
        old_pattern=r'<div class="strip portfolio-stats">(?:<div><strong>[^<]+</strong><span>[^<]+</span></div>){6}</div>'
        new_pattern=r'<div class="strip portfolio-stats" aria-label="[^"]+">(?:<div><a class="stat-link" href="[^"]+"><strong>[^<]+</strong><span>[^<]+</span><span class="stat-arrow" aria-hidden="true">↗</span></a></div>){8}</div>'
        candidate=re.search(new_pattern,(source/name).read_text(encoding='utf-8'))
        if not candidate: raise SystemExit(f"New stats not found in {name}")
        result,n=re.subn(old_pattern+'|'+new_pattern,lambda _:candidate.group(),result)
        if n!=1: raise SystemExit(f"Unexpected statistics block in {name}")
        # Insert a single visible heading, including when re-running the update.
        result=re.sub(r'<h2 class="portfolio-stats-heading">[^<]+</h2>(?=<div class="strip portfolio-stats")','',result)
        label=re.search(r'<div class="strip portfolio-stats" aria-label="([^"]+)">',result)
        if not label: raise SystemExit(f"Missing statistics label in {name}")
        result=result[:label.start()]+f'<h2 class="portfolio-stats-heading">{label.group(1)}</h2>'+result[label.start():]
        if result.count('class="portfolio-stats-heading"')!=1: raise SystemExit(f"Duplicate statistics heading in {name}")
        # Enhance the existing list without replacing its locally edited entries.
        interests_old=r'<div class="interests"><h3>([^<]+)</h3><ul>([\s\S]*?)</ul></div>'
        interests_new=r'<div class="interests"><h3><span class="interests-title">[^<]+</span><button type="button" class="interests-toggle" aria-expanded="true" aria-controls="professional-interests-list">[^<]+<span class="interests-sign" aria-hidden="true">−</span></button></h3><ul id="professional-interests-list">[\s\S]*?</ul></div>'
        def enhance(m):
            title,items=m.groups()
            return f'<div class="interests"><h3><span class="interests-title">{title}</span><button type="button" class="interests-toggle" aria-expanded="true" aria-controls="professional-interests-list">{title}<span class="interests-sign" aria-hidden="true">−</span></button></h3><ul id="professional-interests-list">{items}</ul></div>'
        result,count=re.subn(interests_old,enhance,result)
        if count==0 and len(re.findall(interests_new,result))!=1: raise SystemExit(f"Unexpected interests block in {name}")
        if count>1: raise SystemExit(f"Duplicate interests block in {name}")
    put(p,result.encode('utf-8'))
PY
ln -s "$new" "$link"
mv -Tf "$link" "$base/current"
swapped=1
for f in index.html en.html portfolio-shell.css portfolio-shell.js; do
  url="https://asvorobev.ru/$f"
  curl --noproxy '*' -fsS --max-time 15 --resolve asvorobev.ru:443:194.147.114.248 "$url" -o "$tmp/check"
  cmp "$tmp/check" "$new/$f"
done
echo "PORTFOLIO STATS HEADING OK: $rev"
echo "Previous release preserved: $old"
