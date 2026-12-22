"""Reconoce plazas de práctica y contratos de aprendizaje.

Se apoya en el indicador oficial del SPE, el tipo de contrato y el título. La
descripción solo cuenta cuando la oferta no exige experiencia, porque quienes
administran aprendices también mencionan estos contratos en sus funciones.
"""

import re
import unicodedata

APPRENTICESHIP = "Contrato de aprendizaje"
INTERNSHIP = "Práctica o pasantía"
KINDS = {APPRENTICESHIP, INTERNSHIP}

_APPRENTICE = re.compile(
    r"\baprendi(?:z|ces)\b|\bcontrato (?:de )?aprendizaje\b|\bcuota sena\b"
    r"|\betapa (?:lectiva|productiva)\b|\bpatrocinio educativo\b"
)
_INTERN = re.compile(
    r"\bpracticantes?\b|\bpasant(?:es?|ias?)\b|\bjudica(?:ntes?|tura)\b"
    r"|\bpracticas? (?:profesional|laboral|universitari|empresarial|academic)\w*"
    r"|\b(?:etapa|estudiantes? en) (?:de )?practicas?\b|\bintern(?:ship)?\b"
)
# Cargos que dirigen, enseñan o seleccionan aprendices.
_STAFF = re.compile(
    r"^(?:sub)?(?:jef[ea]|gerente|director\w*|coordinador\w*|lider|supervisor\w*|instructor\w*"
    r"|docente|profesor\w*|formador\w*|capacitador\w*|tutor\w*)\b"
    r"|^(?!convocatoria|vacante|oferta|plaza|contrato).+\b(?:de|para|con) (?:los )?(?:aprendices|practicantes|pasantes)\b"
)
_NEGATED = re.compile(r"\bno (?:es|aplica|ofrece\w*|se ofrece|corresponde)\b.{0,40}\b(?:aprendizaje|practicas?|pasantia)\b")
_TEXT = re.compile(r"\bcontrato (?:de )?aprendizaje\b|\bpatrocinio educativo\b|\betapa (?:lectiva|productiva)\b")


def fold(text):
    return " ".join("".join(
        c for c in unicodedata.normalize("NFKD", text.casefold()) if not unicodedata.combining(c)
    ).split())


def classify(title, *, declared=False, text=""):
    """Devuelve el tipo de plaza o una cadena vacía si es un empleo corriente.

    `declared` indica que la propia fuente la publica como práctica. `text` es
    la descripción y solo debe enviarse si la oferta no exige experiencia.
    """
    title = fold(title)
    if _STAFF.search(title):
        return ""
    if _APPRENTICE.search(title):
        return APPRENTICESHIP
    if _INTERN.search(title):
        return INTERNSHIP
    text = fold(text[:6000])
    if _TEXT.search(text) and not _NEGATED.search(text):
        return APPRENTICESHIP
    return INTERNSHIP if declared else ""
