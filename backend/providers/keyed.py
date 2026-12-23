"""Buscadores que exigen una clave gratuita. Sin clave no se consultan.

- Google Empleos mediante JSearch (https://www.openwebninja.com/api/jsearch). Es
  la vía para ver parte de las ofertas de LinkedIn, que no ofrece una API de
  consulta. Camello nunca abre LinkedIn. Las condiciones de JSearch permiten
  mostrar sus datos dentro de un producto propio y dejan a cargo de quien los
  usa el cumplimiento de las condiciones de cada portal de origen.
- Jooble (https://jooble.org/api/about), agregador con cupo por clave.

El plan gratuito es pequeño y el servidor se reinicia a menudo. Por eso el cupo y
las últimas ofertas se guardan en ~/.config/camello, fuera del repositorio.
"""

import json
import os
from pathlib import Path
import re
import tempfile
import time
from urllib.parse import urlencode

from .. import signals
from . import colombia
from .portales import _city, _items, _object, _plain, _Results, _text

GOOGLE = "Google Empleos"
JOOBLE = "Jooble"
LINKEDIN = "LinkedIn"
HOSTS = {"api.openwebninja.com", "jooble.org"}
APPLY_HOSTS = {"www.linkedin.com", "jooble.org", "co.jooble.org"}
_STATE = Path.home() / ".config" / "camello" / "buscadores.json"
_KEYS = {GOOGLE: "CAMELLO_JSEARCH_KEY", JOOBLE: "CAMELLO_JOOBLE_KEY"}
# Consultas por mes. JSearch regala 200. Jooble entrega 500 por clave en total.
_LIMITS = {GOOGLE: ("CAMELLO_JSEARCH_LIMIT", 170), JOOBLE: ("CAMELLO_JOOBLE_LIMIT", 60)}
_QUERIES = {GOOGLE: "CAMELLO_JSEARCH_QUERIES", JOOBLE: "CAMELLO_JOOBLE_QUERIES"}
# Se rotan de una en una. Se cambian con las variables, separadas por punto y coma.
_DEFAULTS = {
    # «via linkedin» limita los resultados a ese portal. Los demás ya se leen por otras vías.
    GOOGLE: tuple(f"{q} via linkedin" for q in (
        "ingeniero junior en Bogotá, Colombia", "ingeniero en Bucaramanga, Colombia", "practicante en Bogotá, Colombia",
        "automatización en Colombia", "practicante en Medellín, Colombia", "desarrollador junior en Colombia",
        "ingeniero mecatrónico en Colombia", "ingeniero en Medellín, Colombia", "auxiliar administrativo en Bogotá, Colombia",
        "analista en Bogotá, Colombia", "ingeniero en Barranquilla, Colombia", "mantenimiento en Colombia",
        "asesor comercial en Cali, Colombia", "analista de datos en Colombia", "recién egresado en Colombia",
        "empleo en Bucaramanga, Colombia")),
    JOOBLE: ("ingeniero", "practicante", "auxiliar administrativo", "desarrollador", "mantenimiento", "analista"),
}
# Días que se conserva una oferta desde la última vez que apareció.
_KEEP = 7
# Al estrenar una clave se hacen varias consultas seguidas para no empezar vacío.
_START = 6
_LINKEDIN = re.compile(r"https://(?:[a-z]{2,3}\.)?linkedin\.com/jobs/view/(?:[^/?#\s]*-)?([0-9]{6,20})/?(?:[?#]\S*)?")
_JOOBLE = re.compile(r"(https://(?:co\.)?jooble\.org/(?:desc|jdp)/-?[0-9]{5,25})(?:\?\S*)?")
# Google responde en el idioma de la consulta y a veces une dos tipos: «Tiempo completo y Pasantía».
_KINDS = (("intern", "Prácticas"), ("pasant", "Prácticas"), ("prácticas", "Prácticas"), ("contract", "Prestación de servicios"),
          ("tempor", "Temporal"), ("part", "Medio tiempo"), ("medio tiempo", "Medio tiempo"),
          ("full", "Tiempo completo"), ("tiempo completo", "Tiempo completo"))
# Ya se leen mediante el Servicio Público de Empleo.
_COVERED = re.compile(r"computrabajo|elempleo|magneto|serviciodeempleo", re.I)


def _key(source):
    value = os.getenv(_KEYS[source], "").strip()
    return value if re.fullmatch(r"[\w.-]{8,200}", value) else ""


def configured_sources():
    return {source: read for source, read in ((GOOGLE, _google), (JOOBLE, _jooble)) if _key(source)}


def linkedin_url(url):
    """Ficha canónica, sin el rastreo que añade cada buscador."""
    match = _LINKEDIN.fullmatch(url) if isinstance(url, str) else None
    return f"https://www.linkedin.com/jobs/view/{match[1]}" if match else ""


def valid_link(source, publisher, url):
    if publisher == JOOBLE:
        match = _JOOBLE.fullmatch(url)
        return bool(match) and match[1] == url
    if source == JOOBLE:
        return False
    if publisher == LINKEDIN:
        return linkedin_url(url) == url
    return colombia._apply_url(url) == (publisher, url)


