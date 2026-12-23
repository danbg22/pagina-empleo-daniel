"""Catálogo privado en memoria. Ninguna consulta acepta URLs del navegador."""

import hashlib
import re
import ssl
import time
import unicodedata
from collections import Counter, OrderedDict, deque
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from functools import lru_cache
from threading import BoundedSemaphore, Lock, Thread
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, HTTPSHandler, Request, build_opener

from . import signals
from .search import compile_query, document
from .practices import KINDS, classify
from .providers import colombia, corporate, international, keyed, partner, portales

SOURCES = {**colombia.SOURCES, **portales.SOURCES, **corporate.SOURCES, **international.SOURCES,
           **partner.configured_sources(), **keyed.configured_sources()}
HOSTS = colombia.HOSTS | portales.HOSTS | corporate.HOSTS | international.HOSTS | keyed.HOSTS
DESTINATIONS = international.APPLY_HOSTS | colombia.APPLY_HOSTS | portales.APPLY_HOSTS | partner.APPLY_HOSTS | corporate.APPLY_HOSTS | keyed.APPLY_HOSTS
CO = timezone(timedelta(hours=-5))
MAX_BYTES = 10 * 1024 * 1024
# Días que se conserva una oferta desde su publicación, mientras siga vigente.
DAYS = 30
PRACTICE_DAYS = 60
# Las carteleras de empresas retiran la oferta al cerrarla.
BOARD_DAYS = 120
# Segundos entre lecturas de cada fuente. Las demás usan REFRESH_SECONDS.
INTERVALS = {colombia.WIDE: 2700, international.HIMALAYAS: 21600, international.JOBICY: 3600,
             **dict.fromkeys(portales.SOURCES, 900), **dict.fromkeys(corporate.ASHBY, 900),
             # Cada lectura decide si gasta cupo. Casi siempre devuelve lo guardado.
             keyed.GOOGLE: 900, keyed.JOOBLE: 900}
SLOW = (colombia.WIDE, international.HIMALAYAS)
US_COMPANIES = {
    "Twilio", "Sezzle", "Cloudbeds", "Wizeline", "Airbnb", "Datadog", "HubSpot", "Five9", "CookUnity",
    "Fresh Prints", "Verkada", "Netskope", "Alarm.com", "Whop", "ElevenLabs", "AECOM", "AbbVie", "Sutherland",
    "NielsenIQ", "Pebl", "Backblaze", "Factored", "Sonatype", "Hire Hangar", "Blend360", "Teamwork Corporate",
    "Talos Digital", "Exit83",
}
FOREIGN_COMPANIES = {
    "SGS", "Bosch Group", "Accor", "Veolia", "Experian", "Endava", "Eurofins", "Red Bull", "Coface",
    "Syngenta Group", "Continental", "Turner & Townsend", "CI&T", "Binance", "OKX",
    "Nu Colombia", "Sokin", "VTEX", "Clara", "Caseware", "Aleph", "Immiland Canada", "Teleperformance",
    "Despegar", "Superside", "Berlitz", "Hopper", "Assist World", "Applaudo Studios", "UPROSPECT", "Bertoni Solutions",
    "Solvo Global", "LTVplus",
}


