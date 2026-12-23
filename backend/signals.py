"""Señales de cada oferta para ordenar «Ofertas para mí».

Lee el texto original y conserva solo etiquetas: carreras que pide, habilidades
que menciona y etapas de formación que acepta. Las etiquetas deben coincidir con
las de lib/match.dart. Una prueba compara ambas listas.
"""

import re
import unicodedata

# Cada término se busca al inicio de palabra. Terminar en espacio exige la palabra completa.
CAREERS = {
    "Ingeniería Mecatrónica": ("mecatronic",),
    "Ingeniería Electrónica": ("ingenieria electronica", "ingeniero electronico", "ingeniera electronica", "* electronica ", "* electronico "),
    "Ingeniería Eléctrica": ("ingenieria electrica", "ingeniero electric", "ingeniera electric", "* electrica ", "* electricista "),
    "Ingeniería Electromecánica": ("electromecanic",),
    "Ingeniería Mecánica": ("ingenieria mecanica", "ingeniero mecanic", "ingeniera mecanic", "* mecanica "),
    "Automatización": ("automatizacion industrial", "ingenieria en automatizacion", "ingeniero de automatizacion", "ingenieria de control", "instrumentacion y control"),
    "Ingeniería de Sistemas": ("ingenieria de sistemas", "ingeniero de sistemas", "ingeniera de sistemas", "ingenieria en sistemas", "ingenieria informatica", "ingenieria de software", "desarrollo de software", "computer science", "software engineer"),
    "Ingeniería Industrial": ("ingenieria industrial", "ingeniero industrial", "ingeniera industrial", "* industrial afines ", "industrial engineer"),
    "Ingeniería Civil": ("ingenieria civil", "ingeniero civil", "ingeniera civil", "ingeniero residente", "* civil "),
    "Ingeniería Química": ("ingenieria quimica", "ingeniero quimic", "ingeniera quimic", "* quimica "),
    "Ingeniería Ambiental": ("ingenieria ambiental", "ingeniero ambiental", "ingeniera ambiental", "* ambiental "),
    "Ingeniería de Petróleos": ("ingenieria de petroleos", "ingeniero de petroleos", "* petroleos "),
    "Ingeniería Biomédica": ("biomedic",),
    "Ingeniería de Telecomunicaciones": ("ingenieria de telecomunicaciones", "ingeniero de telecomunicaciones", "* telecomunicaciones "),
    "Arquitectura": ("arquitectura ", "arquitecto ", "arquitecta "),
    "Administración de Empresas": ("administracion de empresas", "administrador de empresas", "administradora de empresas", "carreras administrativas", "business administration"),
    "Contaduría": ("contaduria", "contador public", "contadora public", "contador ", "contadora "),
    "Economía y Finanzas": ("economia ", "economista ", "finanzas ", "ingenieria financiera"),
    "Negocios Internacionales": ("negocios internacionales", "comercio exterior", "comercio internacional"),
    "Mercadeo": ("mercadeo ", "marketing "),
    "Comunicación Social": ("comunicacion social", "comunicador", "periodis"),
    "Publicidad": ("publicidad ", "publicista "),
    "Diseño Gráfico": ("diseno grafico", "disenador grafic", "disenadora grafic", "graphic design"),
    "Diseño Industrial": ("diseno industrial", "disenador industrial"),
    "Derecho": ("derecho ", "abogad"),
    "Psicología": ("psicologia ", "psicolog"),
    "Trabajo Social": ("trabajo social", "trabajador social", "trabajadora social"),
    "Medicina": ("medicina ", "medico general", "medica general"),
    "Enfermería": ("enfermeria ", "enfermer"),
    "Bacteriología": ("bacteriolog",),
    "Fisioterapia": ("fisioterap",),
    "Seguridad y Salud en el Trabajo": ("seguridad y salud en el trabajo", "salud ocupacional", "sst ", "hseq", "hse "),
    "Licenciatura y Docencia": ("licenciatura", "licenciad", "docente "),
    "Gastronomía y Hotelería": ("gastronomia", "hoteleria", "cocina "),
    "Tecnología en Logística": ("logistica ",),
}

