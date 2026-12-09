#!/usr/bin/env python3
"""Exercise actual Nginx with temporary self-signed TLS, no production changes."""
import subprocess, tempfile, time, sys, pathlib, urllib.request, ssl
ROOT=pathlib.Path(sys.argv[1]).resolve()
SRC=pathlib.Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as d:
    t=pathlib.Path(d); acme=t/"acme"; acme.mkdir()
    challenge=acme/".well-known/acme-challenge"; challenge.mkdir(parents=True)
    (challenge/"probe").write_text("ok")
    subprocess.run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1","-subj","/CN=asvorobev.ru","-keyout",str(t/"key.pem"),"-out",str(t/"cert.pem")],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    site=(SRC/"nginx-asvorobev.conf").read_text().replace("listen 80;","listen 127.0.0.1:18080;").replace("listen 443 ssl;","listen 127.0.0.1:18443 ssl;").replace("/var/www/asvorobev/current",str(ROOT)).replace("/var/www/acme",str(acme)).replace("/etc/letsencrypt/live/asvorobev.ru/fullchain.pem",str(t/"cert.pem")).replace("/etc/letsencrypt/live/asvorobev.ru/privkey.pem",str(t/"key.pem"))
    conf=t/"nginx.conf"
    conf.write_text(f"pid {t}/nginx.pid;\nerror_log {t}/error.log;\nworker_processes 1;\nevents {{ worker_connections 128; }}\nhttp {{ include /etc/nginx/mime.types; access_log off;\n{site}\n}}\n")
    cmd=["nginx","-p",str(t)+"/","-c",str(conf)]
    subprocess.run(cmd+["-t"],check=True)
    subprocess.run(cmd,check=True)
    def req(path="/",host="asvorobev.ru",tls=True):
        port=18443 if tls else 18080
        a=subprocess.run(["curl","-ksS","--max-time","10","-D","-","-o","/dev/null","-H",f"Host: {host}",f"{'https' if tls else 'http'}://127.0.0.1:{port}{path}"],check=True,capture_output=True,text=True).stdout
        lines=a.splitlines()
        return int(lines[0].split()[1]),{k.strip().lower():v.strip() for k,v in (x.split(":",1) for x in lines[1:] if ":" in x)}
    try:
        time.sleep(.3)
        assert req(tls=False)[0]==301
        assert req("/.well-known/acme-challenge/probe",tls=False)[0]==200
        assert req(host="www.asvorobev.ru")[1]["location"]=="https://asvorobev.ru/"
        assert req("/index.html?x=1")[1]["location"]=="https://asvorobev.ru/?x=1"
        for path in ("/","/en.html","/gallery.html","/patent.pdf","/robots.txt","/sitemap.xml","/home-base.css"):
            status,headers=req(path)
            assert status==200,(path,status)
            assert headers.get("x-content-type-options")=="nosniff",path
        assert req("/does-not-exist")[0]==404
        assert req("/.git/config")[0]==403
        assert req("/.hidden.js")[0]==403
        print("Nginx syntax, TLS serving, redirects, ACME, security headers, PDF/CSS, 404 and hidden paths verified")
    finally:
        subprocess.run(cmd+["-s","quit"],check=False)
