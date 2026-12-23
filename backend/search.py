"""Preparación del índice, interpretación y relevancia de búsquedas de empleo.

Se indexa cada ficha una vez al leer su fuente. Las consultas no construyen
expresiones regulares con texto del usuario ni multiplican llamadas al SPE.
"""
from dataclasses import dataclass
from functools import lru_cache
import re

from . import intent, lexicon


@dataclass(frozen=True, slots=True)
class Document:
    title: tuple[str, ...]
    heading: frozenset[str]
    metadata: frozenset[str]
    functions: frozenset[str]
    code: str


def _positive(text):
    """Excluye funciones negadas explícitamente, sin borrar «sin experiencia»."""
    words = lexicon.tokens(text)
    return tuple(w for i, w in enumerate(words)
                 if not (w in lexicon.CONCEPTS and i and
                         (words[i-1] in {"sin", "no"} or
                          (i > 1 and words[i-2] == "no" and
                           words[i-1] in {"incluye", "requiere", "implica", "realiza"}))))


def functions(description):
    # Sin texto continuo, correos, teléfonos ni códigos de identificación.
    clean = re.sub(r"\S+@\S+|https?://\S+", " ", description[:6000])
    words = _positive(clean)
    result = {word for word in words if not word.isdigit() and len(word) <= 48}
    # Cumplir las normas de SST es una obligación transversal. Solo tratarla
    # como ocupación si la descripción indica formación o responsabilidad.
    if "sst" in result:
        roles = {"inspector", "coordinador", "profesional", "tecnologo", "tecnico",
                 "responsable", "especialista", "licencia", "auditor", "implementar",
                 "implementacion", "liderar", "administrar", "gestor", "practicante"}
        if not any(roles.intersection(words[max(0, i-3):i]) for i, w in enumerate(words) if w == "sst"):
            result.discard("sst")
    return frozenset(result)


def document(job, duties=None, code=""):
    title = _positive(job["title"])
    raw = set(lexicon.normalize(job["title"]).split()) - lexicon.CONCEPTS
    labels = ("company", "publisher", "source", "category", "education", "experience",
              "contract", "origin", "practice", "mode", "location")
    metadata = frozenset(t for k in labels if job.get(k) and job[k] != "Empresa no informada"
                         for t in lexicon.tokens(job[k]))
    for field in ("skills", "careers"):
        metadata = metadata.union(t for label in job.get(field, ()) for t in lexicon.tokens(label)
                                  if t not in lexicon.CONCEPTS)
    # Una etiqueta inferida del mismo texto no debe reintroducir menciones genéricas.
    metadata = metadata - {"sst"}
    return Document(title, frozenset((*title, *raw)), metadata,
                    duties if duties is not None else functions(job.get("description", "")), code)


def _near(a, b):
    """Una sustitución, inserción, omisión o transposición adyacente."""
    if abs(len(a) - len(b)) > 1:
        return False
    if len(a) < len(b):
        a, b = b, a
    i = next((i for i, c in enumerate(b) if c != a[i]), len(b))
    if len(a) != len(b):
        return a[i + 1:] == b[i:]
    return a[i + 1:] == b[i + 1:] or (a[i:i+2] == b[i:i+2][::-1] and a[i+2:] == b[i+2:])


@lru_cache(maxsize=1024)
def _correct(word):
    # Nunca corregir acrónimos, cifras, marcas cortas o una palabra ambigua.
    vocab = lexicon.VOCABULARY
    if word in vocab or not 6 <= len(word) <= 24 or not word.isalpha():
        return word
    candidates = [w for w in vocab if _near(word, w)]
    return candidates[0] if len(candidates) == 1 else word


_CODE = re.compile(r"(?:c[oó]digo(?: de (?:oferta|vacante))?[: ]+)?(\d{5,18}(?:-\d{1,17})?)", re.I)


@dataclass(frozen=True, slots=True)
class Query:
    filters: intent.Intent
    alternatives: tuple[tuple[str, ...], ...]
    provider: str
    interpretation: str
    code: str = ""

    def relevance(self, doc, provider_match=False):
        if self.code:
            return (1, 1) if doc.code == self.code else None
        if not self.alternatives:
            return (0, 0)
        best = None
        for terms in self.alternatives:
            score = 0
            for word in terms:
                if word in doc.heading:
                    score += 10
                elif word in doc.metadata:
                    score += 5
                elif word in doc.functions:
                    score += 2
                else:
                    break
            else:
                # El número de palabras en una alternativa no le da ventaja.
                pair = (int(doc.title == terms), score * 100 // len(terms))
                best = max(best, pair) if best else pair
        # Un prestador puede haber buscado en campos que no entregó.
        # Si conocemos las funciones, exigimos siempre una coincidencia.
        if best is None and provider_match and not doc.functions and not doc.code:
            return (0, 0)
        return best


def compile_query(text, city=""):
    filters = intent.parse(text, city)
    residual = filters.text
    code = _CODE.fullmatch(residual)
    if code:
        return Query(filters, (), code[1], filters.description(), code[1])
    alternatives = []
    for part in re.split(r"\b(?:o|u)\b|\|", residual, flags=re.I):
        normalized = lexicon.normalize(part)
        adjusted = " ".join(_correct(w) for w in normalized.split())
        terms = tuple(dict.fromkeys(lexicon.tokens(adjusted)))
        if terms and terms not in alternatives:
            alternatives.append(terms)
    phrases = [" ".join(lexicon.provider_term(w) for w in terms) for terms in alternatives]
    provider = phrases[0] if phrases else ""
    # Conservar flexiones literales («Redes») al consultar al prestador.
    literal = lexicon.normalize(residual)
    if (lexicon.normalize(provider) == literal or
            (len(alternatives) == 1 and alternatives[0] == (provider,)
             and len(residual.split()) == 1 and _correct(literal) == literal)):
        provider = residual
    summary = " o ".join(phrases)
    if summary == "SST":
        summary = "Seguridad y salud en el trabajo (SST, HSE, HSEQ y salud ocupacional)"
    elif lexicon.normalize(provider) == lexicon.normalize(text) and len(alternatives) == 1:
        summary = ""
    description = " · ".join(filter(None, (summary, filters.description())))
    return Query(filters, tuple(alternatives), provider[:100], description)