SKILLS = {
    "PLC": ("plc ", "plcs ", "controladores logicos", "controlador logico", "tia portal", "siemens s7", "allen bradley", "rslogix"),
    "SCADA": ("scada", "wincc", "ignition "),
    "HMI": ("hmi ", "hmis "),
    "Control PID": ("pid ", "control de procesos", "lazos de control", "teoria de control", "sistemas de control"),
    "Instrumentación": ("instrumentacion industrial", "instrumentacion y control", "instrumentista ", "calibracion"),
    "Automatización": ("automatizacion", "automation "),
    "Robótica": ("robotic", "robot "),
    "CNC": ("cnc ", "mecanizado"),
    "Comunicaciones industriales": ("modbus", "profinet", "profibus", "ethernet ip", "opc ua", "redes industriales", "comunicaciones industriales", "protocolos industriales"),
    "Variadores y motores": ("variadores", "variador de", "motores electricos", "servomotor"),
    "Electrónica": ("electronica de potencia", "tarjetas electronicas", "circuitos electronicos", "microcontrolador", "arduino", "sistemas embebidos", "embedded "),
    "Sistemas eléctricos": ("tableros electricos", "tablero electrico", "instalaciones electricas", "retie", "media tension", "baja tension", "sistemas electricos"),
    "Energía solar": ("fotovoltaic", "energia solar", "energias renovables", "paneles solares"),
    "Mantenimiento": ("mantenimiento preventivo", "mantenimiento correctivo", "mantenimiento industrial", "mantenimiento de equipos", "mantenimiento de maquinaria", "mantenimiento mecanico", "mantenimiento electric"),
    "Neumática e hidráulica": ("neumatic", "hidraulic"),
    "HVAC": ("hvac", "aire acondicionado", "refrigeracion"),
    "AutoCAD": ("autocad", "auto cad"),
    "SolidWorks": ("solidworks", "solid works", "solid edge"),
    "Revit y BIM": ("revit", "bim "),
    "Modelado 3D": ("modelado 3d", "diseno mecanico", "cad ", "inventor "),
    "Python": ("python",),
    "Java": ("java ", "spring boot"),
    "JavaScript": ("javascript", "typescript", "node js", "nodejs", "react ", "angular", "vue "),
    "C y C++": ("cplusplus", "lenguaje c "),
    "C#": ("csharp", "dotnet"),
    "PHP": ("php ", "laravel"),
    "SQL": ("sql", "mysql", "postgres"),
    "Bases de datos": ("bases de datos", "base de datos", "sql", "mysql", "postgres", "mongodb", "database"),
    "Desarrollo web": ("desarrollo web", "desarrollador web", "full stack", "fullstack", "frontend", "front end", "backend", "back end", "web developer"),
    "Apps móviles": ("flutter", "aplicaciones moviles", "apps moviles", "android ", "react native", "kotlin", "mobile app"),
    "Machine learning": ("machine learning", "aprendizaje automatico", "scikit", "modelos predictivos"),
    "Deep learning": ("deep learning", "redes neuronales", "tensorflow", "pytorch", "vision artificial", "computer vision"),
    "Inteligencia artificial": ("inteligencia artificial", "ia ", "llm", "chatgpt", "artificial intelligence", "generative ai", "ai tools", "ai agents"),
    "Análisis de datos": ("analisis de datos", "analista de datos", "data analy", "ciencia de datos", "data scien", "analitica de datos"),
    "Power BI": ("power bi", "powerbi", "tableau", "looker"),
    "Nube": ("aws ", "azure", "google cloud", "gcp "),
    "Git": ("git ", "github", "gitlab"),
    "RPA": ("rpa ", "power automate", "uipath", "automation anywhere", "n8n", "zapier"),
    "MATLAB": ("matlab", "simulink", "labview"),
    "Redes": ("redes lan", "cableado estructurado", "cisco", "ccna", "redes de datos"),
    "Soporte técnico": ("soporte tecnico", "mesa de ayuda", "help desk", "helpdesk", "technical support"),
    "Pruebas de software": ("pruebas de software", "pruebas funcionales", "qa ", "selenium", "test cases"),
    "IoT": ("iot ", "internet de las cosas"),
    "Excel": ("excel ",),
    "SAP": ("sap ",),
    "Contabilidad": ("contabilidad", "contable", "accounting", "bookkeep"),
    "Facturación": ("facturacion", "facturas", "billing", "invoic"),
    "Cartera": ("cartera ", "cobranza"),
    "Nómina": ("nomina ", "payroll"),
    "Gestión documental": ("gestion documental", "archivo ", "radicacion", "data entry", "digitacion"),
    "Compras": ("compras ", "proveedores ", "procurement", "purchasing"),
    "Presupuestos": ("presupuest", "budget"),
    "Tesorería": ("tesoreria", "conciliaciones bancarias"),
    "Asistencia administrativa": ("auxiliar administrativ", "asistente administrativ", "administrative assistant", "virtual assistant", "executive assistant", "labores administrativas", "procesos administrativos", "secretari", "back office"),
    "Atención al cliente": ("atencion al cliente", "servicio al cliente", "customer service", "customer support", "atencion al usuario"),
    "Ventas": ("ventas ", "comercial ", "sales "),
    "CRM": ("crm ", "salesforce", "hubspot"),
    "Call center": ("call center", "contact center", "bpo "),
    "Inventarios": ("inventario",),
    "Logística": ("logistic",),
    "Despachos": ("despacho", "alistamiento", "picking"),
    "Comercio exterior": ("comercio exterior", "importaciones", "exportaciones", "aduan"),
    "Conducción": ("licencia de conduccion", "licencia c2", "licencia c1", "conductor "),
    "Selección de personal": ("seleccion de personal", "reclutamiento", "recruit"),
    "SST": ("sst ", "sg sst", "salud ocupacional", "hseq"),
    "Capacitación": ("capacitacion", "formacion de personal"),
    "Redes sociales": ("redes sociales", "community manager", "social media"),
    "Marketing digital": ("marketing digital", "digital marketing", "google ads", "meta ads", "pauta digital"),
    "Diseño gráfico": ("diseno grafico", "photoshop", "illustrator", "canva", "graphic design"),
    "Edición de video": ("edicion de video", "premiere", "after effects", "video edit"),
    "SEO": ("seo ",),
    "Redacción": ("redaccion", "copywrit"),
    "Enfermería": ("auxiliar de enfermeria", "cuidado de pacientes", "administracion de medicamentos"),
    "Farmacia": ("farmac", "dispensacion"),
    "Laboratorio": ("laboratorio ",),
    "Inglés": ("ingles ", "english ", "bilingue"),
    "Gestión de proyectos": ("gestion de proyectos", "project management", "scrum", "metodologias agiles", "project coordinat"),
    "Calidad": ("control de calidad", "iso 9001", "aseguramiento de calidad"),
    "Producción": ("planta de produccion", "linea de produccion", "produccion industrial", "lean manufacturing"),
    "Obra civil": ("obra civil", "supervision de obra", "interventoria"),
    "Cocina": ("cocina ", "cociner"),
    "Docencia": ("docente ", "docencia", "pedagog"),
}

