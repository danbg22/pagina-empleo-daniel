"""Separa restricciones explícitas del texto que debe buscar el catálogo."""

from dataclasses import dataclass
from datetime import date
from functools import lru_cache
import re
import unicodedata

from .practices import classify


def _fold(value):
    return "".join(c for c in unicodedata.normalize("NFD", value.lower())
                   if not unicodedata.combining(c))


# Los nombres ambiguos se interpretan como ciudad solo tras una preposición.
_PLACES = """
Bogotá|Medellín|Cali|Barranquilla|Cartagena|Bucaramanga|Pereira|Santa Marta|
Valledupar|Cúcuta|Ibagué|Villavicencio|Manizales|Montería|Pasto|Neiva|Armenia|
Popayán|Sincelejo|Tunja|Florencia|Yopal|Riohacha|Quibdó|Arauca|Leticia|Mocoa|
Mitú|San José del Guaviare|Inírida|Puerto Carreño|San Andrés|Soacha|Envigado|
Itagüí|Rionegro|Sabaneta|Bello|Chía|Mosquera|Funza|Cota|Madrid|Zipaquirá|
Cajicá|Facatativá|Fusagasugá|Palmira|Yumbo|Buga|Tuluá|Buenaventura|Dosquebradas|
Barrancabermeja|Girón|Floridablanca|Piedecuesta|Soledad|Malambo|Duitama|Sogamoso
""".replace("\n", "").split("|")
_CITIES = {_fold(c): c for c in _PLACES}
_CITIES.update({"bogota dc": "Bogotá", "bogota d.c.": "Bogotá", "bogota, d.c.": "Bogotá",
                "cartagena de indias": "Cartagena", "santiago de cali": "Cali",
                "san jose de cucuta": "Cúcuta", "colombia": "", "toda colombia": ""})
_CITY = re.compile(
    r"(?<!\w)(?P<prep>(?:en|para|desde) (?:la ciudad de )?)?(?P<name>"
    + "|".join(map(re.escape, sorted(_CITIES, key=len, reverse=True))) + r")(?!\w)"
)
_MODE = re.compile(
    r"\b(?:modalidad |100% )?(?:(?P<remote>remot[oa]s?|remote|teletrabajo|desde (?:mi )?casa|home office|trabaj(?:o|ar) en casa)"
    r"|(?P<hybrid>hibrid[oa]s?|hybrid)|(?P<office>presencial(?:es)?))\b"
)
_MODES = {"remote": "Remoto", "hybrid": "Híbrido", "office": "Presencial"}
_NO_EXPERIENCE = re.compile(
    r"\b(?:sin (?:requerir |necesidad de )?experiencia(?: laboral)?(?: previa)?|primer empleo"
    r"|no tengo experiencia|(?:que )?no (?:pidan?|exijan?|requieran?) experiencia)\b"
)
_PRACTICE = re.compile(
    r"\b(?:practicantes?|practicas?(?: profesionales?| laborales?| universitarias?)?|pasantes?|pasantias?"
    r"|aprendi(?:z|ces)(?: sena)?|contrato de aprendizaje|etapa productiva|internship)\b"
)
_AGE = re.compile(r"\b(?:publicad[oa]s? )?(?:hoy|(?:en )?(?:los )?ultimos? (\d{1,2}) dias?|ultima semana)\b")
_SALARY = re.compile(
    r"(?<!\w)(?:(?:con )?(?:sueldo|salario|pago) |(?:que )?pag(?:ue[n]?|an) )?"
    r"(?P<op>desde|a partir de|de|minimo(?: de)?|mas de|superior a|mayor a|mayor de|hasta|menor a|menor de|inferior a|menos de|>=?|<=?)?\s*"
    r"(?:cop\s*)?\$?\s*(?:(?P<million>\d{1,3}(?:[.,]\d{1,2})?)\s*(?:millones|millon|mm)"
    r"|(?P<amount>\d{1,3}(?:[.,]\d{3}){2}|\d{6,9}))"
    r"(?: (?:cop|pesos))?(?: mensuales)?(?![.,]\d|\w)"
)
_INTRO = re.compile(
    r"^(?:(?:hola|por favor|hay|que|tengo experiencia en|tengo experiencia como|me gustaria|busco|buscando|quiero|necesito|estoy|muestrame|encuentra|dame|ver"
    r"|trabajar|la empresa|empleos?|trabajos?(?! social\b)|ofertas?|vacantes?|como|para|de|en|un|una|las?|los?)\b[ ,:]+)+"
)


@lru_cache(maxsize=4096)
def _location(value):
    return _fold(value)


