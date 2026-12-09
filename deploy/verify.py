#!/usr/bin/env python3
import hashlib, json, re, sys
from pathlib import Path
from xml.etree import ElementTree as ET
from html.parser import HTMLParser
ROOT=Path(__file__).resolve().parent.parent
OUT=Path(sys.argv[1]).resolve()
READY="--email-ready" in sys.argv[2:]
BASE="https://asvorobev.ru/"
PAGES=["index.html","en.html","media.html","media-en.html","research.html","research-en.html","gallery.html","gallery-en.html","diplomas.html","diplomas-en.html","press.html","press-en.html"]
class Head(HTMLParser):
    def __init__(self):
        super().__init__()
        self.canon=[]; self.alt={}; self.forms=0; self.email=[]
    def handle_starttag(self,tag,attrs):
        a=dict(attrs)
        if tag=="form": self.forms+=1
        if tag=="link" and a.get("rel")=="canonical": self.canon.append(a.get("href"))
        if tag=="link" and a.get("rel")=="alternate" and a.get("hreflang"): self.alt[a["hreflang"]]=a.get("href")
        if tag=="a" and a.get("href","").startswith("mailto:"): self.email.append(a["href"])
for p in PAGES:
    c=(OUT/p).read_text(encoding="utf-8")
    h=Head(); h.feed(c)
    assert h.canon==[BASE+("" if p=="index.html" else p)], (p,h.canon)
    assert set(h.alt)=={"ru","en","x-default"} and all(v.startswith(BASE) for v in h.alt.values()), (p,h.alt)
    assert not h.forms and not re.search(r"formspree|contact-form|contact-trap|_gotcha|contact-status|FormData\(f\)",c,re.I),p
    assert "https://zaymozay-sys.github.io/vorobev-portfolio/" not in c,p
    if p in ("index.html","en.html"):
        assert "info@asvorobev.ru" in c,p
        assert ("mailto:info@asvorobev.ru" in h.email)==READY,p
    else: assert not h.email,p
ns={"s":"http://www.sitemaps.org/schemas/sitemap/0.9"}
locs=[x.text for x in ET.parse(OUT/"sitemap.xml").findall("s:url/s:loc",ns)]
assert set(locs)=={BASE+("" if p=="index.html" else p) for p in PAGES}
assert BASE+"sitemap.xml" in (OUT/"robots.txt").read_text()
n=0
for p in OUT.rglob("*"):
    if p.is_file() and p.suffix.lower() in {".jpg",".jpeg",".png",".webp",".pdf",".svg",".ico"}:
        source=ROOT/p.relative_to(OUT)
        assert hashlib.sha256(p.read_bytes()).digest()==hashlib.sha256(source.read_bytes()).digest(),p
        n+=1
print(f"Verified {len(PAGES)} pages, sitemap, email state and {n} unchanged binary assets")
