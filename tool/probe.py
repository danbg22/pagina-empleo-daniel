import json,os
from urllib.parse import urlencode
from backend.catalog import fetch
from backend.providers import keyed as k
Q=[("practicante universitario en Colombia via linkedin",dict(language="es",date_posted="week")),
("practicante en Bogotá",dict(language="es",date_posted="week")),
("ingeniero en Colombia",{}),
("ingeniero en Bucaramanga, Colombia",dict(language="es",date_posted="month")),
("ingeniero junior en Bogotá, Colombia via linkedin",dict(language="es"))]
out=[]
for q,p in Q:
    try:
        d=json.loads(fetch("https://api.openwebninja.com/jsearch/search-v2?"+urlencode({"query":q,"country":"co",**p}),headers={"x-api-key":os.environ["CAMELLO_JSEARCH_KEY"]}))
        data=d.get("data"); jobs=data.get("jobs") if isinstance(data,dict) else data
        out.append({"q":q,"p":p,"top":list(d),"data":type(data).__name__+str(list(data)[:6] if isinstance(data,dict) else ""),"n":len(jobs or []),"ok":sum(bool(k._google_job(j)) for j in jobs or []),
          "keys":sorted(jobs[0]) if jobs else [],"jobs":[{x:j.get(x) for x in ("job_title","employer_name","job_publisher","job_country","job_city","job_state","job_location","job_posted_at","job_posted_at_datetime_utc","job_employment_type","job_apply_link")}|{"opts":[(o.get("publisher"),(o.get("apply_link") or "")[:110]) for o in j.get("apply_options") or []]} for j in jobs or []]})
    except Exception as e: out.append({"q":q,"err":type(e).__name__+str(getattr(e,"code",""))})
json.dump(out,open("build/web/_j.json","w"),ensure_ascii=False); print("LISTO",[(o.get("n"),o.get("ok"),o.get("err")) for o in out])