@dataclass(frozen=True)
class Intent:
    text: str
    city: str
    practices: bool = False
    modes: tuple[str, ...] = ()
    no_experience: bool = False
    salary_min: int = 0
    salary_max: int = 0
    days: int = 0

    def description(self):
        labels = [self.city, " o ".join(self.modes)]
        if self.practices:
            labels.append("Prácticas")
        if self.no_experience:
            labels.append("Sin experiencia")
        if self.salary_min:
            labels.append(f"Desde ${self.salary_min:,}".replace(",", "."))
        if self.salary_max:
            labels.append(f"Hasta ${self.salary_max:,}".replace(",", "."))
        if self.days:
            labels.append("Hoy" if self.days == 1 else f"Últimos {self.days} días")
        return " · ".join(filter(None, labels))

    def accepts(self, job, today):
        if self.city and not re.search(r"(?<!\w)" + re.escape(_location(self.city)) + r"(?!\w)",
                                       _location(job.get("location", ""))):
            return False
        if self.practices and not job.get("practice"):
            return False
        if self.modes and job.get("mode") not in self.modes:
            return False
        if self.no_experience:
            exp = job.get("experience", "")
            if exp not in ("0 meses reportados", "Sin experiencia", "Practicante") and not (
                not exp and (job.get("practice") or _NO_EXPERIENCE.search(_fold(job.get("title", ""))))
            ):
                return False
        if self.salary_min or self.salary_max:
            low = job.get("salaryMin")
            high = job.get("salaryMax") or low
            if job.get("currency") != "COP" or not isinstance(low, int) or low < self.salary_min:
                return False
            if self.salary_max and (not isinstance(high, int) or high > self.salary_max):
                return False
        if self.days:
            try:
                age = date.fromisoformat(today) - date.fromisoformat(job.get("published", ""))
            except (TypeError, ValueError):
                return False
            if not 0 <= age.days < self.days:
                return False
        return True


def parse(query: str, city: str = "") -> Intent:
    """Conserva el texto original para el SPE y retira solo los filtros reconocidos."""
    original = " ".join(unicodedata.normalize("NFC", query).split()).strip(" ,;:!?¿¡")
    city = " ".join(city.split())
    place = _CITIES.get(_fold(city), city)
    text = _fold(original)
    if len(text) != len(original):  # Unicode con marcas sin equivalente precompuesto.
        original = text
    keep = list(original)

    def remove(match):
        keep[match.start():match.end()] = " " * len(match[0])

    for match in _CITY.finditer(text):
        name = match["name"]
        if not match["prep"] and (name in {"bello", "soledad", "colombia", "madrid"}
                                  or text[:match.start()].endswith("de ")):
            continue
        if not city:
            place = _CITIES[name]
        remove(match)
        break

    modes = []
    for match in _MODE.finditer(text):
        if text[:match.start()].endswith(("no ", "sin ", "control ", "acceso ", "soporte ")):
            continue
        modes.append(_MODES[match.lastgroup])
        remove(match)
    beginner = _NO_EXPERIENCE.search(text)
    if beginner:
        remove(beginner)
    practice = _PRACTICE.search(text)
    leading = _INTRO.sub("", text)
    if practice and (classify(leading) or re.match(r"practicas?\b", leading)):
        remove(practice)
    else:
        practice = None

    days = low = high = 0
    age = _AGE.search(text)
    if age:
        days = int(age[1]) if age[1] else (7 if "semana" in age[0] else 1)
        remove(age)
    for m in _SALARY.finditer(text):
        # Un número solo puede ser un código de vacante o de certificación.
        if not (m["million"] or m["op"] not in (None, "de")
                or re.search(r"cop|pesos|\$|sueldo|salario|pag", m[0])):
            continue
        if (re.search(r"\b(?:usd|eur)\s*$", text[:m.start()])
                or re.match(r"\s*(?:usd|eur|dolares|euros)\b", text[m.end():])):
            continue
        if m["million"]:
            whole, _, decimals = m["million"].replace(",", ".").partition(".")
            amount = int(whole) * 1_000_000 + int(decimals.ljust(6, "0"))
        else:
            amount = int(re.sub(r"[.,]", "", m["amount"]))
        if m["op"] in ("hasta", "menos de", "menor a", "menor de", "inferior a", "<", "<="):
            high = amount - int(m["op"] in ("menos de", "menor a", "menor de", "inferior a", "<"))
        else:
            low = amount + int(m["op"] in ("mas de", "superior a", "mayor a", "mayor de", ">"))
        remove(m)
    residual = " ".join("".join(keep).split()).strip(" ,;:!?¿¡").rstrip(".")
    intro = _INTRO.match(_fold(residual) + " ")
    if intro:
        residual = residual[intro.end():]
    residual = re.sub(r"(?:^|\s)(?:en|para|con|de|y|o|desde)$", "", residual, flags=re.I)
    return Intent(residual.strip(" ,;:!?¿¡"), place, bool(practice), tuple(dict.fromkeys(modes)),
                  bool(beginner), low, high, days)