class NoRedirects(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def allowed(url, hosts):
    if not isinstance(url, str) or re.search(r'[\s\\\x00-\x1f\x7f]', url):
        return False
    try:
        parsed = urlsplit(url)
        return parsed.scheme == "https" and parsed.netloc.lower() in hosts
    except ValueError:
        return False


def fetch(url, *, context=None, headers=None, data=None):
    if not allowed(url, HOSTS):
        raise ValueError("Destino de consulta inesperado")
    if context is not None and (not context.check_hostname or
                                context.verify_mode != ssl.CERT_REQUIRED):
        raise ValueError("Se requiere TLS verificado")
    headers = {"User-Agent": "Camello/1.0 (consulta privada de empleo)",
               "Accept": "application/json", **(headers or {})}
    if data is not None:
        headers["Content-Type"] = "application/json"
    if urlsplit(url).hostname == "api.smartrecruiters.com":
        headers["Accept-Language"] = "es-MX"
    if urlsplit(url).hostname in {"www.cerrejon.com", "www.tp.com", "careers.rappi.com"}:
        headers["Accept"] = "text/html"
    opener = build_opener(NoRedirects(), HTTPSHandler(context=context))
    with opener.open(Request(url, headers=headers, data=data), timeout=14) as response:
        body = response.read(MAX_BYTES + 1)
        if len(body) > MAX_BYTES:
            raise ValueError("La respuesta excede el límite")
        return body


def fold(text):
    return ''.join(c for c in unicodedata.normalize('NFKD', text.casefold())
                   if not unicodedata.combining(c))


def today():
    return datetime.now(CO).date().isoformat()


def _date_and_instant(value):
    """Respeta fechas de calendario. Los instantes ISO se convierten a Bogotá."""
    if not isinstance(value, str) or not re.fullmatch(
        r"[0-9]{4}-[0-9]{2}-[0-9]{2}(?:T[0-9]{2}:[0-9]{2}:[0-9]{2}"
        r"(?:\.[0-9]+)?(?:Z|[+-][0-9]{2}:[0-9]{2}))?", value
    ):
        raise ValueError("Fecha incompleta")
    if len(value) == 10:
        return date.fromisoformat(value).isoformat(), None
    instant = datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(CO)
    return instant.date().isoformat(), instant.timestamp()


def _window():
    end = today()
    return _start(end, DAYS), end, time.time()


@lru_cache(maxsize=16)
def _start(end, days):
    return (date.fromisoformat(end) - timedelta(days=days - 1)).isoformat()


def _current(item, window):
    start, end, now = window
    if "days" in item:
        start = _start(end, item["days"])
    published = item.get("published", "")
    return ((start <= published <= end or (item.get("activeListing") is True and published <= end))
            and item.get("expires", end) >= end
            and ("expiresAt" not in item or item["expiresAt"] > now))


def _valid_link(source, row):
    url = row.get("url")
    if not allowed(url, DESTINATIONS) or len(url) > 2048:
        return False
    if source == colombia.SOURCE:
        # El conector ya cotejó identificador, prestador y cupos. No aceptar
        # una URL distinta de la ficha canónica ni una vacante sin evidencia.
        return (bool(row.get("expires")) and bool(row.get("evidence"))
                and colombia._apply_url(url) == (row.get("publisher"), url))
    if source in (keyed.GOOGLE, keyed.JOOBLE):
        return keyed.valid_link(source, row.get("publisher"), url)
    if row.get("publisher", source) != source:
        return False
    if source in international.SOURCES:
        return international.valid_link(source, url)
    if source in corporate.SOURCES:
        return corporate.valid_link(source, url)
    if source in partner.configured_sources():
        return partner.valid_link(source, url)
    if source == "SmartRecruiters":
        match = portales._SMART_LINK.fullmatch(url)
        return bool(match and match[1] in portales._SMART)
    if source == "Greenhouse":
        match = re.fullmatch(r"https://job-boards\.greenhouse\.io/([a-z0-9-]+)/jobs/[0-9]{1,20}", url)
        return bool(match and match[1] in portales._GREENHOUSE)
    if source == "Lever":
        match = re.fullmatch(
            r"https://jobs\.lever\.co/([a-z0-9-]+)/[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}", url)
        return bool(match and match[1] in portales._LEVER)
    return False


# Señales explícitas, no un dictamen sobre la identidad del empleador.
_NOTICE = re.compile(
    r"\b(?:telegram|t\.me/|wa\.me/|bolsa de (?:empleo|trabajo)|banco de hojas de vida|"
    r"talent (?:pool|community|network)|future opportunities|open application|"
    r"postulacion espontanea|no (?:ves|encuentras) tu vacante|vacante (?:cerrada|de prueba)|oferta de prueba)\b"
    r"|^(?:prueba|publicidad|test|demo|sin titulo|no aplica|n/?a)$"
    r"|(?:https?://|www\.)"
)
_REQUEST_FOR_MONEY = re.compile(
    r"\b(?:paga|consigna|transfiere|deposita)\b.{0,40}\bpara (?:postular|aplicar|"
    r"reservar (?:tu |el )?cupo|iniciar el proceso)|\b(?:ingresos garantizados sin trabajar|"
    r"gana dinero (?:facil|sin trabajar)|inversion inicial obligatoria)\b"
)


def _title(value):
    text = " ".join(value.split())
    plain = fold(text)
    if (not any(c.isalpha() for c in text) or len(text) > 200
            or _NOTICE.search(plain) or colombia._NOT_JOB.search(plain)):
        return ""
    text = re.sub(r"^lider\b", "Líder", text, flags=re.I)
    return text[:1].upper() + text[1:]


def _salary_valid(row):
    amounts = [row[k] for k in ("salaryMin", "salaryMax") if k in row]
    return not amounts or (
        row.get("currency") == "COP"
        and "salaryMin" in row
        and all(type(n) is int and 0 < n < 10**12 for n in amounts)
        and amounts[0] <= amounts[-1]
    )


_UNKNOWN = re.compile(
    r"(?:(?:empresa|compania|empleador|salario|ubicacion|informacion|datos?) )?"
    r"(?:confidencial(?:es)?|reservad[oa]|anonim[oa]|no (?:informad[oa]|disponible|especificad[oa]|"
    r"reportad[oa]|definid[oa])|sin (?:datos|informacion|especificar)|a (?:convenir|definir)|n/?a|[-.]+)"
)


def _only_title(item):
    """Omitir solo fichas anónimas sin datos concretos para tomar una decisión."""
    def useful(key):
        value = fold(item.get(key, "")).strip(" .")
        return value and not _UNKNOWN.fullmatch(value)

    if item.get("salaryMin") or any(useful(k) for k in (
        "company", "salaryLabel", "mode", "contract", "experience", "education", "practice",
    )):
        return False
    if useful("location") and fold(item["location"]) not in {"colombia", "nacional", "todo el pais"}:
        return False
    description = fold(item["description"]).split("consulta las funciones y los requisitos")[0]
    description = description.replace(fold(item["title"]), "").strip(" .:-")
    return not description or bool(_UNKNOWN.fullmatch(description))


def prepare(source, rows):
    """Admite solo vacantes recientes que pasaron las validaciones del conector."""
    result = []
    window = _window()
    seen = set()
    for row in rows:
        if not isinstance(row, dict) or not _valid_link(source, row) or row["url"] in seen:
            continue
        if not all(isinstance(row.get(k), str) and row[k].strip()
                   for k in ("title", "company", "location")) or not _salary_valid(row):
            continue
        item = {}
        try:
            practice = row.get("practice") or classify(
                row["title"], declared=row.get("contract") == "Prácticas")
            if practice in KINDS:
                item["practice"] = practice
                item["days"] = PRACTICE_DAYS
            if source in portales.SOURCES:
                item["days"] = BOARD_DAYS
            if source in corporate.SOURCES:
                item["activeListing"] = True
            if source in (keyed.GOOGLE, keyed.JOOBLE) and not row.get("published"):
                # El buscador no siempre informa la fecha. Se retira al dejar de aparecer.
                item["published"], instant, item["activeListing"] = "", None, True
            elif source in corporate.UNDATED_SOURCES and row.get("published") is None:
                item["published"], instant = "", None
            else:
                item["published"], instant = _date_and_instant(row.get("published"))
            if instant is not None and instant > window[2]:
                continue
            if instant is not None:
                item["publishedAt"] = int(instant)
            if row.get("expires") not in (None, ""):
                item["expires"], end = _date_and_instant(row["expires"])
                if end is not None:
                    item["expiresAt"] = end
        except (ValueError, OverflowError):
            continue
        if not _current(item, window):
            continue
        title = _title(row["title"])
        description = row.get("description") or ""
        if (not title or not isinstance(description, str)
                or _REQUEST_FOR_MONEY.search(fold(title + " " + description[:16000]))):
            continue
        item.update({k: " ".join(row[k].split())[:200] for k in (
            "company", "location", "publisher", "mode", "contract", "experience",
            "category", "currency", "education", "salaryLabel", "origin",
        ) if isinstance(row.get(k), str) and row[k].strip()})
        if item.get("practice") and item.get("contract") in (None, "Prácticas"):
            item["contract"] = item["practice"]
        item["description"] = description[:6000]
        item.update({key: row[key] for key in ("salaryMin", "salaryMax") if key in row})
        if item["company"] in US_COMPANIES:
            item["origin"] = "Estados Unidos"
        elif item["company"] in FOREIGN_COMPANIES:
            item["origin"] = "Internacional"
        item["title"] = title
        if _only_title(item):
            continue
        item.update(signals.valid(row["signals"]) if "signals" in row else signals.read(title, description))
        if source != colombia.SOURCE and not item.get("experience") and not item.get("practice"):
            months = signals.experience(description)
            if months:
                item["experience"] = colombia._experience(months)
        item["source"] = source
        item.setdefault("publisher", source)
        if source == colombia.SOURCE:
            if not isinstance(row["evidence"], str) or not row["evidence"].strip():
                continue
            item["evidence"] = row["evidence"][:240]
        elif source in corporate.SOURCES:
            item["evidence"] = f"Figura en la cartelera oficial de {source}, consultada directamente."
        elif source in international.SOURCES:
            item["evidence"] = f"Publicada en {source}, portal de empleo remoto que indica contratación en Colombia."
        elif source in (keyed.GOOGLE, keyed.JOOBLE):
            item["evidence"] = f"Figura en {item['publisher']} según {source}. Confirma que siga abierta."
        elif source in partner.configured_sources():
            item["evidence"] = f"Oferta recibida mediante una exportación de {source}."
        else:
            item["evidence"] = (
                f"Figura en la cartelera pública de {item['company']} en {source}. "
                f"Identificador de la oferta {row['url'].rsplit('/', 1)[-1]}."
            )
        item["url"] = row["url"]
        item["id"] = hashlib.sha256(row["url"].encode()).hexdigest()[:24]
        item["_index"] = document(item, row.get("_duties"), row.get("_code", ""))
        seen.add(item["url"])
        result.append(item)
    return result


def _rank(job, relevance, end):
    title = job["title"]
    exact, matches = relevance
    age = (date.fromisoformat(end) - date.fromisoformat(job["published"])).days if job["published"] else 7
    details = sum(bool(job.get(k)) for k in ("contract", "mode", "education", "experience"))
    known = job["company"] != "Empresa no informada"
    # No hay datos de popularidad. Priorizar condiciones publicadas y claras.
    return (-int(exact), -matches, age, "salaryMin" not in job,
            -details, not known, -job.get("salaryMin", 0), len(title))


def _same_offer(other, job):
    if fold(job["company"]).startswith(("empresa no", "confidencial", "empresa confidencial")):
        return False
    if job["publisher"] == other["publisher"] and job["source"] in corporate.SOURCES:
        return False
    for field in ("mode", "contract", "salaryMin", "salaryMax", "experience", "education"):
        if job.get(field) and other.get(field) and job[field] != other[field]:
            return False
    return (other["publisher"] != job["publisher"]
            or bool(job["description"] and job["description"] == other["description"]))


def combine(rows, query="", city="", matched=(), *, window=None, plan=None):
    """Agrupa fichas coincidentes sin mezclar empleadores anónimos ni condiciones distintas."""
    window = window or _window()
    plan = plan or compile_query(query, city)
    unique = {}
    for job in rows:
        if not _current(job, window):
            continue
        if not plan.filters.accepts(job, window[1]):
            continue
        relevance = plan.relevance(job.get("_index") or document(job), job["id"] in matched)
        if relevance is None:
            continue
        previous = unique.get(job["id"])
        # Si el prestador entrega su propia ficha, preferirla sobre una copia
        # del mismo enlace recibida mediante un agregador.
        if previous is None or (job["source"] == job["publisher"]
                                and previous[1]["source"] != previous[1]["publisher"]):
            unique[job["id"]] = (_rank(job, relevance, window[1]), job)
    ranked = list(unique.values())
    ranked.sort(key=lambda pair: pair[0])

    found, grouped, turns = [], {}, {}
    for rank, job in ranked:
        key = tuple(fold(job[k]) for k in ("title", "company", "location", "published"))
        other = grouped.get(key)
        link = {k: job[k] for k in ("url", "source", "publisher")}
        if other and _same_offer(other, job):
            other["links"].append(link)
            continue
        item = {**job, "links": [link]}
        item.pop("_index", None)
        grouped[key] = item
        # A igualdad de coincidencia, dar a cada portal un turno por día
        # de ventaja. Una cartelera muy grande no monopoliza la primera página.
        group = (*rank[:2], job["publisher"])
        turn = turns.get(group, 0)
        turns[group] = turn + 1
        priority = (*rank[:2], rank[2] + turn, *rank[2:])
        found.append((priority, item))
    found.sort(key=lambda pair: pair[0])
    return [item for _, item in found]


# Campos que la lista no necesita.
_DETAIL = {"description", "evidence", "url", "expiresAt", "days"}
MAX_LISTED = 12000


class Busy(Exception):
    pass


class Cache:
    """Caché pequeña, con presupuesto compartido para consultas bajo demanda."""

    def __init__(self):
        self.lock = Lock()
        self.items = OrderedDict()
        self.recent = deque()
        self.slots = BoundedSemaphore(3)

    def load(self, key, read):
        now = time.monotonic()
        with self.lock:
            if key in self.items:
                timestamp, value = self.items[key]
                if now - timestamp < 600:
                    return value
            while self.recent and self.recent[0] < now - 60:
                self.recent.popleft()
            if len(self.recent) >= 30 or not self.slots.acquire(blocking=False):
                raise Busy()
            self.recent.append(now)
        try:
            value = read()
            with self.lock:
                self.items[key] = (now, value)
                if len(self.items) > 64:
                    self.items.popitem(last=False)
            return value
        finally:
            self.slots.release()


class Catalog:
    # Cada cinco minutos, salvo las fuentes de INTERVALS. Si se pierde un ciclo
    # completo, ocultar la muestra hasta que haya otra lectura satisfactoria.
    REFRESH_SECONDS = 300

    def __init__(self):
        self.lock = Lock()
        self.cache = Cache()
        self.sources = {name: ([], None, "loading") for name in SOURCES}
        # Solo metadatos de las últimas lecturas. Sin ofertas, consultas ni IP.
        self.journal = {name: deque(maxlen=12) for name in SOURCES}
        self.generation = {name: 0 for name in SOURCES}

    def version(self):
        """Cambia con cada lectura. Evita reenviar el catálogo si sigue igual."""
        with self.lock:
            return f"{today()}-{sum(self.generation.values())}"

    def update(self, name):
        try:
            raw = SOURCES[name](fetch)
            items = prepare(colombia.SOURCE if name == colombia.WIDE else name, raw)
            # Una fuente puede estar disponible sin publicar nada esta semana.
            status = "partial" if getattr(raw, "failed", ()) else "ok"
        except Exception as exc:
            print(f"{name}: {type(exc).__name__}", flush=True)
            items, status = [], "error"
        timestamp = int(time.time())
        with self.lock:
            previous, read, state = self.sources[name]
            if status == "error" and name in SLOW and self._usable(name, read, state, timestamp):
                # Una falla puntual no debe borrar un barrido que aún es reciente.
                items, timestamp, status = previous, read, "partial"
            self.sources[name] = items, timestamp, status
            self.generation[name] += 1
            self.journal[name].append(dict(updated=timestamp, status=status, count=len(items)))

    def _usable(self, name, timestamp, status, now):
        return (status in ("ok", "partial") and timestamp is not None
                and 0 <= now - timestamp < 2 * INTERVALS.get(name, self.REFRESH_SECONDS))

    def run(self):
        def loop(names):
            due = dict.fromkeys(names, 0)
            while True:
                now = time.monotonic()
                ready = [name for name in names if due[name] <= now]
                with ThreadPoolExecutor(max_workers=4) as pool:
                    list(pool.map(self.update, ready))
                for name in ready:
                    failed = self.sources[name][2] == "error"
                    due[name] = now + (self.REFRESH_SECONDS if failed
                                       else INTERVALS.get(name, self.REFRESH_SECONDS)) - 1
                time.sleep(max(1, self.REFRESH_SECONDS - (time.monotonic() - now)))
        # Los barridos largos van aparte para no retrasar las demás fuentes.
        Thread(target=loop, args=([n for n in SOURCES if n not in SLOW],), daemon=True).start()
        for name in SLOW:
            Thread(target=loop, args=([name],), daemon=True).start()

    def search(self, query="", city="", page=1, practices=False):
        if type(page) is not int or not 1 <= page <= 20:
            raise ValueError("Página inválida")
        extra = []
        warning = None
        plan = compile_query(query, city)
        city = plan.filters.city
        practices = practices or plan.filters.practices
        more = True

        def read_page():
            find = colombia.search_practices if practices else colombia.search
            rows = find(fetch, plan.provider, city, page)
            # No seguir ofreciendo páginas si ya no hay publicaciones recientes.
            return prepare(colombia.SOURCE, rows)

        if plan.provider or city or page > 1 or practices:
            with self.lock:
                generation = self.generation[colombia.SOURCE]
            key = ("search", generation, today(), plan.provider.casefold(), city.casefold(), page, practices)
            try:
                extra = self.cache.load(key, read_page)
                more = bool(extra)
            except Busy:
                warning = "Espera un momento para otra consulta al Servicio Público de Empleo."
            except Exception:
                warning = "El Servicio Público de Empleo no respondió a esta búsqueda. Hay resultados parciales."
        with self.lock:
            snapshot = self.sources.copy()
        sources = []
        rows = list(extra)
        window = _window()
        for name, (items, timestamp, status) in snapshot.items():
            if self._usable(name, timestamp, status, window[2]):
                items = [item for item in items if _current(item, window)]
            else:
                items = []
                if status != "loading":
                    status = "error"
                elif name in SLOW:
                    status = "updating"
            if page == 1:
                rows.extend(items)
            publishers = dict(Counter(item["publisher"] for item in items))
            sources.append(dict(name=name, count=len(items), updated=timestamp,
                                status=status, publishers=publishers))
        if practices:
            rows = [item for item in rows if item.get("practice")]
        jobs = combine(rows, matched={x["id"] for x in extra}, window=window, plan=plan)
        found = len(jobs)
        if found > 500:
            # El detalle se pide al abrir la oferta. Así caben miles en una respuesta.
            kept = {x["id"] for x in extra}
            jobs = [job if job["id"] in kept else {k: v for k, v in job.items() if k not in _DETAIL}
                    for job in jobs[:MAX_LISTED]]
        return dict(jobs=jobs, total=found, version=self.version(), sources=sources, warning=warning,
                    refreshSeconds=self.REFRESH_SECONDS, interpretation=plan.interpretation,
                    date=window[1], more=page < 20 and more and (not warning or page > 1))

    def detail(self, job_id):
        window = _window()
        with self.lock:
            snapshot = self.sources.copy()
        for name, (items, timestamp, status) in snapshot.items():
            if name != "SmartRecruiters" and self._usable(name, timestamp, status, window[2]):
                job = next((x for x in items if x["id"] == job_id), None)
                if job and _current(job, window):
                    return {k: job[k] for k in ("description", "evidence")}
        source = "SmartRecruiters"
        with self.lock:
            items, timestamp, status = self.sources[source]
            generation = self.generation[source]
        job = next((x for x in items if x["id"] == job_id), None)
        if not (job and self._usable(source, timestamp, status, window[2]) and _current(job, window)):
            raise KeyError()
        try:
            data = self.cache.load(("detail", generation, job_id),
                                   lambda: portales.smart_detail(fetch, job["url"]))
            if not _salary_valid(data) or _REQUEST_FOR_MONEY.search(fold(data.get("description", ""))):
                raise ValueError("Detalle inconsistente")
        except ValueError as exc:
            # Una ficha retirada o incompatible deja de estar disponible.
            with self.lock:
                rows, updated, state = self.sources[source]
                if generation == self.generation[source]:
                    self.sources[source] = [x for x in rows if x["id"] != job_id], updated, state
            raise KeyError() from exc
        if "salaryMin" in data:
            # Enriquecer futuras búsquedas sin provocar peticiones masivas de detalle.
            with self.lock:
                rows, updated, state = self.sources[source]
                if generation == self.generation[source]:
                    pay = {k: data[k] for k in ("salaryMin", "salaryMax", "currency") if k in data}
                    self.sources[source] = (
                        [{**x, **pay} if x["id"] == job_id else x for x in rows], updated, state)
        return data
