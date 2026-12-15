#!/usr/bin/env bash
# Update only contact links on the live portfolio. Preserve local editorial changes.
set -Eeuo pipefail
umask 022
base=/srv/asvorobev-portfolio
[[ -L "$base/current" ]]
old="$(readlink -f "$base/current")"
[[ "$old" == "$base/releases/"* && -f "$old/index.html" && -f "$old/en.html" ]]
new="$(mktemp -d "$base/releases/contact.XXXXXX")"
chmod 755 "$new"
tmp="$(mktemp -d)"
link="$base/.current-contact-$$"
swapped=0
cleanup() {
  code=$?
  if (( code != 0 && swapped )); then
    rm -f -- "$link"
    ln -s "$old" "$link" && mv -Tf "$link" "$base/current"
    echo "Previous portfolio release restored."
  fi
  rm -f -- "$link"
  rm -rf -- "$tmp"
  if (( code != 0 )) && [[ "$(readlink -f "$base/current")" != "$new" ]]; then rm -rf -- "$new"; fi
}
trap cleanup EXIT
cp -al "$old/." "$new/"
python3 - "$new" <<'PY'
import pathlib, sys, os, re
root=pathlib.Path(sys.argv[1])
for name in ("index.html","en.html"):
    p=root/name
    data=p.read_text(encoding="utf-8")
    before='fotokotprint@yandex.ru'
    after='contact@asvorobev.ru'
    if data.count(before)==2 and ('href="mailto:'+before+'"') in data:
        result=data.replace(before,after)
    elif data.count(after)==2 and ('href="mailto:'+after+'"') in data and before not in data:
        result=data
    else:
        raise SystemExit("Unexpected contact markup: "+name)
    assert result.count(after)==2 and before not in result
    q=p.with_name(p.name+".new")
    q.write_text(result,encoding="utf-8")
    os.chmod(q,p.stat().st_mode & 0o777)
    os.replace(q,p)
PY
[[ "$(readlink -f "$base/current")" == "$old" ]] || { echo "Concurrent deployment detected; abort."; exit 1; }
ln -s "$new" "$link"
mv -Tf "$link" "$base/current"
swapped=1
for f in index.html en.html; do
  curl --noproxy '*' -fsS --max-time 15 --resolve asvorobev.ru:443:194.147.114.248 "https://asvorobev.ru/$f" -o "$tmp/$f"
  cmp "$tmp/$f" "$new/$f"
  grep -Fq 'href="mailto:contact@asvorobev.ru"' "$tmp/$f"
done
echo "PORTFOLIO CONTACT OK: contact@asvorobev.ru"
echo "Previous release preserved: $old"
