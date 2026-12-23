# empleo_colombia

Buscador de empleo para Colombia.

## Desarrollo local en Windows

Se requiere Python 3.10 o posterior y Flutter 3.47.7 (revisión de `.metadata`). Si Python está en el PATH, puedes preparar un entorno local con `python -m venv .venv`.

En Antigravity, abre la carpeta del repositorio y ejecuta la tarea **Camello · Compilar y ejecutar** (`Ctrl+Shift+B`). También puedes ejecutarla desde PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tool/run.ps1
```

El script usa `.venv\Scripts\python.exe` si existe. Busca Flutter en `CAMELLO_FLUTTER` (ruta a `flutter.bat`), en `%USERPROFILE%\.cache\camello\flutter-3.47.7\bin` o en la instalación habitual de Flutter.

Abre http://127.0.0.1:8090/ y mantén la tarea en ejecución. Para volver a compilar, detén la tarea anterior y ejecútala otra vez.

Sin configuración de Firebase o Firestore, los perfiles se guardan mediante SQLite en `~/.config/camello`, fuera del repositorio. Consulta [la guía de Firebase](docs/firebase.md) para activar la autenticación remota.

## Desarrollo en Codex Cloud

Selecciona el repositorio `ivanbolano19/pagina-empleo` (rama `main`) al crear tu entorno privado de Codex Cloud. En el entorno Linux, utiliza el siguiente script de instalación y verificación:

```bash
bash tool/setup-cloud.sh
```

El script instala el Flutter fijado por el proyecto, resuelve las dependencias, ejecuta las pruebas del backend y de Flutter y compila la aplicación web. Necesita acceso a GitHub, a `storage.googleapis.com` y a `pub.dev`. Si falta alguna utilidad del sistema, instala las dependencias Linux enumeradas en `.devcontainer/Dockerfile`.

Para ejecutar la aplicación dentro del computador del entorno:

```bash
bash tool/run.sh --background
```

Abre `http://127.0.0.1:8090/` desde el navegador del entorno. Las consultas reales necesitan acceso HTTPS a los dominios declarados en `HOSTS` de `backend/providers/`. La configuración privada de Firebase y los archivos de exportación de socios deben suministrarse mediante las opciones privadas del entorno, fuera de Git. El modo local funciona sin Firebase.

Este entorno sirve para desarrollar y probar Camello. Para mantener un catálogo disponible permanentemente en internet se requiere alojar la aplicación como servicio.

## Prácticas y contratos de aprendizaje

El filtro **Prácticas** reúne las plazas que el Servicio Público de Empleo declara como práctica (`PLAZA_PRACTICA`) y las que se reconocen por su título o descripción (`backend/practices.py`). El barrido periódico consulta además «contrato de aprendizaje», «etapa productiva», «practicante» y «pasante». Con el filtro activo, `/api/jobs?practices=1` busca prácticas por cargo y ciudad. Estas ofertas se conservan hasta 60 días desde su publicación mientras sigan vigentes en la fuente. Las demás se muestran durante 30 días.

Se puede buscar sin cuenta. Para guardar una oferta se requiere una sesión activa. El servidor guarda en el perfil los identificadores de las ofertas marcadas y la profesión opcional. El navegador conserva una copia de las fichas, el seguimiento, las búsquedas guardadas y el historial de las últimas 100 ofertas vistas. Al abrir el perfil desde otro navegador se recuperan las fichas que vuelven a aparecer en el catálogo.

**Ofertas para mí** ordena las ofertas vigentes por coincidencias con la profesión y las últimas 12 búsquedas explícitas del navegador. Los términos más frecuentes y recientes tienen mayor peso. La ciudad ayuda a ordenar las coincidencias. Sin preferencias se muestra el catálogo general.

