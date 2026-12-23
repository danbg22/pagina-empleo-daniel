"""Ofertas de páginas de carreras corporativas y sus carteleras públicas."""

import html
import json
import re
from datetime import date
from urllib.parse import parse_qs, urlsplit

from .portales import _city, _plain, _text

CERREJON = "Cerrejón"
TP = "Teleperformance"
RAPPI = "Rappi"
ASHBY = {"Nu Colombia": "nubank", "Addi": "addi", "SugarAI": "sugarai", "Sokin": "sokin", "Pebl": "pebl",
         "ElevenLabs": "elevenlabs", "Whop": "whop", "Simetrik": "simetrik",
         "Hire Hangar": "hirehangar", "Berlitz": "berlitz", "Hopper": "hopper"}
HOSTS = {"www.cerrejon.com", "www.tp.com", "api.ashbyhq.com", "careers.rappi.com"}
TP_FORMS = {"tpjobs.typeform.com", "tpjobs.pro.typeform.com"}
APPLY_HOSTS = {"career4.successfactors.com", "jobs.ashbyhq.com", "careers.rappi.com", *TP_FORMS}
_CERREJON_URL = "https://www.cerrejon.com/es/trabaja-con-nosotros0"
_TP_URL = "https://www.tp.com/es-co/ubicaciones/colombia/carreras/?page=1"
_RAPPI_URL = "https://careers.rappi.com/es/careers"
_UUID = r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"
_MONTHS = "enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre".split()


def valid_link(source, url):
    if not isinstance(url, str):
        return False
    if source == CERREJON:
        return bool(re.fullmatch(r"https://career4\.successfactors\.com/sfcareer/jobreqcareer\?jobId=[0-9]{1,12}&company=CerrejonProd", url))
    if source == RAPPI:
        return bool(re.fullmatch(rf"{re.escape(_RAPPI_URL)}/{_UUID}", url))
    if source == TP:
        parsed = urlsplit(url)
        if (parsed.scheme != "https" or parsed.netloc not in TP_FORMS or parsed.fragment
                or not re.fullmatch(r"/[A-Za-z0-9-]{1,80}", parsed.path)):
            return False
        # Los parámetros de campaña distinguen ofertas dentro del mismo formulario.
        query = parse_qs(parsed.query)
        return (bool(query.get("utm_term")) and query.get("utm_source") == ["tpjobs"]
                and all(key in {"utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_id", "utm_term", "typeform-source"}
                        and len(values) == 1 for key, values in query.items())
                and not re.search(r"https?://|[<>]", parsed.query, re.I))
    board = ASHBY.get(source)
    return bool(board and re.fullmatch(rf"https://jobs\.ashbyhq\.com/{board}/{_UUID}", url))


def _cerrejon(fetch):
    page = fetch(_CERREJON_URL).decode("utf-8")
    if "Postúlate a nuestras vacantes" not in page:
        raise ValueError("Cartelera de Cerrejón no reconocida")
    for card in re.findall(r"<li\b[^>]*>\s*<h2\b.*?</li>", page, re.S):
        title = re.search(r"<h2\b[^>]*>(.*?)</h2>", card, re.S)
        link = re.search(r'<teaser-link\b[^>]*\burl="([^"]+)"', card, re.S)
        deadline = re.search(r"Fecha límite para postularse:\s*(\d+) de (\w+) de (\d{4})", _plain(card), re.I)
        if not (title and link and deadline):
            continue
        url = html.unescape(link[1])
        if not valid_link(CERREJON, url):
            continue
        try:
            expires = date(int(deadline[3]), _MONTHS.index(deadline[2].lower()) + 1, int(deadline[1])).isoformat()
        except ValueError:
            continue
        yield {"title": _plain(title[1]), "company": CERREJON, "location": "La Guajira, Colombia",
               "url": url, "expires": expires, "description": "Consulta las funciones y requisitos en el portal de Cerrejón."}


