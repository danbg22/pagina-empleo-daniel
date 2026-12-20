"""Importa exportaciones de vacantes de socios autorizados, fuera de Git."""

import json
import os
from pathlib import Path
import re
import time

from . import colombia

LINKEDIN = "LinkedIn"
_FILES = {
    LINKEDIN: "CAMELLO_LINKEDIN_FEED",
    "Computrabajo": "CAMELLO_COMPUTRABAJO_FEED",
    "Magneto": "CAMELLO_MAGNETO_FEED",
    "elempleo.com": "CAMELLO_ELEMPLEO_FEED",
}
APPLY_HOSTS = {"www.linkedin.com"}
_MAX_BYTES = 10 * 1024 * 1024


def valid_link(source, url):
    if source == LINKEDIN:
        return bool(isinstance(url, str) and re.fullmatch(
            r"https://www\.linkedin\.com/jobs/view/(?:[A-Za-z0-9-]+-)?[0-9]{1,20}", url))
    return colombia._apply_url(url) == (source, url)


def read(source):
    path = Path(os.environ[_FILES[source]]).expanduser().resolve()
    root = Path(__file__).resolve().parents[2]
    if path.is_relative_to(root):
        raise ValueError("La exportación debe estar fuera del repositorio")
    with path.open("rb") as file:
        # Un exportador autorizado debe reemplazar el archivo periódicamente.
        if not 0 <= time.time() - os.fstat(file.fileno()).st_mtime < 900:
            raise ValueError("Exportación desactualizada")
        raw = file.read(_MAX_BYTES + 1)
    if len(raw) > _MAX_BYTES:
        raise ValueError("Exportación demasiado grande")
    data = json.loads(raw)
    if not isinstance(data, list):
        raise ValueError("Exportación sin lista de vacantes")
    result = []
    for row in data:
        if not isinstance(row, dict) or row.get("country") != "CO":
            continue
        if not valid_link(source, row.get("url")):
            continue
        result.append({**row, "publisher": source})
    return result


def configured_sources():
    return {source: (lambda _fetch, name=source: read(name))
            for source, variable in _FILES.items() if os.getenv(variable)}
