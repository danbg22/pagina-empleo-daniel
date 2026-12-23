import json
from backend.catalog import fetch,prepare,combine
from backend.providers import keyed as k
import urllib.request
mine=prepare(k.GOOGLE,k._google(fetch))
allj=json.load(urllib.request.urlopen("http://127.0.0.1:8090/api/jobs?q=&city=&page=1",timeout=60))["jobs"]
base=[j for j in allj if j["source"]!=k.GOOGLE]
import re,unicodedata
n=lambda s:re.sub(r"[^a-z0-9]+"," ",unicodedata.normalize("NFD",s.lower()).encode("ascii","ignore").decode()).strip()
seen={n(j["title"]) for j in base}
li=[j for j in mine if j["publisher"]=="LinkedIn"]
st=k._load()[k.GOOGLE]
json.dump({"mine":len(mine),"li":len(li),"nuevas":sum(n(j["title"]) not in seen for j in li),"used":st["used"],"base":len(base),"jobs":[[j["title"],j["company"],j["location"],j.get("experience"),j["published"],j.get("requires"),j.get("careers"),n(j["title"]) in seen,j["url"]] for j in li]},open("build/web/_j.json","w"),ensure_ascii=False)
print("LISTO",len(mine),len(li),st["used"])
