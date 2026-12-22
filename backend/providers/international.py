"""Empleo remoto de empresas del exterior que contratan en Colombia.

Himalayas y Jobicy publican estas API para mostrar sus ofertas en otros sitios.
Exigen conservar el enlace original, citar la fuente y no reenviar las ofertas a
otros agregadores. Ver https://himalayas.app/api.md y https://jobicy.com/jobs-rss-feed
"""

import html
import json
import re
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from http.client import HTTPException
from urllib.error import HTTPError
from urllib.parse import urlencode

from .. import signals
from .portales import _items, _object, _plain, _Results, _text

HIMALAYAS = "Himalayas"
JOBICY = "Jobicy"
HOSTS = {"himalayas.app", "jobicy.com"}
APPLY_HOSTS = HOSTS
_LINKS = {
    HIMALAYAS: re.compile(r"https://himalayas\.app/companies/[\w.%-]+/jobs/[\w.%-]+\?utm_source=api"),
    JOBICY: re.compile(r"https://jobicy\.com/jobs/[0-9]+-[\w%-]+"),
}
# Microtareas, grabaciones y plataformas para adultos que llenan estos portales.
_NOISE = re.compile(
    r"18\+|\bselfies?\b|\bpov\b|first.person|\bnative\b.*\b(?:speakers?|teachers?)\b|voice (?:record|contributor)"
    r"|\bvoice.over\b|creator subscription|onlyfans|fan chat|\bai train(?:er|ing)\b|\bdata annotat|freelance opportunity", re.I)
_CONTRACTS = {
    "full time": "Tiempo completo", "full-time": "Tiempo completo", "part time": "Medio tiempo",
    "part-time": "Medio tiempo", "contractor": "Prestación de servicios", "contract": "Prestación de servicios",
    "freelance": "Prestación de servicios", "temporary": "Temporal", "intern": "Prácticas", "internship": "Prácticas",
}
_LEVELS = (("entry", "Principiante"), ("junior", "Principiante"), ("mid", "Intermedio"),
           ("senior", "Intermedio a avanzado"), ("manager", "Intermedio a avanzado"),
           ("director", "Directivo"), ("executive", "Directivo"))
_PERIODS = {"hourly": "por hora", "daily": "por día", "weekly": "a la semana",
            "monthly": "al mes", "annual": "al año", "yearly": "al año"}


def valid_link(source, url):
    pattern = _LINKS.get(source)
    return bool(pattern and isinstance(url, str) and pattern.fullmatch(url))


def _level(values):
    text = " ".join(value.lower() for value in values if isinstance(value, str))
    return next((label for key, label in _LEVELS if key in text), "")


def _pay(low, high, currency, period):
    """Conserva la divisa y el periodo publicados. No los convierte a pesos."""
    amounts = [n for n in (low, high) if isinstance(n, (int, float)) and not isinstance(n, bool) and n > 0]
    if not amounts or not re.fullmatch("[A-Z]{3}", _text(currency)) or period not in _PERIODS:
        return {}
    shown = " – ".join(dict.fromkeys(f"{n:,.0f}".replace(",", ".") for n in sorted(amounts)))
    return {"salaryLabel": f"{currency} {shown} {_PERIODS[period]}"}


def _day(seconds):
    if type(seconds) is not int or not 10**9 < seconds < 4102444800:
        return ""
    return datetime.fromtimestamp(seconds, timezone.utc).isoformat()


