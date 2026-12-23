import json
from concurrent.futures import ThreadPoolExecutor
from backend import signals as s, catalog as c
from backend.providers import keyed
orig=s.experience; seen={}; tot=[0]
def spy(t):
    r=orig(t); tot[0]+=1
    if r:
        p=s._plain(t)
        m=s._NEARBY.search(p)
        if m:
            s2=s._NEARBY; s._NEARBY=__import__("re").compile(r"(?!)")
            old=orig(t); s._NEARBY=s2
            if old is None: seen[p[max(0,m.start("n")-70):m.end()+45]]=r
    return r
s.experience=spy
for n,f in c.SOURCES.items():
    if n in (keyed.GOOGLE,keyed.JOOBLE): continue
    try: c.prepare(n,f(c.fetch))
    except Exception as e: print(n,type(e).__name__)
json.dump({"total":tot[0],"nuevas":len(seen),"x":list(seen.items())[:70]},open("build/web/_j.json","w"),ensure_ascii=False)
print("LISTO",tot[0],len(seen))