Con **Personalizar con mi perfil** se indican carrera, situación (estudiante, materias terminadas, graduado o posgrado), experiencia, ciudad y habilidades. Las ofertas se ordenan entonces por afinidad y cada ficha explica por qué aparece y qué conviene confirmar. Las preferencias se guardan solo en el navegador. El servidor lee el texto original de cada oferta y conserva únicamente etiquetas (`backend/signals.py`). El puntaje se calcula en el navegador con reglas fijas (`lib/match.dart`), sin servicios de IA. Para añadir una carrera o habilidad hay que incluirla en ambos archivos.

Cuando el portal informa 0 meses o deja el campo vacío, la experiencia se toma de la descripción si esta la indica con claridad. También se etiquetan la tarjeta profesional, la matrícula CONTE o CONALTEL, el vehículo propio, el curso de alturas y las bolsas de empleo universitarias. Son lecturas automáticas y pueden fallar. Las fichas propias del SPE entregan los meses de experiencia multiplicados por doce, y el conector los corrige.

Camello no abre las publicaciones de los portales, así que no puede saber si una oferta cerró antes de su fecha. Al volver del portal, la ficha permite marcarla como cerrada u ocultarla. Las ocultas se recuperan desde **Historial**. Si el servidor no responde al guardar, la oferta queda en el navegador y se sincroniza en la siguiente entrada.

## Búsqueda en lenguaje natural

El buscador admite hasta 200 caracteres. Prueba «seguridad y salud para el trabajo», «quiero atender clientes desde casa», «auxiliar de bodega sin experiencia» o «ventas en Bogotá desde $2.000.000». El campo de ciudad tiene prioridad sobre una ciudad incluida en la frase. Solo se aplican restricciones de salario, antigüedad o modalidad cuando se reconocen y hay datos que las acreditan.

La interpretación usa reglas locales. `backend/intent.py` separa los filtros, `backend/lexicon.py` reúne expresiones equivalentes y `backend/search.py` ordena por coincidencia en cargo, campos estructurados y funciones. El índice privado del SPE conserva solo conceptos conocidos de la descripción. Las alternativas separadas con «o» se comparan contra el catálogo completo de Camello. Se consulta la primera en el SPE para limitar las solicitudes externas. Las frases desconocidas pueden requerir una reformulación.

## Barrido nacional y empresas del exterior

- **Barrido por departamentos:** cada 45 minutos recorre los 34 territorios del Servicio Público de Empleo, hasta tres consultas a la vez (`_wide` en `backend/providers/colombia.py`). El primero tarda unos minutos.
- **Carteleras de empresas del exterior con puestos en Colombia:** Greenhouse, Ashby, SmartRecruiters y Lever. Para añadir una empresa, agrega su identificador en `backend/providers/portales.py` o `corporate.py` y su origen en `US_COMPANIES` o `FOREIGN_COMPANIES` (`backend/catalog.py`).
- **Empleo remoto:** Himalayas (cada seis horas) y Jobicy (cada hora). Sus condiciones exigen citar la fuente, conservar el enlace original y no reenviar las ofertas a otros agregadores.

Cuando cambia la consulta, el navegador anticipa coincidencias del catálogo de los últimos cinco minutos. La respuesta del servidor sustituye esa vista previa. Si falla la búsqueda externa, se siguen mostrando las coincidencias del catálogo vigente y un aviso. Se descartan fichas anónimas que solo indican el cargo, sin ubicación concreta, condiciones, requisitos ni descripción útil.

La lista viaja sin descripciones cuando hay más de 500 ofertas. El navegador las pide al abrir cada una y solo vuelve a descargar el catálogo si cambió.

## Catálogo de empleo

El backend incorpora hasta cuatro páginas nacionales y cuatro de cada prestador seleccionado (Computrabajo, Magneto y elempleo.com) mediante el Servicio Público de Empleo. También consulta carteleras de SmartRecruiters, Greenhouse y Lever. El ciclo principal busca novedades cada cinco minutos. Las carteleras de SmartRecruiters, Greenhouse, Lever y Ashby se consultan cada 15 minutos. El navegador consulta el catálogo cada 30 segundos mientras se visualiza la primera página.

