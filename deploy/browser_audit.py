#!/usr/bin/env python3
"""Local browser smoke test; external source links are not followed."""
import json, sys, threading
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
from urllib.parse import urlsplit
from playwright.sync_api import sync_playwright
ROOT=Path(sys.argv[1]).resolve()
OUT=Path(sys.argv[2]); OUT.mkdir(parents=True,exist_ok=True)
PAGES=["index.html","en.html","media.html","media-en.html","research.html","research-en.html","gallery.html","gallery-en.html","diplomas.html","diplomas-en.html","press.html","press-en.html"]
class Quiet(SimpleHTTPRequestHandler):
    def log_message(self,*args): pass
server=ThreadingHTTPServer(("127.0.0.1",0),partial(Quiet,directory=str(ROOT)))
threading.Thread(target=server.serve_forever,daemon=True).start()
base=f"http://127.0.0.1:{server.server_port}"
results=[]
def check(condition,message):
    if not condition: raise AssertionError(message)
def interaction(page,name,mobile):
    if mobile:
        menu=page.locator(".shell-menu")
        check(menu.is_visible(),"mobile menu missing")
        menu.click()
        check(menu.get_attribute("aria-expanded")=="true","menu did not open")
        menu.click()
        check(menu.get_attribute("aria-expanded")=="false","menu did not close")
    if name.startswith("gallery"):
        page.locator('[data-gallery-size="compact"]').click()
        check(page.locator('[data-gallery-size="compact"]').get_attribute("aria-pressed")=="true","gallery mode")
        page.locator(".gallery figure a").first.click()
        page.locator("#photo-viewer[open]").wait_for()
        page.wait_for_function("!document.getElementById('viewer-zoom').disabled",timeout=15000)
        old=page.locator("#viewer-count").inner_text()
        page.locator("#viewer-next").click()
        check(page.locator("#viewer-count").inner_text()!=old,"next photo")
        page.wait_for_function("!document.getElementById('viewer-zoom').disabled",timeout=15000)
        page.locator("#viewer-zoom").click()
        check(page.locator("#viewer-zoom").get_attribute("aria-pressed")=="true","zoom")
        page.locator("#viewer-close").click()
        check(not page.locator("#photo-viewer").is_visible(),"viewer did not close")
    elif name.startswith(("media","research")):
        q=page.locator("#q")
        q.fill("zzzz_no_match_12345")
        check(page.locator("#empty-results").is_visible(),"empty search results")
        page.locator("#reset-filters").click()
        check(q.input_value()=="" and not page.locator("#empty-results").is_visible(),"reset search")
        if name.startswith("media"):
            page.locator('#archive-view [data-view="list"]').click()
            check(page.locator("#archive-list").get_attribute("data-view")=="list","media list")
        else:
            page.locator(".research-cover:visible").first.click()
            page.locator("#research-cover-dialog[open]").wait_for()
            page.locator("#research-cover-dialog button").click()
    elif name.startswith("diplomas"):
        page.locator("#award-search").fill("zzzz_no_match_12345")
        check(page.locator("main .card:visible").count()==0,"diploma search")
        page.locator("#award-reset").click()
        check(page.locator("main .card:visible").count()>0,"diploma reset")
        page.locator('.diploma-view [data-view="rows"]').click()
        check(page.locator("main").get_attribute("data-view")=="rows","diploma view")
        page.locator('main a[href$=".pdf"]:has(img):visible').first.click()
        page.locator(".doc-dialog[open]").wait_for()
        page.locator(".doc-dialog button:visible").first.click()
    elif name in ("index.html","en.html"):
        check(page.locator("#contact .contact-email").inner_text().find("info@asvorobev.ru")>=0,"email placeholder")
        check(page.locator("#contact form").count()==0,"contact form present")
        page.locator('a[href$=".pdf"]:has(img):visible').first.click()
        page.locator(".doc-dialog[open]").wait_for()
        page.locator(".doc-dialog button").click()
    elif name.startswith("press"):
        check(page.locator("[data-copy]").count()==2,"copy controls")
        page.locator('[data-copy="short"]').click()
        check(page.locator('[data-status="short"]').inner_text().strip()!="","copy status")
with sync_playwright() as p:
    for engine in ("chromium","firefox"):
        browser=getattr(p,engine).launch()
        for width,height in ((1440,900),(390,844),(320,740)):
            # Chromium covers all widths, Firefox covers desktop and a typical phone.
            if engine=="firefox" and width==320: continue
            for name in PAGES:
                context=browser.new_context(viewport={"width":width,"height":height},device_scale_factor=1)
                page=context.new_page()
                errors=[]; failed=[]; external=set(); issues=[]
                page.on("pageerror",lambda e: errors.append(str(e)))
                def route(r):
                    if urlsplit(r.request.url).netloc!=urlsplit(base).netloc:
                        external.add(r.request.url); r.abort()
                    else: r.continue_()
                page.route("**/*",route)
                page.on("response",lambda r: failed.append(f"{r.status} {r.url}") if r.status>=400 and r.url.startswith(base+"/") else None)
                try:
                    response=page.goto(base+"/"+name,wait_until="load",timeout=30000)
                    check(response.status==200,"HTTP status")
                    check(page.locator("h1").count()==1,"H1 missing or duplicated")
                    check(page.locator("html").get_attribute("lang")==("en" if name=="en.html" or "-en." in name else "ru"),"language")
                    page.evaluate("document.querySelectorAll('img[loading=lazy]').forEach(i=>i.loading='eager')")
                    page.wait_for_function("""Array.from(document.images).filter(i=>i.getAttribute('src')&&i.getClientRects().length).every(i=>i.complete)""",timeout=20000)
                    broken=page.evaluate("""Array.from(document.images).filter(i=>i.getAttribute('src')&&i.getClientRects().length&&i.complete&&!i.naturalWidth).map(i=>i.src)""")
                    if broken: issues.append("broken visible images: "+str(broken))
                    dims=page.evaluate("({width:document.documentElement.clientWidth,scroll:document.documentElement.scrollWidth})")
                    if dims["scroll"]>dims["width"]+2: issues.append(f"horizontal overflow: {dims}")
                    if name in ("index.html","en.html"):
                        page.screenshot(path=str(OUT/f"{engine}-{width}-{name}.png"))
                    if width!=320:
                        interaction(page,name,width<900)
                        # Check language switch by navigating, not merely checking a link string.
                        lang=page.locator(".shell-lang")
                        lang.click()
                        expected="ru" if name=="en.html" or "-en." in name else "en"
                        check(page.locator("html").get_attribute("lang")==expected,"language switch")
                except Exception as e:
                    issues.append(str(e))
                issues.extend("JS: "+x for x in errors)
                issues.extend("HTTP: "+x for x in failed)
                if external: issues.append("unexpected external requests: "+str(sorted(external)))
                result={"engine":engine,"width":width,"page":name,"issues":issues}
                results.append(result)
                print(json.dumps(result,ensure_ascii=False),flush=True)
                if issues:
                    try: page.screenshot(path=str(OUT/f"FAIL-{engine}-{width}-{name}.png"))
                    except Exception: pass
                context.close()
        browser.close()
server.shutdown()
(OUT/"results.json").write_text(json.dumps(results,ensure_ascii=False,indent=2),encoding="utf-8")
bad=[x for x in results if x["issues"]]
print(f"{len(results)} browser/page/viewport combinations; {len(bad)} with findings")
if bad: sys.exit(1)