RECENT, ENDING, FINISHING, GRADUATE_STUDENT, NO_EXPERIENCE = (
    "Recién graduados", "Últimos semestres", "En proceso de grado", "Estudiantes de posgrado", "Sin experiencia")
STAGES = {
    RECENT: ("recien egresad", "recien graduad", "recien titulad", "primer empleo", "recent graduate", "new grad"),
    ENDING: ("ultimos semestres", "ultimo semestre", "ultimo ano de carrera", "semestres finales"),
    FINISHING: ("candidato a grado", "candidata a grado", "candidatos a grado", "proximo a grad", "proxima a grad", "proximos a grad",
                "proceso de grado", "proceso de grad", "materias terminadas", "materias culminadas", "terminacion de materias",
                "terminado materias", "culminado materias", "culminacion de materias", "culminacion de pensum", "terminacion academica",
                "pensum culminado", "pensum terminado", "egresado no graduado", "egresados no graduados", "pendiente de grado"),
    GRADUATE_STUDENT: ("estudiante de posgrado", "estudiantes de posgrado", "estudiante de especializacion",
                       "estudiantes de especializacion", "estudiante de maestria", "graduate student"),
    NO_EXPERIENCE: ("sin experiencia", "con o sin experiencia", "no requiere experiencia", "no se requiere experiencia", "no experience"),
}

# "electronica" a secas también aparece en estas expresiones.
_AMBIGUOUS = re.compile(r"\b(?:facturacion|nomina|firma|historia|factura|correo|medios?|comercio|pago|transferencia)s? electronic[ao]s?\b")
_SPELLINGS = (("c++", " cplusplus "), ("c#", " csharp "), (".net", " dotnet "))
_WORDS = re.compile(r"[^a-z0-9]+")


def _plain(text):
    text = unicodedata.normalize("NFKD", text[:8000].lower()).encode("ascii", "ignore").decode()
    for old, new in _SPELLINGS:
        text = text.replace(old, new)
    return _AMBIGUOUS.sub(" ", " " + _WORDS.sub(" ", text) + " ")


def _find(groups, text, engineering=False):
    found = []
    for label, terms in groups.items():
        for term in terms:
            if term[0] == "*":
                # Listas como «ingeniería mecánica, eléctrica o electrónica».
                if not engineering:
                    continue
                term = term[2:]
            if " " + term in text:
                found.append(label)
                break
    return found