También consulta directamente las páginas oficiales de Cerrejón, Teleperformance y Rappi, y las carteleras públicas de Nu Colombia, Addi, SugarAI, Sokin y Pebl mediante Ashby. Estas convocatorias se mantienen mientras sigan publicadas y, si anuncian un plazo, hasta su vencimiento. Cuando el empleador no informa la fecha de publicación se muestran como activas sin fecha. Los filtros de fecha siguen permitiendo buscar solamente ofertas recientes.

### LinkedIn y buscadores con clave

LinkedIn no ofrece una API para consultar vacantes y sus condiciones prohíben extraerlas con programas. Camello no abre LinkedIn. Ofrece tres caminos:

- **Buscar en LinkedIn**, en «Ofertas para mí», abre la búsqueda con cargo, ciudad y nivel de las preferencias.
- **Trae una oferta a Camello** guarda una ficha a partir de su enlace. Los datos los escribe la persona.
- **Google Empleos** (JSearch) devuelve parte de las ofertas que LinkedIn publica en Google. Requiere una clave. **Jooble** es otro buscador con clave gratuita.

Las claves son opcionales y van en variables de entorno, nunca en Git:

| Variable | Para qué sirve |
| --- | --- |
| `CAMELLO_JSEARCH_KEY` | Clave de [JSearch](https://www.openwebninja.com/api/jsearch). El plan gratuito tiene 200 consultas al mes. |
| `CAMELLO_JOOBLE_KEY` | Clave de [Jooble](https://jooble.org/api/about). |
| `CAMELLO_JSEARCH_LIMIT`, `CAMELLO_JOOBLE_LIMIT` | Consultas por mes. Por defecto 185 y 60. |
| `CAMELLO_JSEARCH_QUERIES`, `CAMELLO_JOOBLE_QUERIES` | Búsquedas que se rotan, separadas por punto y coma. |

En Codespaces se crean en GitHub → Settings → Codespaces → Secrets, con acceso a este repositorio. Después hay que reiniciar el codespace. `python3 -m backend.providers.keyed` hace una prueba y dice cuántas ofertas son de LinkedIn. El cupo se reparte durante el mes y se conserva al reiniciar en `~/.config/camello/buscadores.json`. Antes de publicar Camello, revisa las condiciones de cada servicio y de los portales de origen.

### Avisos

La campana revisa el catálogo mientras Camello está abierto, cada hora por defecto. Solo avisa de ofertas nuevas que cumplen las preferencias: descarta las que piden más experiencia, matrícula CONTE, cargos de jefatura para quien empieza, bolsas universitarias y publicaciones de más de siete días. No envía correos. La configuración y la bandeja se guardan en el navegador (`lib/alerts.dart`).

Para incorporar vacantes directamente desde un proveedor con autorización de redistribución, configura una exportación JSON privada mediante `CAMELLO_LINKEDIN_FEED`, `CAMELLO_COMPUTRABAJO_FEED`, `CAMELLO_MAGNETO_FEED` o `CAMELLO_ELEMPLEO_FEED`. Cada variable apunta a un archivo fuera del repositorio, que debe reemplazarse por el proveedor al actualizarse. El servidor admite exportaciones de hasta 10 MiB y con menos de 15 minutos de antigüedad. Cada objeto debe incluir `country: "CO"`, `title`, `company`, `location`, `published` (fecha ISO), `url` (ficha original), y los campos opcionales `expires`, `mode`, `contract`, `experience`, `education`, `category`, `salaryMin`, `salaryMax`, `currency` y `description`. Los importadores validan los enlaces y aplican el filtro de vigencia y la eliminación de duplicados. Los archivos y credenciales se mantienen fuera de Git.

La integración de LinkedIn requiere una exportación autorizada. La cobertura del catálogo depende de los datos disponibles en los prestadores y las carteleras.

Pruebas del backend:

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s backend/tests
```

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
