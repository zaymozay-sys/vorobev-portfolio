#!/usr/bin/env python3
import argparse, json, re, shutil, subprocess
from pathlib import Path
from html.parser import HTMLParser
from urllib.parse import urlsplit, unquote
from xml.etree import ElementTree as ET
ROOT = Path(__file__).resolve().parent.parent
OLD = "https://zaymozay-sys.github.io/vorobev-portfolio/"
BAD = re.compile(r"formspree|contact-form|contact-status|contact-trap|_gotcha|FormData\(f\)", re.I)
class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.links, self.ids, self.parts = [], set(), None
    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "form":
            raise ValueError("Unexpected form")
        if a.get("id"):
            self.ids.add(a["id"])
        self.links.extend(a[k] for k in ("href","src","poster","data-photo","data-screenshot","data-original","data-src") if a.get(k))
        if tag == "script" and a.get("type") == "application/ld+json":
            self.parts = []
    def handle_data(self, data):
        if self.parts is not None:
            self.parts.append(data)
    def handle_endtag(self, tag):
        if tag == "script" and self.parts is not None:
            json.loads("".join(self.parts))
            self.parts = None
def main():
    p = argparse.ArgumentParser()
    p.add_argument("--domain", default="asvorobev.ru", help="Permanent hostname")
    p.add_argument("--output", required=True, type=Path)
    p.add_argument("--email-ready", action="store_true")
    a = p.parse_args()
    domain = a.domain.strip().lower().rstrip(".").encode("idna").decode("ascii")
    if not re.fullmatch(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?",domain):
        p.error("Use hostname only")
    out = a.output.resolve()
    if out.exists() or out == ROOT or ROOT in out.parents:
        p.error("Use a new directory outside repository")
    if subprocess.check_output(["git","status","--porcelain","--untracked-files=no"],cwd=ROOT).strip():
        p.error("Commit tracked changes first")
    paths = [Path(x) for x in subprocess.check_output(["git","ls-files","-z"],cwd=ROOT).decode().split("\0") if x and not x.startswith(("deploy/",".","README"))]
    out.mkdir(parents=True)
    for path in paths:
        src,dest=ROOT/path,out/path
        if src.is_symlink() or not src.is_file():
            raise ValueError(f"Unexpected source: {path}")
        dest.parent.mkdir(parents=True,exist_ok=True)
        if path.suffix.lower() in (".html",".css",".js",".xml",".txt"):
            data=src.read_text(encoding="utf-8").replace(OLD,f"https://{domain}/")
            if path.name in ("index.html","en.html"):
                ru=path.name=="index.html"
                label="Электронная почта" if ru else "Email"
                note="Адрес будет активирован после настройки почты." if ru else "The address will be activated after mail setup."
                email=f"info@{domain}"
                block=f'<a href="mailto:{email}">{email}</a>' if a.email_ready else f'<strong>{email}</strong><small>{note}</small>'
                data,n=re.subn(r'<p class="contact-email" data-pending-email>.*?</p>',f'<p class="contact-email"><span>{label}</span>{block}</p>',data,flags=re.S)
                if n!=1: raise ValueError(f"Missing placeholder: {path}")
            if BAD.search(data) or OLD in data: raise ValueError(f"Old reference: {path}")
            dest.write_text(data,encoding="utf-8")
        else:
            shutil.copy2(src,dest)
    pages={}
    for path in out.rglob("*.html"):
        page=Page()
        page.feed(path.read_text(encoding="utf-8"))
        pages[path]=page
    if len(pages)!=12: raise ValueError(f"Expected 12 pages; found {len(pages)}")
    broken=set()
    for path,page in pages.items():
        for link in page.links:
            u=urlsplit(link)
            if u.scheme or u.netloc: continue
            target=(path.parent/unquote(u.path)).resolve() if u.path else path
            if target.is_dir(): target=target/"index.html"
            if out not in target.parents or not target.is_file() or (u.fragment and target in pages and unquote(u.fragment) not in pages[target].ids):
                broken.add(f"{path.name}: {link}")
    if broken: raise ValueError("Do not deploy; broken links:\n"+"\n".join(sorted(broken)))
    ET.parse(out/"sitemap.xml")
    print(f"Prepared {len(pages)} pages, {len(paths)} files: {out}; email ready: {a.email_ready}")
if __name__=="__main__":
    main()
