"""Consulta personal de hechos de vacantes en https://www.buscadordeempleo.gov.co/.

El Buscador Único de Empleo (BUE) expone las vacantes de prestadores del SPE.
No se descargan las páginas de las empresas ni se reproducen sus descripciones.
Cada consulta devuelve como máximo una página por filtro (50 ofertas a la fecha).
El SPE publica su listado de ofertas vigentes, sin un campo de estado por fila.
Se valida cada registro de esa respuesta. No se comprueba que el empleador aún
reciba postulaciones ni se consulta el sitio de destino por cada enlace.
No es una API con garantía de disponibilidad ni una licencia de redistribución.
Ver https://www.serviciodeempleo.gov.co/wp-content/uploads/2025/09/Documento-terminos-y-condiciones.pdf
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from functools import lru_cache
from http.client import HTTPException
from itertools import zip_longest
import json
from pathlib import Path
import re
import ssl
import unicodedata
from urllib.parse import parse_qs, quote, unquote, urlencode, urlsplit

from .. import signals
from ..practices import classify
from ..search import functions
from ..lexicon import CONCEPTS

SOURCE = "Servicio Público de Empleo"
HOSTS = {"www.buscadordeempleo.gov.co"}
_ENDPOINT = "https://www.buscadordeempleo.gov.co/backbue/v1/vacantes/resultados?"
_SISE = "personas.serviciodeempleo.gov.co"
_PORTALS = {
    "www.magneto365.com": ("Magneto", ("/co/empleos/",)),
    "co.computrabajo.com": ("Computrabajo", ("/ofertas-de-trabajo/",)),
    "www.elempleo.com": ("elempleo.com", ("/co/ofertas-trabajo/", "/co/sitio-empresarial/")),
}
APPLY_HOSTS = {_SISE, *_PORTALS}
_REGION = timezone(timedelta(hours=-5))
_PROVIDERS = {
    "COMPUTRABAJO": "Computrabajo",
    "MAGNETO GLOBAL S.A.S.": "Magneto",
    "LEADERSEARCH SAS": "elempleo.com",
}
_EDUCATION = {
    "Tecnólogico": "Tecnológico", "Especilización": "Especialización",
    "Universitarios": "Universitario", "Maestria": "Maestría", "No Aplica": "",
}
# Señales explícitas de anuncios sin vacante, sin descartar profesiones como
# «Analista de publicidad» o «Ejecutivo de ventas».
_NOT_JOB = re.compile(
    r"\b(?:vacante|oferta|convocatoria) (?:ya )?(?:cerrada|cancelada|vencida|inactiva)\b"
    r"|\b(?:anuncio publicitario|contenido patrocinado|compra ahora|inscribete al curso)\b"
    r"|^(?:publicidad|prueba|demo|test|oferta de prueba|vacante de prueba)$"
    r"|^(?:curso gratuito|curso gratis|oferta comercial|anuncio patrocinado)\b"
)


# elempleo.com aloja bolsas de universidades que pueden atender solo a su comunidad.
_CAMPUS = re.compile(r"/co/sitio-empresarial/(?:[^/]*(?:universi|unidades-tecnologicas|politecnic)[^/]*|uis|unab|upb|udes|uts|corhuila|uamerica)/")


class _Results(list):
    failed: tuple[str, ...] = ()


@lru_cache(maxsize=1)
def tls_context() -> ssl.SSLContext:
    # El BUE puede omitir el intermedio de su cadena TLS. Certificado público de
    # https://cacerts.digicert.com/GeoTrustTLSRSACAG1.crt convertido a PEM.
    # Se exige cadena hasta una raíz de confianza del sistema (también en 3.13+).
    context = ssl.create_default_context()
    context.verify_flags &= ~getattr(ssl, "VERIFY_X509_PARTIAL_CHAIN", 0)
    context.load_verify_locations(cafile=str(Path(__file__).with_name("geotrust-g1.pem")))
    return context


def _repair(match) -> str:
    # Los bytes sin letra en cp1252 (la segunda mitad de «Á» o «Í») llegan como
    # caracteres de control. latin-1 los conserva.
    try:
        return b"".join(
            char.encode("latin-1" if "\x80" <= char <= "\x9f" else "cp1252") for char in match[0]
        ).decode("utf-8")
    except UnicodeError:
        return match[0]


# El SPE entrega algunas mayúsculas con el segundo byte perdido («PRÃ\ufffdCTICA»).
# Solo «Á» e «Í» caen en ese caso.
_LOST = re.compile(r"(\w*)[Ãã]\ufffd(?=(\w*))")


def _restore(match) -> str:
    before, after = _fold(match[1].casefold()), _fold(match[2].casefold())
    acute_i = (not after or after[0] in "aos" and not after.startswith("st")
               or before.endswith(("veh", "log", "tecnolog", "qu", "pol", "cl", "cr")) or before == "f")
    letter = "Í" if acute_i else "Á"
    return match[1] + (letter if match[1].isupper() or not match[1] else letter.lower())


def _text(value) -> str:
    if not isinstance(value, str):
        return ""
    if any(marker in value for marker in ("Ã", "â€", "Â", "ðŸ")):
        # Corregir tramo por tramo: un mismo título puede traer texto bueno y dañado.
        value = re.sub(r"[^\x00-\x7f]+", _repair, value)
    if "\ufffd" in value:
        value = _LOST.sub(_restore, value)
    return " ".join(value.split())


def _fold(value: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", value) if not unicodedata.combining(c))


# El SPE compara el municipio con tildes y puntuación exactas. Cada consulta
# nacional devuelve además el catálogo de municipios con vacantes activas.
_CITIES = {
    _fold(city): city for city in (
        "MEDELLÍN", "BOGOTÁ, D.C.", "IBAGUÉ", "CÚCUTA", "POPAYÁN", "MONTERÍA",
        "CHÍA", "ITAGÜÍ", "APARTADÓ", "QUIBDÓ", "TULUÁ",
    )
}
_CITIES.update({
    "BOGOTA": "BOGOTÁ, D.C.", "BOGOTA DC": "BOGOTÁ, D.C.", "BOGOTA D.C.": "BOGOTÁ, D.C.",
    "CARTAGENA": "CARTAGENA DE INDIAS", "ARMENIA": "ARMENIA, QUI", "RIONEGRO": "RIONEGRO, ANT",
    "MOSQUERA": "MOSQUERA, CUN", "BUGA": "GUADALAJARA DE BUGA", "FLORENCIA": "FLORENCIA, CAQ",
})


def _apply_url(raw: str) -> tuple[str, str] | None:
    """Reconstruye enlaces de detalle y rechaza destinos o parámetros ajenos."""
    if not isinstance(raw, str) or len(raw) > 2048 or re.search(r"[\x00-\x1f\x7f\\]", raw):
        return None
    try:
        url = urlsplit(raw)
        if url.scheme == "https" and url.netloc == "go.computrabajo.com" and url.path == "/go/gom":
            # Nunca abrir el redireccionador. Validar el destino como enlace directo.
            target, = parse_qs(url.query, max_num_fields=4)["url"]
            url = urlsplit(target)
            if url.netloc != "co.computrabajo.com":
                return None
        if url.scheme != "https" or url.netloc not in APPLY_HOSTS:
            return None
        if url.netloc == _SISE:
            if url.path != "/detalle_oferta.aspx":
                return None
            params = parse_qs(url.query, max_num_fields=5)
            keys = ("sede_id", "proceso_id", "dep_id")
            if not all(len(params[k]) == 1 and re.fullmatch(r"[0-9]{1,18}", params[k][0]) for k in keys):
                return None
            safe_query = urlencode({k: params[k][0] for k in keys})
            return SOURCE, f"https://{_SISE}/detalle_oferta.aspx?{safe_query}"
        publisher, prefixes = _PORTALS[url.netloc]
        path = unquote(url.path, errors="strict")
        if not path.startswith(prefixes) or not re.fullmatch(r"[\w./()+, @&'–-]+", path):
            return None
        if any(segment in ("", ".", "..") for segment in path[1:].split("/")):
            return None
        return publisher, f"https://{url.netloc}{quote(path)}"
    except (KeyError, ValueError):
        return None


def _detail(provider: dict, code: str) -> tuple[str, str] | None:
    """Exige un prestador y una ficha individual vinculada a la misma oferta."""
    name = _text(provider.get("NOMBRE_PRESTADOR")).upper()
    link = _apply_url(provider.get("URL_DETALLE_VACANTE"))
    if not name or not link:
        return None
    publisher, url = link
    if name in _PROVIDERS and _PROVIDERS[name] != publisher:
        return None
    parts = urlsplit(url)
    if publisher == SOURCE:
        params = parse_qs(parts.query)
        if code != f"{params['sede_id'][0]}-{params['proceso_id'][0]}":
            return None
    elif publisher == "Computrabajo":
        # El ID hexadecimal de Computrabajo es distinto del código numérico SPE.
        if name != "COMPUTRABAJO" or "-" in code or not re.fullmatch(
            r"/ofertas-de-trabajo/oferta-de-trabajo-[^/]+-[A-Fa-f0-9]{32}", parts.path
        ):
            return None
    else:
        # Magneto y elempleo.com conservan el código SPE al final de la ruta.
        if "-" in code or not re.fullmatch(
            rf"/co/(?:empleos|ofertas-trabajo|sitio-empresarial/[^/]+)/[^/]+-{code}", parts.path
        ):
            return None
    return link


def _calendar_day(value) -> date:
    # El BUE representa días de calendario como medianoche UTC. Convertirlos
    # a hora de Bogotá restaría incorrectamente un día.
    value = _text(value)
    if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}(?:T00:00:00(?:\.0+)?Z)?", value):
        raise ValueError("Fecha de vacante inválida")
    return date.fromisoformat(value[:10])


def _experience(months) -> str:
    # Algunos prestadores informan 144 o 720 meses para puestos de entrada.
    # Evitamos convertir valores dudosos o ausentes en requisitos.
    if type(months) is not int or not 0 <= months <= 120:
        return ""
    if months == 0:
        return "0 meses reportados"
    if months % 12:
        return "1 mes" if months == 1 else f"{months} meses"
    return "1 año" if months == 12 else f"{months // 12} años"


def _months(row, publisher):
    """Meses exigidos. Las fichas propias del SPE llegan multiplicadas por doce.

    Comparado el 23 de diciembre de 2026 con las fichas y con las descripciones:
    «6 meses» figura como 72 y «36 meses» como 432. 999 es el tope del campo.
    Los demás portales entregan el valor correcto.
    """
    months = row.get("MESES_EXPERIENCIA_CARGO")
    if type(months) is not int or publisher != SOURCE:
        return months
    return months // 12 if months % 12 == 0 else None


def _job(row: dict, today: date) -> dict | None:
    title = re.sub(r"^(PL\s*[-–—]|\$hNo Codigo vacante\$)\s*", "", _text(row.get("TITULO_VACANTE")))
    code = _text(row.get("CODIGO_VACANTE"))
    places = row.get("CANTIDAD_VACANTES")
    if type(places) is not int or places <= 0 or not re.fullmatch(r"[1-9][0-9]{0,17}(?:-[1-9][0-9]{0,17})?", code):
        return None
    description = _text(row.get("DESCRIPCION_VACANTE"))
    if not any(c.isalpha() for c in title) or len(description.split()) < 4:
        return None
    if any(_NOT_JOB.search(_fold(text.casefold())) for text in (title, description)):
        return None
    try:
        expires = _calendar_day(row.get("FECHA_VENCIMIENTO"))
        published = _calendar_day(row.get("FECHA_PUBLICACION"))
    except ValueError:
        return None
    if not published <= today <= expires:
        return None
    links = row.get("DETALLES_PRESTADOR") or [row]
    if not isinstance(links, list):
        return None
    for provider in links:
        if isinstance(provider, dict):
            detail = _detail(provider, code)
            if detail:
                publisher, url = detail
                break
    else:
        return None

    city = _text(row.get("MUNICIPIO")) or _text(row.get("DEPARTAMENTO"))
    if city == "VACANTES PARA TODO EL TERRITORIO" or not city:
        city = "Colombia"
    if city == "BOGOTÁ, D.C.":
        city = "Bogotá"
    place, sep, region = city.partition(", ")
    contract = _text(row.get("TIPO_CONTRATO"))
    sector = _text(row.get("SECTOR_ECONOMICO"))
    education = _text(row.get("NIVEL_ESTUDIOS"))
    facts = []
    if places > 1:
        facts.append(f"Se ofrecen {places} puestos.")
    if row.get("TELETRABAJO") == 1:
        facts.append("La oferta admite teletrabajo. Confirma si requiere días presenciales.")
    portal = "el Servicio Público de Empleo" if publisher == SOURCE else publisher
    facts.append(f"Consulta las funciones y los requisitos completos en {portal}.")
    job = {
        "title": title.capitalize() if title.isupper() and len(title) > 10 else title,
        "company": "Empresa no informada",
        "location": place.title() + sep + region,
        "url": url,
        "publisher": publisher,
        "published": published.isoformat(),
        "expires": expires.isoformat(),
        "evidence": f"Figura en el SPE con código {code}, cupos y cierre el {expires:%d/%m/%Y}.",
        "description": " ".join(facts),
        "_duties": functions(description) & CONCEPTS,
        "_code": code,
        "category": "" if sector.isdigit() else sector,
        "education": _EDUCATION.get(education, education),
        "contract": {"Término indefinido": "Indefinido", "Otra": ""}.get(contract, contract),
        "experience": _experience(_months(row, publisher)),
        # La descripción completa no se conserva. Solo lo que sirve para recomendar.
        "signals": signals.read(title, description),
    }
    if publisher == "elempleo.com" and _CAMPUS.match(urlsplit(url).path):
        job["signals"].setdefault("requires", []).append(signals.CAMPUS)
    # Varios portales informan 0 meses y piden años en la descripción.
    if job["experience"] in ("", "0 meses reportados"):
        months = signals.experience(description)
        if months:
            job["experience"] = _experience(months)
    # El indicador PLAZA_PRACTICA solo lo diligencian algunos prestadores.
    practice = classify(title, declared=row.get("PLAZA_PRACTICA") == 1,
                        text=description if row.get("MESES_EXPERIENCIA_CARGO") == 0 else "")
    if practice:
        job["practice"] = practice
    if row.get("TELETRABAJO") == 1:
        job["mode"] = "Remoto"
    salary = _text(row.get("RANGO_SALARIAL"))
    band = re.fullmatch(r"\$([0-9]{4,9})\s*-\s*\$([0-9]{4,9})", salary.replace(".", ""))
    if band:
        low, high = map(int, band.groups())
        if 0 < low <= high:
            job.update(salaryMin=low, salaryMax=high, currency="COP")
    elif salary in ("Menos del Salario Mínimo", "A Convenir") or re.fullmatch(r"Mayor de \$[0-9.]+", salary):
        job["salaryLabel"] = salary.capitalize()
    return job


def _page(fetch, page=1, **filters) -> list[dict]:
    if type(page) is not int or not 1 <= page <= 20:
        raise ValueError("El número de página debe estar entre 1 y 20")
    url = _ENDPOINT + urlencode({"page": page, **filters})
    data = json.loads(fetch(url, context=tls_context()))
    if not isinstance(data, dict) or not isinstance(data.get("resultados"), list):
        raise ValueError("Respuesta inesperada del Servicio Público de Empleo")
    if not filters and page == 1:
        for item in data.get("total_municipios") or []:
            city = _text(item.get("municipio")) if isinstance(item, dict) else ""
            if city and len(city) <= 80:
                _CITIES[_fold(city.upper())] = city
    today = datetime.now(_REGION).date()
    return [job for row in data["resultados"][:50] if isinstance(row, dict) and (job := _job(row, today))]


def search(fetch, query: str, city: str = "", page: int = 1) -> list[dict]:
    """Busca por cargo, descripción o código. La ciudad es opcional."""
    query = _fold(_text(query)[:100])
    city = _text(city).upper()[:80]
    filters = {}
    if query:
        filters["BUSQUEDA"] = query
    if city and city != "COLOMBIA":
        filters["MUNICIPIO"] = _CITIES.get(_fold(city), city)
    return _page(fetch, page, **filters)


def search_practices(fetch, query: str = "", city: str = "", page: int = 1) -> list[dict]:
    """Plazas de práctica declaradas y ofertas que las mencionan en el texto."""
    query = _fold(_text(query)[:80])
    city = _text(city).upper()[:80]
    place = {"MUNICIPIO": _CITIES.get(_fold(city), city)} if city and city != "COLOMBIA" else {}
    term = f"practicante {query}" if query else "contrato de aprendizaje"
    rows, errors = {}, []
    for filters in ({"PLAZA_PRACTICA": 1, **({"BUSQUEDA": query} if query else {})}, {"BUSQUEDA": term}):
        try:
            for job in _page(fetch, page, **filters, **place):
                if job.get("practice"):
                    rows.setdefault(job["url"], job)
        except (OSError, HTTPException, ValueError, RecursionError) as exc:
            errors.append(exc)
    if len(errors) == 2:
        raise errors[0]
    return list(rows.values())


# Barrido periódico de prácticas. Computrabajo y las cajas de compensación no
# usan el indicador oficial, por eso se consultan también por palabras.
_PRACTICE_SWEEP = {
    "Plazas de práctica": ({"PLAZA_PRACTICA": 1}, 6),
    "Contrato de aprendizaje": ({"BUSQUEDA": "contrato de aprendizaje"}, 3),
    "Etapa productiva": ({"BUSQUEDA": "etapa productiva"}, 2),
    "Practicante": ({"BUSQUEDA": "practicante"}, 3),
    "Pasante": ({"BUSQUEDA": "pasante"}, 1),
}


def _featured(fetch) -> list[dict]:
    # Recorrer varias páginas por prestador evita que un solo portal domine
    # el catálogo. Mantener dos consultas simultáneas como máximo.
    def collect(name):
        rows = {}
        practices = name in _PRACTICE_SWEEP
        filters, last = _PRACTICE_SWEEP.get(name) or ({"NOMBRE_PRESTADOR": name} if name else {}, 4)
        for page in range(1, last + 1):
            try:
                batch = _page(fetch, page, **filters)
            except (OSError, HTTPException, ValueError, RecursionError):
                return list(rows.values()), False
            fresh = {job["url"]: job for job in batch if job["url"] not in rows
                     and (job.get("practice") or not practices)}
            if not batch or (not fresh and not practices):
                break
            rows.update(fresh)
        return list(rows.values()), True

    pages, failed = [], []
    with ThreadPoolExecutor(max_workers=2) as pool:
        tasks = {
            name: pool.submit(collect, name)
            for name in ("", *_PROVIDERS, *_PRACTICE_SWEEP)
        }
        for name, task in tasks.items():
            rows, complete = task.result()
            if rows or complete:
                pages.append(rows)
            if not complete:
                failed.append(name or SOURCE)
    if not pages:
        raise ValueError("No se pudo consultar el Servicio Público de Empleo")
    unique = {job["url"]: job for batch in zip_longest(*pages) for job in batch if job}
    result = _Results(unique.values())
    result.failed = tuple(failed)
    return result


# Vacantes activas por departamento, para repartir las consultas del barrido
# (22 de diciembre de 2026). Solo define cuántas páginas pedir a cada uno.
WIDE = "Barrido por departamentos"
_DEPARTMENTS = {
    "BOGOTÁ, D.C.": 80711, "ANTIOQUIA": 55094, "VALLE DEL CAUCA": 18162, "CUNDINAMARCA": 16585,
    "SANTANDER": 7773, "ATLÁNTICO": 7680, "RISARALDA": 6805, "BOLÍVAR": 3641, "CALDAS": 3383,
    "META": 2343, "TOLIMA": 2287, "BOYACÁ": 1873, "HUILA": 1865, "NORTE DE SANTANDER": 1683,
    "QUINDIO": 1532, "VACANTES PARA TODO EL TERRITORIO": 1340, "MAGDALENA": 1209, "CAUCA": 1076,
    "CESAR": 1027, "NARIÑO": 872, "CASANARE": 860, "CÓRDOBA": 850, "LA GUAJIRA": 768, "SUCRE": 415,
    "CAQUETÁ": 363, "ARCHIPIÉLAGO DE SAN ANDRÉS, PROVIDENCIA Y SANTA CATALINA": 205, "AMAZONAS": 198,
    "PUTUMAYO": 186, "ARAUCA": 152, "CHOCÓ": 152, "GUAINÍA": 62, "GUAVIARE": 47, "VICHADA": 29,
    "VAUPÉS": 12,
}


def _pages(total):
    limit = next(n for least, n in ((50000, 16), (10000, 10), (5000, 8), (1000, 5), (0, 3)) if total > least)
    return min(limit, -(-total // 50))


def _wide(fetch) -> list[dict]:
    """Recorre todos los departamentos con tres consultas simultáneas como máximo."""
    # Por turnos: primero la página 1 de todos, luego la 2. Un corte no deja
    # sin ofertas a los departamentos del final.
    plan = sorted((page, name) for name, total in _DEPARTMENTS.items() for page in range(1, _pages(total) + 1))
    errors = []

    def read(task):
        page, name = task
        if len(errors) >= 15:
            return None
        try:
            return _page(fetch, page, DEPARTAMENTO=name)
        except (OSError, HTTPException, ValueError, RecursionError):
            errors.append(name)
            return None

    with ThreadPoolExecutor(max_workers=3) as pool:
        batches = list(pool.map(read, plan))
    if all(batch is None for batch in batches):
        raise ValueError("No se pudo recorrer el Servicio Público de Empleo")
    result = _Results({job["url"]: job for batch in batches for job in batch or ()}.values())
    result.failed = tuple(dict.fromkeys(errors))
    return result


SOURCES = {SOURCE: _featured, WIDE: _wide}
