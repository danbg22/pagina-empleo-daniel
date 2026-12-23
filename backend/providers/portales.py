"""Carteleras públicas de empresas con vacantes en Colombia.

Solo lectura. Las URLs salen de identificadores de anuncios y de una lista
local de empresas. Nunca se navega a enlaces tomados del texto de un anuncio.
"""

import html
import json
import re
from datetime import datetime, timezone
from html.parser import HTMLParser
from http.client import HTTPException
from urllib.error import HTTPError

HOSTS = {"api.smartrecruiters.com", "boards-api.greenhouse.io", "api.lever.co"}
APPLY_HOSTS = {"jobs.smartrecruiters.com", "job-boards.greenhouse.io", "jobs.lever.co"}

_SMART = (
    "SGS", "AECOM2", "Sutherland", "RedBull", "Evolution", "BoschGroup",
    "Accor", "AccorHotel", "Genfar", "AbbVie", "DrReddysLaboratoriesLimited",
    "AlpadiaLanguageSchoolsSA", "Coface",
    "Veolia", "NielsenIQ", "Experian", "Endava", "Eurofins",
    "SyngentaGroup", "Continental", "TurnerTownsend", "AveryDennison",
    "ApplaudoStudios", "Blend360", "TeamworkCorporate", "UPROSPECT", "BertoniSolutions", "SolvoGlobal",
    "TalosDigital", "Exit83", "LTVplus", "MakeItReal",
)
_GREENHOUSE = {
    "cobre": "Cobre", "clara": "Clara", "sezzle": "Sezzle", "twilio": "Twilio", "cloudbeds": "Cloudbeds",
    "wizeline": "Wizeline", "airbnb": "Airbnb", "datadog": "Datadog", "hubspotjobs": "HubSpot",
    "five9": "Five9", "cookunity": "CookUnity", "freshprints": "Fresh Prints", "verkada": "Verkada",
    "netskope": "Netskope", "alarmcom": "Alarm.com", "vtex": "VTEX",
    "binance": "Binance", "okx": "OKX", "backblaze": "Backblaze", "factored": "Factored",
}
# Estas carteleras son globales y pesadas. Se consultan sin las descripciones.
_LIGHT = {"twilio", "cloudbeds", "wizeline", "airbnb", "datadog", "hubspotjobs", "five9", "cookunity",
          "verkada", "netskope", "alarmcom", "vtex", "binance", "okx"}
_LEVER = {
    "immiland-canada-inc": "Immiland Canada", "caseware": "Caseware", "aleph": "Aleph",
    "payjoy": "PayJoy", "yuno": "Yuno", "ciandt": "CI&T", "provectus": "Provectus",
    "biaenergy": "Bia Energy", "despegar": "Despegar", "superside": "Superside", "sonatype": "Sonatype",
    "assist-world": "Assist World",
}
_SMART_BASE = "https://api.smartrecruiters.com/v1/companies"
_SMART_LINK = re.compile(r"https://jobs\.smartrecruiters\.com/([A-Za-z0-9]+)/([0-9]{1,20})")
_LEVELS = {
    "internship": "Practicante", "entry_level": "Principiante", "associate": "Intermedio",
    "mid_senior_level": "Intermedio a avanzado", "director": "Directivo", "executive": "Directivo",
}
_COMMITMENTS = {
    "full time": "Tiempo completo", "full time - permanent": "Tiempo completo",
    "part time": "Medio tiempo", "internship": "Prácticas", "temporary": "Temporal",
}
_MODES = {"onsite": "Presencial", "on-site": "Presencial", "hybrid": "Híbrido", "remote": "Remoto"}
_CITIES = {
    "bogota": "Bogotá", "bogotá": "Bogotá", "medellin": "Medellín", "medellín": "Medellín",
    "cucuta": "Cúcuta", "tocancipa": "Tocancipá", "cartagena de indias": "Cartagena",
}


class _Results(list):
    """Conserva las otras empresas si alguna deja de responder."""

    failed: tuple[str, ...] = ()


def _collect(fetch, boards, read):
    rows = _Results()
    failed = []
    consecutive = 0
    for index, board in enumerate(boards):
        try:
            rows.extend(read(fetch, board))
            consecutive = 0
        except (OSError, HTTPException, ValueError, RecursionError) as exc:
            failed.append(board)
            consecutive += 1
            # Evitar insistir durante una caída o ante un límite de consultas.
            if consecutive >= 3 or (isinstance(exc, HTTPError) and exc.code == 429):
                failed.extend(tuple(boards)[index + 1:])
                break
    if not rows and len(failed) == len(boards):
        raise ValueError("No se pudo consultar ninguna cartelera del portal")
    rows.failed = tuple(failed)
    return rows


