"""Vocabulario de empleo. La consulta y las fichas usan la misma segmentación.

Se agrupan expresiones completas antes de descartar preposiciones. No se usan
raíces por prefijo: «SST» no debe coincidir con «asistente» ni «sistemas».
"""
import re
import unicodedata


_MARKS = re.compile(r"[\u0300-\u036f]")
_WORDS = re.compile(r"(?<![\w])\.net\b|[^\W_]+(?:\+\+|#)?")


def normalize(text: str) -> str:
    """Reduce acentos y puntuación, respetando C++, C# y .NET."""
    folded = _MARKS.sub("", unicodedata.normalize("NFKD", text.casefold()))
    return " ".join(_WORDS.findall(folded))


# Solo se flexionan ocupaciones conocidas. No recortar plurales arbitrarios
# evita alterar siglas, marcas y nombres técnicos como AWS y Windows.
_GENDER_O = """
abogado administrativo arquitecto biologo cajero cocinero
enfermero electrico ejecutivo farmaceutico fisico informatico ingeniero
juridico logístico mecanico medico mesero odontologo operario psicologo
quimico tecnico tecnologo veterinario domiciliario
""".split()
_GENDER_CONSONANT = """
administrador asesor auditor conductor consultor contador coordinador cuidador
desarrollador director disenador educador formador gestor inspector instructor
investigador operador orientador profesor programador promotor reclutador
soldador supervisor vendedor visitador trabajador digitador teleoperador repartidor
""".split()
_FIXED = """
analista asistente auxiliar comercial docente electricista estudiante
especialista gerente guarda independiente jefe lider profesional practicante
recepcionista residente vigilante asesoría venta compra cliente inventario montacarguista
sistema proyecto producto servicio riesgo accidente pedido factura vehiculo
red cuenta dato maquina paciente proveedor medicamento mantenimiento proceso social
""".split()


def _inflections():
    forms = {}
    for word in _GENDER_O + _GENDER_CONSONANT + _FIXED:
        word = normalize(word)
        forms[word + ("s" if word[-1] in "aeiou" else "es")] = word
    for word in _GENDER_O + _GENDER_CONSONANT:
        word = normalize(word)
        feminine = word.removesuffix("o") + "a"
        forms[feminine] = forms[feminine + "s"] = word
    forms.update({"aprendices": "aprendiz", "jefa": "jefe", "jefas": "jefe", "supervsior": "supervisor"})
    return forms


_FORMS = _inflections()