def _himalayas_job(item):
    title = _text(item.get("title"))
    places = [_text(p.get("name") if isinstance(p, dict) else p) for p in item.get("locationRestrictions") or []]
    if (not title or _NOISE.search(title) or not valid_link(HIMALAYAS, item.get("applicationLink"))
            or (places and "Colombia" not in places)):
        return None
    kind = _CONTRACTS.get(_text(item.get("employmentType")).lower(), "")
    return {
        "title": title, "company": _text(item.get("companyName")),
        "location": "Remoto · Colombia" if places == ["Colombia"] else
                    "Remoto · Latinoamérica" if places and len(places) < 60 else "Remoto",
        "url": item["applicationLink"], "mode": "Remoto", "origin": "Internacional",
        "published": _day(item.get("pubDate")), "expires": _day(item.get("expiryDate")),
        "contract": kind, "experience": _level(item.get("seniority") or []),
        "category": next((_text(c) for c in item.get("parentCategories") or [] if _text(c)), ""),
        "description": html.unescape(_text(item.get("excerpt")))[:600]
                       or "Consulta las funciones y los requisitos en Himalayas.",
        "signals": signals.read(title, _plain(_text(item.get("description"))[:20000]) or _text(item.get("excerpt"))),
        **_pay(item.get("minSalary"), item.get("maxSalary"), item.get("currency"), item.get("salaryPeriod")),
    }


def _himalayas(fetch):
    base = {"country": "CO", "ai_training": "hide", "sort": "recent"}
    pages = [{**base, "seniority": "Entry-level", "page": n} for n in range(1, 31)]
    pages += [{**base, "employment_type": "Intern", "page": n} for n in range(1, 4)]
    pages += [{**base, "page": n} for n in range(1, 41)]
    limited = []

    def read(params):
        if limited:
            return None
        try:
            return json.loads(fetch("https://himalayas.app/jobs/api/search?" + urlencode(params)))
        except (OSError, HTTPException, ValueError) as exc:
            if isinstance(exc, HTTPError) and exc.code == 429:
                limited.append(True)
            return None

    rows, failed = {}, 0
    with ThreadPoolExecutor(max_workers=2) as pool:
        for data in pool.map(read, pages):
            if not isinstance(data, dict) or not isinstance(data.get("jobs"), list):
                failed += 1
                continue
            for item in _items(data["jobs"]):
                job = _himalayas_job(item)
                if job:
                    rows.setdefault(job["url"], job)
    if not rows and failed:
        raise ValueError("Himalayas no respondió")
    result = _Results(rows.values())
    # Sin clave, el portal limita las consultas. Una muestra amplia es suficiente.
    result.failed = (HIMALAYAS,) if failed and len(rows) < 200 else ()
    return result


def _jobicy(fetch):
    data = _object(json.loads(fetch("https://jobicy.com/api/v2/remote-jobs?count=100&geo=colombia")))
    for item in _items(data.get("jobs")):
        geo = _text(item.get("jobGeo"))
        title = html.unescape(_text(item.get("jobTitle")))
        zones = {zone.strip().lower() for zone in geo.split(",")}
        if (not title or _NOISE.search(title) or not zones & {"colombia", "latam", "anywhere"}
                or not valid_link(JOBICY, item.get("url"))):
            continue
        kinds = item.get("jobType") if isinstance(item.get("jobType"), list) else [item.get("jobType")]
        yield {
            "title": title, "company": html.unescape(_text(item.get("companyName"))),
            "location": "Remoto · Colombia" if "colombia" in zones else
                        "Remoto · Latinoamérica" if "latam" in zones else "Remoto",
            "url": item["url"], "mode": "Remoto", "origin": "Internacional",
            "published": _text(item.get("pubDate")), "expires": _text(item.get("expiryDate")),
            "contract": next((_CONTRACTS[k.lower()] for k in kinds if _text(k).lower() in _CONTRACTS), ""),
            "experience": _level([_text(item.get("jobLevel"))]),
            "category": next((html.unescape(_text(c)) for c in item.get("jobIndustry") or [] if _text(c)), ""),
            "description": html.unescape(_text(item.get("jobExcerpt")))[:600]
                           or "Consulta las funciones y los requisitos en Jobicy.",
            "signals": signals.read(title, _plain(_text(item.get("jobDescription"))[:20000])),
        }


SOURCES = {HIMALAYAS: _himalayas, JOBICY: _jobicy}