def _load():
    try:
        data = json.loads(_STATE.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def _save(data):
    _STATE.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    handle, name = tempfile.mkstemp(dir=_STATE.parent)
    with os.fdopen(handle, "w", encoding="utf-8") as file:
        json.dump(data, file, ensure_ascii=False)
    os.replace(name, _STATE)


def _limit(source):
    name, default = _LIMITS[source]
    value = os.getenv(name, "")
    return int(value) if re.fullmatch(r"[0-9]{1,6}", value) else default


def _rotate(source, ask, now=None):
    """Reparte el cupo en el mes, salvo unas consultas iniciales seguidas."""
    result = _turn(source, ask, now)
    for _ in range(_START - 1):
        state = _object(_load().get(source))
        if result.failed or state.get("used", 0) >= _START * 2 or len(result) >= 40:
            break
        result = _turn(source, ask, now, starting=True)
    return result


def _turn(source, ask, now=None, starting=False):
    now = now or time.time()
    month = time.strftime("%Y-%m", time.gmtime(now))
    state = _object(_load().get(source))
    used = state.get("used", 0) if state.get("month") == month else 0
    limit = _limit(source)
    rows = {url: item for url, item in _object(state.get("rows")).items()
            if isinstance(item, dict) and now - item.get("seen", 0) < _KEEP * 86400}
    failed = bool(state.get("failed"))
    if used < limit and (starting or now - state.get("last", 0) >= max(900, 31 * 86400 / limit)):
        queries = [q.strip() for q in os.getenv(_QUERIES[source], "").split(";") if q.strip()] or _DEFAULTS[source]
        turn = state.get("turn", 0)
        # Anotar el gasto antes de consultar. Un fallo también consume cupo.
        state = {"month": month, "used": used + 1, "last": now, "turn": turn + 1, "rows": rows, "failed": True}
        _save({**_load(), source: state})
        try:
            for row in ask(queries[turn % len(queries)][:120]):
                rows[row["url"]] = {"seen": now, "row": row}
            failed = False
        except Exception as exc:
            # No registrar el mensaje: la dirección de Jooble contiene la clave.
            print(f"{source}: {type(exc).__name__}", flush=True)
            failed = True
        _save({**_load(), source: {**state, "rows": rows, "failed": failed}})
    if failed and not rows:
        raise ValueError(f"{source} no respondió")
    result = _Results(item["row"] for item in rows.values())
    result.failed = (source,) if failed else ()
    return result


def _google_job(item):
    # La consulta ya pide Colombia y Google suele dejar vacíos el país y la ciudad.
    if _text(item.get("job_country")).upper() not in {"", "CO"}:
        return None
    options = [item.get("job_apply_link"),
               *(_object(o).get("apply_link") for o in item.get("apply_options") or [])]
    # Preferir la ficha de LinkedIn. Los destinos desconocidos se descartan.
    links = [(LINKEDIN, url) for url in map(linkedin_url, options) if url]
    links += [link for link in map(colombia._apply_url, options) if link]
    links += [(JOOBLE, match[1]) for match in (_JOOBLE.fullmatch(_text(url)) for url in options) if match]
    if not links:
        return None
    publisher, url = links[0]
    title = _text(item.get("job_title"))
    # «Bogotá     •  a través de LinkedIn»
    place = _text(item.get("job_city")) or _text(item.get("job_location")).split("•")[0].strip()
    kind = _text(item.get("job_employment_type")).lower()
    description = _plain(_text(item.get("job_description"))[:20000])
    row = {
        "title": title, "company": _text(item.get("employer_name")) or "Empresa no informada",
        "location": _city(place), "url": url, "publisher": publisher,
        "published": _text(item.get("job_posted_at_datetime_utc"))[:10],
        "contract": next((label for key, label in _KINDS if key in kind), ""),
        "description": f"Encontrada mediante Google Empleos. Consulta las funciones y los requisitos en {publisher}.",
        "signals": signals.read(title, description),
    }
    if item.get("job_is_remote") is True:
        row["mode"] = "Remoto"
    months = signals.experience(description)
    if months is not None:
        row["experience"] = colombia._experience(months)
    return row if title else None


def _google(fetch):
    def ask(query):
        url = "https://api.openwebninja.com/jsearch/search-v2?" + urlencode(
            {"query": query, "country": "co", "language": "es", "date_posted": "month"})
        data = _object(json.loads(fetch(url, headers={"x-api-key": _key(GOOGLE)}))).get("data")
        jobs = data.get("jobs") if isinstance(data, dict) else data
        return [row for row in map(_google_job, _items(jobs)) if row]
    return _rotate(GOOGLE, ask)


def _jooble_job(item):
    match = _JOOBLE.fullmatch(_text(item.get("link")))
    title = _plain(item.get("title"))
    if not match or not title or _COVERED.search(_text(item.get("source"))):
        return None
    snippet = _plain(item.get("snippet"))
    return {
        "title": title, "company": _text(item.get("company")) or "Empresa no informada",
        "location": _city(item.get("location")), "url": match[1], "publisher": JOOBLE,
        "published": _text(item.get("updated"))[:10],
        "description": "Encontrada mediante Jooble. Consulta las funciones y los requisitos en la publicación.",
        "signals": signals.read(title, snippet),
    }


def _jooble(fetch):
    def ask(query):
        body = json.dumps({"keywords": query, "location": "Colombia", "page": "1"}).encode()
        data = _object(json.loads(fetch(f"https://jooble.org/api/{_key(JOOBLE)}", data=body)))
        return [row for row in map(_jooble_job, _items(data.get("jobs"))) if row]
    return _rotate(JOOBLE, ask)


def _check():
    """Prueba manual: python3 -m backend.providers.keyed"""
    from ..catalog import fetch, prepare
    if not configured_sources():
        print("No hay claves configuradas:", ", ".join(_KEYS.values()))
    for source, read in configured_sources().items():
        try:
            jobs = prepare(source, read(fetch))
            state = _object(_load().get(source))
            linkedin = sum(job["publisher"] == LINKEDIN for job in jobs)
            print(f"{source}: {len(jobs)} ofertas, {linkedin} de LinkedIn. "
                  f"Consultas del mes: {state.get('used')} de {_limit(source)}.")
        except Exception as exc:
            print(f"{source}: falló ({type(exc).__name__}). Revisa la clave.")


if __name__ == "__main__":
    _check()
