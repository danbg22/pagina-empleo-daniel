import json,re,collections
from urllib.parse import urlencode
from backend.providers import colombia as c
from backend.catalog import fetch
from backend import signals
C=collections.defaultdict(collections.Counter); out=[]
for dep in ("SANTANDER","ANTIOQUIA","CUNDINAMARCA","CESAR","ATLÁNTICO"):
    for p in range(1,9):
        try: d=json.loads(fetch(c._ENDPOINT+urlencode({"page":p,"DEPARTAMENTO":dep}),context=c.tls_context()))
        except Exception as e: print(e); continue
        for r in d["resultados"]:
            m=r.get("MESES_EXPERIENCIA_CARGO"); u=((r.get("DETALLES_PRESTADOR") or [r])[0] or {}).get("URL_DETALLE_VACANTE","")
            k="SPE" if "personas.servicio" in u else "otro"
            C[k][m]+=1
            t=signals.experience(r.get("DESCRIPCION_VACANTE") or "")
            if t and m: C[k+" crudo/texto"][round(m/t,2)]+=1
for k,v in C.items(): print(k,v.most_common(14))