# Condiciones que descartan a muchas personas y que los portales dejan solo en el texto.
CARD, TECHNICIAN, VEHICLE, HEIGHTS, FIRST_CONTRACT, CAMPUS = (
    "Tarjeta profesional", "Matrícula CONTE o CONALTEL", "Vehículo o moto propia", "Curso de alturas",
    "Sin contrato de aprendizaje previo", "Bolsa de empleo de una universidad",
)
REQUIREMENTS = {
    CARD: re.compile(r" (?:tarjeta|matricula) profesional(?! (?:\w+ ){0,3}(?:conte|conaltel)\b)"),
    TECHNICIAN: re.compile(r" (?:conte|conaltel) "),
    VEHICLE: re.compile(r" (?:vehiculo|moto|motocicleta|carro) propi[oa] | (?:tener|contar con|poseer) (?:moto|vehiculo) "),
    HEIGHTS: re.compile(r" (?:curso|certificad\w*|trabajo)(?: \w+){0,4} (?:en )?alturas "),
    FIRST_CONTRACT: re.compile(r" no haber (?:tenido|firmado|realizado)(?: \w+){0,3} contratos? de aprendizaje "),
    CAMPUS: re.compile(r"(?!)"),
}
_OPTIONAL = re.compile(r" (?:deseable|preferible\w*|ideal(?:mente)?|opcional|valora\w*|plus|no (?:requiere|necesita|exige|es necesari[oa]))"
                       r"(?: \w+){0,5}$")

_NUMBERS = {"un": 1, "uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "ocho": 8,
            "diez": 10, "doce": 12, "dieciocho": 18, "veinticuatro": 24, "one": 1, "two": 2, "three": 3,
            "four": 4, "five": 5}
_AMOUNT = (r"(?P<n>\d{1,2}|" + "|".join(sorted(_NUMBERS, key=len, reverse=True)) + r")"
           r"(?: (?:\d{1,2}|(?:a|y|o|to) \d{1,2}(?: \d)?))? (?P<unit>anos?|mes(?:es)?|years?|months?)")
_EXPERIENCE = (
    re.compile(r" " + _AMOUNT + r"(?: \w+){0,3} (?:experiencia|experience) "),
    re.compile(r" experiencia(?: (?:general|especifica|laboral|profesional|relacionada|comprobable|certificada|certificable"
               r"|requerida|minima|minimo|de|al|menos|entre|en|el|cargo|desde))* " + _AMOUNT + " "),
)
# «Formación y experiencia: técnico electrónico. 2 años en mantenimiento». Solo vale si «experiencia» está cerca.
_NEARBY = re.compile(r"(?<! sin) (?:experiencia|experience)(?: \w+){0,18}? " + _AMOUNT
                     + r" (?:(?:en|in) (?!el mercado|el pais|la industria|colombia|the market)|(?:como|as|realizando|desempenando\w*|trabajando|ejerciendo) )")
_DURATION = re.compile(r" (?:contrato|contract|duracion|ultimos|vigencia|garantia|edad|plazo|durante)(?: \w+){0,4}$")
# «Empresa con 20 años de experiencia» habla del empleador.
_EMPLOYER = re.compile(r"(?<! administracion de) (?:empresas?|compania|organizacion|trayectoria|contamos|somos|tenemos|lider|grupo|we|company)(?: \w+){0,6}$")


def experience(text):
    """Meses mínimos que pide el texto, o None si no lo dice con claridad."""
    plain = _plain(text)
    found = []
    for pattern in _EXPERIENCE:
        for match in pattern.finditer(plain):
            before = plain[:match.start()]
            if _EMPLOYER.search(before) or _OPTIONAL.search(before) or before.endswith((" menos de", " hasta")):
                continue
            number = match["n"]
            amount = int(number) if number.isdigit() else _NUMBERS[number]
            months = amount * (12 if match["unit"][0] in "ay" else 1)
            if months <= 120:
                found.append(months)
    for match in () if found else _NEARBY.finditer(plain):
        before = plain[:match.start("n") - 1]
        if not any(rule.search(before) for rule in (_EMPLOYER, _OPTIONAL, _DURATION)):
            amount = int(match["n"]) if match["n"].isdigit() else _NUMBERS[match["n"]]
            months = amount * (12 if match["unit"][0] in "ay" else 1)
            if months <= 120:
                found.append(months)
    return min(found) if found else None


def requirements(plain):
    return [label for label, pattern in REQUIREMENTS.items()
            if any(not _OPTIONAL.search(plain[:m.start()]) for m in pattern.finditer(plain))]


def read(title, text=""):
    """Devuelve solo las señales presentes, para no alargar el catálogo."""
    plain = _plain(f"{title} . {text}")
    result = {
        "careers": _find(CAREERS, plain, " ingenier" in plain or " engineer" in plain),
        "skills": _find(SKILLS, plain),
        "accepts": _find(STAGES, plain),
        "requires": requirements(plain),
    }
    return {key: labels for key, labels in result.items() if labels}


def valid(value):
    """Filtra señales de un conector a las etiquetas conocidas."""
    known = {"careers": CAREERS, "skills": SKILLS, "accepts": STAGES, "requires": REQUIREMENTS}
    if not isinstance(value, dict):
        return {}
    return {key: [x for x in value[key] if x in labels] for key, labels in known.items()
            if isinstance(value.get(key), list) and any(x in labels for x in value[key])}