def _text(value):
    return value.strip() if isinstance(value, str) else ""


def _object(value):
    return value if isinstance(value, dict) else {}


def _items(data):
    if not isinstance(data, list):
        raise ValueError("Respuesta sin lista de vacantes")
    return (item for item in data if isinstance(item, dict))


def _city(value):
    city = _text(value).split(",")[0].strip()
    return _CITIES.get(city.casefold(), city.title() if city.isupper() else city) or "Colombia"


class _Description(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []
        self.hidden = False

    def handle_starttag(self, tag, attrs):
        if tag in {"script", "style"}:
            self.hidden = True
        elif tag in {"li", "p", "br", "div", "h1", "h2", "h3"}:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in {"script", "style"}:
            self.hidden = False

    def handle_data(self, data):
        if not self.hidden:
            self.parts.append(data)


def _plain(value):
    parser = _Description()
    parser.feed(_text(value)[:50000])
    parser.close()
    lines = (" ".join(line.split()) for line in "".join(parser.parts).splitlines())
    return "\n".join(line for line in lines if line)[:12000]


def _monthly(pay):
    """No convertir pagos anuales, por hora ni en otra divisa a COP."""
    low, high = pay.get("min"), pay.get("max")
    if pay.get("currency") == "COP" and type(low) is int and type(high) is int and 0 < low <= high:
        return {"salaryMin": low, "salaryMax": high, "currency": "COP"}
    return {}


def _smart_job(item, board):
    location = _object(item.get("location"))
    company = _object(item.get("company"))
    number = str(item.get("id", ""))
    title = _text(item.get("name"))
    if (item.get("visibility") != "PUBLIC" or item.get("active") is False
            or _text(location.get("country")).lower() != "co" or not title
            or company.get("identifier") != board or not re.fullmatch("[0-9]{1,20}", number)):
        return None
    row = {
        "title": title, "location": _city(location.get("city")),
        "company": _text(company.get("name")) or board,
        "url": f"https://jobs.smartrecruiters.com/{board}/{number}",
        "published": _text(item.get("releasedDate")), "expires": _text(item.get("unpublishOn")),
    }
    if location.get("hybrid") is True:
        row["mode"] = "Híbrido"
    elif location.get("remote") is True:
        row["mode"] = "Remoto"
    elif location.get("remote") is False and location.get("hybrid") is False:
        row["mode"] = "Presencial"

    function = _object(item.get("function"))
    if _text(function.get("id")) not in {"", "other", "not_applicable"}:
        row["category"] = _text(function.get("label"))
    level = _text(_object(item.get("experienceLevel")).get("id"))
    if level in _LEVELS:
        row["experience"] = _LEVELS[level]
    # SmartRecruiters muestra el id "permanent" como "Jornada completa".
    kind = _text(_object(item.get("typeOfEmployment")).get("id"))
    contracts = {"permanent": "Tiempo completo", "part-time": "Medio tiempo",
                 "intern": "Prácticas", "temporary": "Temporal"}
    if kind in contracts:
        row["contract"] = contracts[kind]
    industry = _text(_object(item.get("industry")).get("label"))
    department = _text(_object(item.get("department")).get("label"))
    parts = [f"{title} en {row['company']} ({row['location']})."]
    if department:
        parts.append(f"Equipo de {department}.")
    if industry:
        parts.append(f"Sector de la oferta · {industry}.")
    row["description"] = " ".join(parts)
    return row


def _smart(fetch, board):
    # https://developers.smartrecruiters.com/reference/v1listpostings
    url = f"{_SMART_BASE}/{board}/postings?country=co&limit=100&destination=PUBLIC"
    for offset in range(0, 1000, 100):
        data = _object(json.loads(fetch(f"{url}&offset={offset}")))
        page = data.get("content")
        for item in _items(page):
            job = _smart_job(item, board)
            if job:
                yield job
        total = data.get("totalFound")
        if len(page) < 100 or (isinstance(total, int) and offset + len(page) >= total):
            return


def smart_detail(fetch, url):
    """Detalle de una vacante del catálogo. No acepta URLs arbitrarias."""
    match = _SMART_LINK.fullmatch(url) if isinstance(url, str) else None
    if not match or match[1] not in _SMART:
        raise ValueError("Enlace de oferta no admitido")
    board, number = match.groups()
    item = _object(json.loads(fetch(f"{_SMART_BASE}/{board}/postings/{number}")))
    job = _smart_job(item, board)
    if not job or job["url"] != url or item.get("active") is not True:
        raise ValueError("La oferta ya no está disponible")
    sections = _object(_object(item.get("jobAd")).get("sections"))
    parts = []
    pay = _object(item.get("compensation"))
    salary = _monthly(pay) if pay.get("period") == "MONTHLY" else {}
    for key, label in (("jobDescription", "Funciones"), ("qualifications", "Requisitos"),
                       ("additionalInformation", "Información adicional"),
                       ("companyDescription", "Sobre la empresa")):
        detail = _plain(_object(sections.get(key)).get("text"))
        if detail:
            parts.append(f"{label}\n{detail}")
    return {"description": "\n\n".join(parts)[:16000] or job["description"], **salary}


def _greenhouse_city(location):
    # Una región en el nombre del equipo (p. ej. "Mexico City - LATAM")
    # no equivale a una ubicación abierta a toda Latinoamérica.
    regional = False
    for place in location.split(";"):
        if re.search(r"\bbogot[aá]\b", place, re.I):
            return "Bogotá"
        if re.search(r"\bmedell[ií]n\b", place, re.I):
            return "Medellín"
        if re.search(r"\bcolombia\b", place, re.I):
            city = place.split("/")[0].split(",")[0].strip()
            if re.search(r"\b(remote|remoto|hybrid|híbrido)\b", city, re.I):
                return "Colombia"
            return _city(city)
        if re.fullmatch(r"(?:remote(?: roles)?[\s-]+)?(?:latam|latin america|latinoam[eé]rica)"
                        r"(?:[\s-]+\(?remote\)?)?", place.strip(), re.I):
            regional = True
    return "Remoto · Latinoamérica" if regional else ""


def _greenhouse(fetch, board):
    # https://docs.greenhouse.io/job-board.html
    url = f"https://boards-api.greenhouse.io/v1/boards/{board}/jobs" + ("" if board in _LIGHT else "?content=true")
    for item in _items(_object(json.loads(fetch(url))).get("jobs")):
        location = _text(_object(item.get("location")).get("name"))
        city = _greenhouse_city(location)
        title = _text(item.get("title"))
        number = str(item.get("id", ""))
        if (not city or not title or not item.get("internal_job_id")
                or not re.fullmatch("[0-9]{1,20}", number)):
            continue
        job = {
            "title": title, "company": _GREENHOUSE[board], "location": city,
            "url": f"https://job-boards.greenhouse.io/{board}/jobs/{number}",
            "description": _plain(html.unescape(_text(item.get("content"))[:100000]))
                           or f"Consulta las funciones y los requisitos en la cartelera de {_GREENHOUSE[board]}.",
            "published": _text(item.get("first_published")),
            "expires": _text(item.get("application_deadline")),
        }
        tag = re.search(r"\b(remote|hybrid|on-site|onsite)\b", f"{location} {title}", re.I)
        if tag:
            job["mode"] = _MODES[tag[0].lower()]
        yield job


def _lever(fetch, board):
    # https://github.com/lever/postings-api
    url = f"https://api.lever.co/v0/postings/{board}?mode=json"
    for item in _items(json.loads(fetch(url))):
        title = _text(item.get("text"))
        number = _text(item.get("id"))
        if (_text(item.get("country")).upper() != "CO" or not title
                or not re.fullmatch(r"[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}", number)):
            continue
        fields = _object(item.get("categories"))
        descriptions = [_text(item.get("descriptionPlain"))]
        if isinstance(item.get("lists"), list):
            for section in _items(item["lists"][:10]):
                descriptions.extend([_text(section.get("text")), _plain(section.get("content"))])
        job = {
            "title": title, "company": _LEVER[board], "location": _city(fields.get("location")),
            "url": f"https://jobs.lever.co/{board}/{number}",
            "description": "\n".join(filter(None, descriptions))[:12000],
        }
        created = item.get("createdAt")
        if type(created) is int and 1000000000000 <= created < 4102444800000:
            job["published"] = datetime.fromtimestamp(created / 1000, timezone.utc).isoformat()
        mode = _text(item.get("workplaceType")).lower()
        if mode in _MODES:
            job["mode"] = _MODES[mode]
        kind = _text(fields.get("commitment")).lower()
        if kind in _COMMITMENTS:
            job["contract"] = _COMMITMENTS[kind]
        pay = _object(item.get("salaryRange"))
        if pay.get("interval") == "per-month":
            job.update(_monthly(pay))
        yield job


SOURCES = {
    "SmartRecruiters": lambda fetch: _collect(fetch, _SMART, _smart),
    "Greenhouse": lambda fetch: _collect(fetch, _GREENHOUSE, _greenhouse),
    "Lever": lambda fetch: _collect(fetch, _LEVER, _lever),
}