def _tp(fetch):
    page = fetch(_TP_URL).decode("utf-8")
    if "content-moving-card__title" not in page:
        raise ValueError("Cartelera de TP no reconocida")
    for card in re.split(r'<div\s+class="content-moving-card\s*"\s*>', page)[1:]:
        title = re.search(r'<div class="content-moving-card__title[^\"]*">(.*?)</div>', card, re.S)
        location = re.search(r'<div class="content-moving-card__label[^\"]*">(.*?)</div>', card, re.S)
        link = re.search(r'<a href="([^"]+)" class="content-moving-card__cta-cover"', card)
        if not (title and location and link):
            continue
        url = html.unescape(link[1])
        city = _plain(location[1])
        if not valid_link(TP, url) or city not in {"Bogotá", "Medellín", "Barranquilla", "Cali", "Nacionales"}:
            continue
        title = _plain(title[1])
        if not re.search(r"servicio|comercial|ventas|convocatorias|asesor|agente", title, re.I):
            continue
        yield {"title": title, "company": TP, "location": "Colombia" if city == "Nacionales" else city,
               "url": url, "description": "Convocatoria en la página de carreras de TP Colombia. Consulta las condiciones en el formulario publicado por la empresa."}


def _ashby(fetch, source):
    board = ASHBY[source]
    data = json.loads(fetch(f"https://api.ashbyhq.com/posting-api/job-board/{board}"))
    if not isinstance(data, dict) or not isinstance(data.get("jobs"), list):
        raise ValueError("Cartelera de Ashby no reconocida")
    for job in data["jobs"]:
        if not isinstance(job, dict) or job.get("isListed") is not True or not valid_link(source, job.get("jobUrl")):
            continue
        locations = [job, *(job.get("secondaryLocations") or [])]
        cities = []
        for place in locations:
            if not isinstance(place, dict) or not isinstance(place.get("address"), dict):
                continue
            address = place["address"].get("postalAddress", place["address"])
            if isinstance(address, dict) and _text(address.get("addressCountry")).casefold() in {"colombia", "co"}:
                cities.append(_city(address.get("addressLocality") or place.get("location")))
        if not cities:
            continue
        yield {"title": _text(job.get("title")), "company": source, "location": "; ".join(dict.fromkeys(cities)),
               "url": job["jobUrl"], "published": _text(job.get("publishedAt")),
               "category": _text(job.get("department")),
               "mode": {"Hybrid": "Híbrido", "Remote": "Remoto", "OnSite": "Presencial"}.get(job.get("workplaceType"), ""),
               "contract": {"FullTime": "Tiempo completo", "PartTime": "Medio tiempo", "Intern": "Prácticas", "Temporary": "Temporal"}.get(job.get("employmentType"), ""),
               "description": _text(job.get("descriptionPlain"))[:6000]
                              or "Consulta las funciones y los requisitos en la cartelera oficial de la empresa."}


def _rappi(fetch):
    page = fetch(_RAPPI_URL).decode("utf-8")
    if "Vacantes Abiertas" not in page:
        raise ValueError("Cartelera de Rappi no reconocida")
    for match in re.finditer(rf'<a\b[^>]*href="/es/careers/({_UUID})"[^>]*>(.*?)</a>', page, re.S):
        title = re.search(r'<span class="break-words font-medium text-foreground">(.*?)</span>', match[2], re.S)
        location = re.search(r'<span class="break-words text-sm text-muted-foreground">(.*?)</span>', match[2], re.S)
        if not (title and location):
            continue
        cities = [part.strip().removeprefix("Colombia - ") for part in _plain(location[1]).split("•")
                  if part.strip().startswith("Colombia - ")]
        if not cities:
            continue
        yield {"title": _plain(title[1]), "company": RAPPI, "location": "; ".join(cities),
               "url": f"{_RAPPI_URL}/{match[1]}", "description": "Consulta los detalles y requisitos en la página de carreras de Rappi."}


UNDATED_SOURCES = {CERREJON, TP, RAPPI}
SOURCES = {CERREJON: _cerrejon, TP: _tp, RAPPI: _rappi,
           **{name: (lambda fetch, source=name: _ashby(fetch, source)) for name in ASHBY}}