# Primera expresión: término legible para la consulta al Servicio Público.
# Las variantes se escriben completas para no confundir ámbitos distintos.
_CONCEPTS = {
    "sst": (
        "SST", "SG-SST", "SGSST", "S.S.T.", "S.G.S.S.T.", "SG S.S.T.", "S.G. SST", "SSTA",
        "HSE", "HSEQ", "H.S.E.", "H.S.E.Q.", "HSSE", "EHS", "QHSE", "SISO",
        "seguridad y salud en el trabajo", "seguridad y salud para el trabajo",
        "seguridad y salud en trabajo", "seguridad y salud para trabajo",
        "sistema de gestión de seguridad y salud en el trabajo",
        "sistema de gestión de la seguridad y salud en el trabajo",
        "seguridad y salud del trabajo", "seguridad y salud ocupacional",
        "seguridad y salud industrial", "seguridad y salud laboral",
        "seguridad y salud", "seguridad salud trabajo", "seguridad salud en el trabajo",
        "salud y seguridad en el trabajo", "salud y seguridad laboral",
        "salud ocupacional", "salud laboral", "seguridad industrial",
        "seguridad en el trabajo", "seguridad laboral", "higiene y seguridad industrial",
        "prevención de riesgos laborales", "prevención riesgos laborales", "riesgos laborales",
        "prevenir riesgos laborales", "prevenir accidentes laborales", "prevención de riesgos en el trabajo",
        "prevención de accidentes laborales", "prevención de riesgos ocupacionales",
        "occupational health and safety", "occupational safety and health",
        "occupational safety", "occupational health", "workplace safety", "health and safety",
    ),
    "atencioncliente": (
        "servicio al cliente", "atención al cliente", "atención a clientes", "atender clientes", "atendiendo clientes", "atendiendo al cliente",
        "atender al cliente", "servicio a clientes", "soporte al cliente", "atención al usuario",
        "customer service", "customer support", "customer care",
    ),
    "callcenter": ("call center", "contact center", "callcenter", "teleoperador", "teleoperadora",
                   "atención telefónica", "atender llamadas"),
    "ventas": ("ventas", "vendedor", "vender", "vendiendo", "vender productos", "sales", "asesor comercial",
               "representante comercial", "asesor de ventas"),
    "rrhh": ("recursos humanos", "RRHH", "RR.HH.", "gestión humana", "talento humano", "human resources"),
    "seleccion": ("selección de personal", "reclutamiento", "reclutador", "reclutar personal",
                  "seleccionar personal", "recruiter", "recruitment", "talent acquisition"),
    "nomina": ("nómina", "payroll", "liquidar nómina", "liquidando nómina", "liquidación de nómina", "manejar nómina",
               "manejar la nómina", "manejo de nómina", "gestión de nómina"),
    "abogado": ("abogado", "lawyer", "attorney"),
    "contabilidad": ("contabilidad", "contable", "contador", "contaduría", "accounting", "accountant",
                     "llevar la contabilidad", "llevar contabilidad"),
    "facturacion": ("facturación", "facturar", "emitir facturas", "billing"),
    "cobranza": ("cobranza", "cobranzas", "recuperación de cartera", "cobro de cartera"),
    "archivo": ("archivo", "gestión documental", "archivar documentos", "manejo de archivo"),
    "digitacion": ("digitación", "digitador", "digitadora", "digitar", "ingreso de datos", "data entry"),
    "aseo": ("aseo", "limpieza", "limpiar", "servicios generales", "hacer aseo", "cleaning"),
    "vigilancia": ("vigilancia", "vigilante", "guarda de seguridad", "guardia de seguridad",
                   "seguridad privada", "security guard"),
    "docente": ("docente", "profesor", "teacher", "enseñar", "dar clases", "dictar clases"),
    "enfermeria": ("enfermería", "enfermero", "nurse", "nursing", "cuidar pacientes", "cuidado de pacientes"),
    "medico": ("médico", "medicina", "physician", "medical doctor"),
    "cocina": ("cocina", "cocinero", "cocinar", "chef", "preparar alimentos"),
    "mesero": ("mesero", "atender mesas", "servicio a la mesa", "waiter", "waitress"),
    "conductor": ("conductor", "conducir", "conducción", "chofer", "driver", "manejar vehículos"),
    "logistica": ("logística", "logistics"),
    "bodega": ("bodega", "almacén", "almacenista", "warehouse"),
    "inventario": ("inventario", "manejo de inventarios", "control de inventarios", "gestión de inventarios"),
    "compras": ("compras", "procurement", "purchasing"),
    "reparto": ("reparto", "repartidor", "domiciliario", "entregar pedidos", "repartir pedidos",
                "hacer domicilios", "delivery driver"),
    "montacargas": ("montacargas", "montacarguista", "manejar montacargas", "operar montacargas",
                    "operador de montacargas", "manejo de montacargas", "forklift operator"),
    "trabajosocial": ("trabajo social", "trabajador social", "social worker", "social work"),
    "soldadura": ("soldadura", "soldador", "soldar", "welder"),
    "produccion": ("producción", "production", "manufactura", "manufacturing"),
    "mercadeo": ("mercadeo", "marketing", "mercadotecnia"),
    "redessociales": ("redes sociales", "social media", "community manager", "manejar redes sociales"),
    "diseno": ("diseño", "diseñador", "diseñar", "design", "designer"),
    "desarrollador": ("desarrollador", "programador", "developer", "programmer", "programar",
                      "desarrollar software", "desarrollo de software", "software engineer",
                      "desarrollador de software", "software developer", "ingeniero de software"),
    "analista": ("analista", "analyst"),
    "datos": ("datos", "data"),
    "ingeniero": ("ingeniero", "engineer"),
    "soportetecnico": ("soporte técnico", "mesa de ayuda", "help desk", "helpdesk", "technical support"),
    "ciberseguridad": ("ciberseguridad", "seguridad informática", "cybersecurity", "cyber security"),
    "ia": ("inteligencia artificial", "IA", "AI", "artificial intelligence"),
    "frontend": ("frontend", "front end"),
    "backend": ("backend", "back end"),
    "fullstack": ("full stack", "fullstack"),
    "auxiliar": ("auxiliar", "asistente", "assistant"),
    "administrativo": ("administrativo", "administrative"),
    "coordinador": ("coordinador", "coordinator"),
    "gerente": ("gerente", "manager"),
    "lider": ("líder", "leader", "lead"),
    "junior": ("junior", "jr"),
    "senior": ("senior", "sr"),
}


def _index():
    index = {}
    for concept, expressions in _CONCEPTS.items():
        for phrase in expressions:
            words = tuple(_FORMS.get(w, w) for w in normalize(phrase).split())
            index.setdefault(words[0], {})[words] = concept
    return {first: sorted(aliases.items(), key=lambda p: -len(p[0])) for first, aliases in index.items()}


CONCEPTS = frozenset(_CONCEPTS)
_INDEX = _index()
VOCABULARY = frozenset(
    set(_FORMS) | set(_FORMS.values()) |
    {word for aliases in _CONCEPTS.values() for alias in aliases for word in normalize(alias).split()}
)
_STOP = frozenset("""
a al ante como con de del el ella en entre es esta este la las lo los mi mis o para por que un una
unas unos y e me se su sus soy tengo muy donde puedo pueda puedas hay necesito quiero quisiera gustaria estoy interesada
interesado busco buscamos buscar buscando oferta ofertas vacante vacantes empleo empleos cargo cargos
puesto puestos oportunidad oportunidades trabajar desempenarme laborar the of for and in as to looking
""".split())


def tokens(text: str) -> tuple[str, ...]:
    """Canoniza sin construir patrones de usuario ni combinaciones de variantes."""
    words = tuple(_FORMS.get(w, w) for w in normalize(text).split())
    result = []
    i = 0
    while i < len(words):
        word = words[i]
        for phrase, concept in _INDEX.get(word, ()):
            if words[i:i + len(phrase)] == phrase:
                result.append(concept)
                i += len(phrase)
                break
        else:
            if word not in _STOP:
                result.append(word)
            i += 1
    if len(result) > 1 and result[0] == "trabajo":
        result.pop(0)
    return tuple(result)


def provider_term(token: str) -> str:
    """Expresión para el proveedor; nunca incluye operadores de búsqueda."""
    return _CONCEPTS[token][0] if token in _CONCEPTS else token
