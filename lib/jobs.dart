import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'portals.dart';

typedef Json = Map<String, dynamic>;

const applicationSteps = [
  'Postulado',
  'Entrevista',
  'Oferta',
  'Contratado',
  'Cerrado',
];
const salaryOptions = {
  'Con salario publicado': 0,
  'Desde 2 millones': 2,
  'Desde 3 millones': 3,
  'Desde 5 millones': 5,
  'Desde 8 millones': 8,
};
const recency = {
  'Hoy': 1,
  'Últimos 3 días': 3,
  'Últimos 7 días': 7,
  'Últimos 15 días': 15,
};
const practiceFilter = 'Prácticas';
const abroadFilter = 'Empresas del exterior';
const noExperience = 'Sin experiencia';
const unspecified = 'Sin especificar';
const experienceGroups = [
  noExperience,
  'Hasta 1 año',
  '2 a 3 años',
  '4 años o más',
];

/// Áreas simples. Se deducen del cargo y, si no basta, del sector publicado.
/// El orden importa: gana la primera coincidencia.
final areas = <String, RegExp>{
  'Legal': RegExp(
    r'\b(derecho|abogad|juridic|legal|judica|attorney|paralegal|lawyer)',
  ),
  'Talento humano y SST': RegExp(
    r'\b(talento humano|recursos humanos|gestion humana|seleccion de|nomina|sst|hseq?|seguridad y salud|psicolog|recruit|human resources|talent acquisition|payroll)',
  ),
  'Salud': RegExp(
    r'\b(salud|medic[oa]s?\b|enfermer|odontolog|terapeuta|fisioterap|farmac|bacteriolog|laboratorio clinico|instrumentador|optometr|nurse|medical|healthcare|clinical)',
  ),
  'Educación': RegExp(
    r'\b(docente|profesor|educa|instructor|formador|pedagog|teacher|tutor)',
  ),
  'Mercadeo, diseño y medios': RegExp(
    r'\b(mercadeo|marketing|disen|comunicacion social|comunicaciones|publicidad|audiovisual|contenido|community|design|copywriter|content|seo|video editor)',
  ),
  'Tecnología y datos': RegExp(
    r'\b(software|sistemas|datos|data|developer|desarrollador|programador|devops|informatic|telecomunicaciones|soporte tecnico|analytics|qa|full.?stack|backend|front.?end|machine learning|ai|cloud|engineer|engineering|scientist|security|it|technical)\b',
  ),
  'Hotelería y cocina': RegExp(
    r'\b(cocin|meser|hotel|gastronom|restaurante|barista|panader|chef|alojamiento|camarer)',
  ),
  'Logística y transporte': RegExp(
    r'\b(logistic|conductor|bodega|almacen|transporte|inventario|mensajer|compras|supply|comercio exterior|montacarg|logistics|warehouse|procurement)',
  ),
  'Administración y finanzas': RegExp(
    r'\b(administrativ|administracion|contab|contador|contadur|financ|tesorer|cartera|secretari|recepcion|archivo|gestion documental|auditor|facturacion|account(ant|ing)|bookkeep|finance|financial|billing|administrative|virtual assistant|executive assistant|operations)',
  ),
  'Ventas y servicio al cliente': RegExp(
    r'\b(ventas?|comercial|asesor|call center|contact center|cliente|vendedor|impulsador|cajer|mercaderist|consumidor|sales|customer|account (executive|manager)|business development|support)',
  ),
  'Producción y mantenimiento': RegExp(
    r'\b(operari|produccion|mantenimiento|operador|soldador|manufactura|calidad|mecanizado|confeccion|electromecanic)',
  ),
  'Ingeniería y construcción': RegExp(
    r'\b(ingenier|obra|civil|construccion|arquitect|electric|mecanic|topograf|minas|geolog)',
  ),
  'Aseo y seguridad': RegExp(
    r'\b(aseo|vigilan|servicios generales|guarda|escolta|jardiner)',
  ),
};
const otherArea = 'Otras áreas';

String fold(String text) {
  const from = 'áéíóúüñ', to = 'aeiouun';
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final char in lower.split('')) {
    final i = from.indexOf(char);
    out.write(i < 0 ? char : to[i]);
  }
  return out.toString();
}

const filterNames = {
  'practice': 'Prácticas y aprendizaje',
  'mode': 'Modalidad',
  'salary': 'Salario mensual (COP)',
  'published': 'Fecha de publicación',
  'contract': 'Contrato o jornada',
  'publisher': 'Portal',
  'company': 'Empresa',
  'abroad': 'Empresas del exterior',
  'origin': 'Origen de la empresa',
  'experience': 'Experiencia',
  'education': 'Nivel de estudios',
  'category': 'Área profesional',
};
bool allowedJobUrl(String url) => jobDestination(url) != null;

String money(int n) => '\$${NumberFormat.decimalPattern('es_CO').format(n)}';
String dateLabel(DateTime date) =>
    DateFormat('d MMM yyyy', 'es_CO').format(date);

class Job {
  Job(this.data);
  final Json data;
  String field(String k) => data[k]?.toString() ?? '';
  String get id => field('id');
  String get title => field('title');
  String get company => field('company');
  String get city => field('location');
  String get portal => field('publisher');
  late final List<Json> links = List.unmodifiable([
    if (data['links'] case List rows)
      for (final link in rows.whereType<Json>())
        if (link['publisher'] case String publisher)
          if (jobDestination(link['url'], publisher: publisher) != null)
            Json.unmodifiable(link),
  ]);
  late final Set<String> publishers = links
      .map((l) => l['publisher'])
      .whereType<String>()
      .where((p) => p.isNotEmpty)
      .toSet();
  bool get isPractice => field('practice').isNotEmpty;
  bool get hasCompany =>
      company.isNotEmpty && company != 'Empresa no informada';

  /// Los portales informan meses, años o niveles. Aquí quedan en cuatro grupos.
  late final String experience = switch (field('experience')) {
    '' => isPractice ? noExperience : '',
    '0 meses reportados' || 'Practicante' => noExperience,
    'Principiante' => experienceGroups[1],
    'Intermedio' => experienceGroups[2],
    'Intermedio a avanzado' || 'Directivo' => experienceGroups[3],
    final text => _experienceGroup(text),
  };
  static String _experienceGroup(String text) {
    final match = RegExp(r'^(\d+) (mes|año)').firstMatch(text);
    if (match == null) return '';
    final months = int.parse(match[1]!) * (match[2] == 'mes' ? 1 : 12);
    if (months == 0) return noExperience;
    if (months < 24) return experienceGroups[1];
    return experienceGroups[months < 48 ? 2 : 3];
  }

  List<String> labels(String key) =>
      (data[key] as List? ?? const []).cast<String>();

  /// Tarjeta profesional, vehículo y otras condiciones que excluyen.
  List<String> get requires => labels('requires');

  /// «0 meses» suele ser un campo sin diligenciar. Solo se afirma que no pide
  /// experiencia cuando el texto también lo dice.
  String get experienceLabel => field('experience') == '0 meses reportados'
      ? isPractice || labels('accepts').contains(noExperience)
            ? noExperience
            : 'Experiencia por confirmar'
      : field('experience');

  late final String area = () {
    final name = fold(title);
    for (final e in areas.entries) {
      if (e.value.hasMatch(name)) return e.key;
    }
    final sector = fold(field('category'));
    for (final e in areas.entries) {
      if (e.value.hasMatch(sector)) return e.key;
    }
    return otherArea;
  }();

  /// Valor con el que esta oferta entra en cada filtro.
  String filterValue(String key) {
    final value = switch (key) {
      'practice' => isPractice ? practiceFilter : '',
      'experience' => experience,
      'category' => area,
      'abroad' => field('origin').isEmpty ? '' : abroadFilter,
      _ => field(key),
    };
    return value.isEmpty && key != 'practice' && key != 'abroad'
        ? unspecified
        : value;
  }

  DateTime? get published => DateTime.tryParse(field('published'));
  int? get publishedAt =>
      data['publishedAt'] is int ? data['publishedAt'] as int : null;
  DateTime? get expires => DateTime.tryParse(field('expires'));
  int? get salaryMin =>
      data['currency'] == 'COP' ? data['salaryMin'] as int? : null;
  String get salary {
    final low = salaryMin;
    final high = data['salaryMax'] as int?;
    if (low == null) {
      return field('salaryLabel').isEmpty
          ? 'Salario no informado'
          : field('salaryLabel');
    }
    if (high == null) return 'Desde ${money(low)}';
    return high == low ? money(low) : '${money(low)} – ${money(high)}';
  }

  bool expired(DateTime today) => expires?.isBefore(today) ?? false;
  String age(DateTime today) {
    if (published == null) {
      return data['activeListing'] == true
          ? 'Convocatoria activa · sin fecha'
          : 'Sin fecha';
    }
    final days = today.difference(published!).inDays;
    if (days < 0) return dateLabel(published!);
    if (days == 0) return 'Hoy';
    if (days == 1) return 'Ayer';
    return days < 31 ? 'Hace $days días' : dateLabel(published!);
  }
}

class Filters {
  Filters([Json? initial]) {
    initial?.forEach((k, list) {
      if (filterNames.containsKey(k) && list is List && list.isNotEmpty) {
        final values = list.cast<String>().toSet();
        // Descartar opciones de búsquedas guardadas con los filtros anteriores.
        final known = switch (k) {
          'experience' => {...experienceGroups, unspecified},
          'category' => {...areas.keys, otherArea},
          'practice' => {practiceFilter},
          'abroad' => {abroadFilter},
          _ => null,
        };
        if (known != null) values.retainAll(known);
        if (values.isNotEmpty) selected[k] = values;
      }
    });
  }
  final Map<String, Set<String>> selected = {};
  Json toJson() => {
    for (final e in selected.entries) e.key: e.value.toList()..sort(),
  };
  bool get practices => selected.containsKey('practice');
  int get count => selected.values.fold(0, (a, b) => a + b.length);

  void toggle(String key, String value) {
    final items = selected.putIfAbsent(key, () => {});
    if (!items.remove(value)) {
      if (key == 'published' || key == 'salary') items.clear();
      items.add(value);
    }
    if (items.isEmpty) selected.remove(key);
  }

  bool get hasOrigins =>
      selected.containsKey('company') || selected.containsKey('publisher');
  bool acceptsOrigin(Job job) =>
      !hasOrigins ||
      (selected['company']?.contains(job.company) ?? false) ||
      (selected['publisher']?.any(job.publishers.contains) ?? false);

  bool matches(Job job, DateTime today, {bool ignoreOrigins = false}) {
    if (!ignoreOrigins && !acceptsOrigin(job)) return false;
    for (final e in selected.entries) {
      switch (e.key) {
        case 'salary':
          final low = job.salaryMin;
          final min = salaryOptions[e.value.first] ?? 0;
          if (low == null || low < min * 1000000) return false;
        case 'published':
          final date = job.published;
          if (date == null ||
              date.isAfter(today) ||
              today.difference(date).inDays >= (recency[e.value.first] ?? 30)) {
            return false;
          }
        case 'company':
        case 'publisher':
          continue;
        default:
          if (!e.value.contains(job.filterValue(e.key))) return false;
      }
    }
    return true;
  }
}

class JobApi {
  Future<Json> get(String path, [Map<String, String>? args]) async {
    final response = await http
        .get(Uri.base.resolve(path).replace(queryParameters: args))
        .timeout(Duration(seconds: args?['practices'] == '1' ? 35 : 22));
    if (response.statusCode != 200) {
      throw Exception(
        response.statusCode == 400
            ? 'Revisa la búsqueda. Usa hasta 200 caracteres y hasta 60 para la ciudad.'
            : 'No se pudo consultar el servidor. Inténtalo de nuevo.',
      );
    }
    if (response.headers['content-type']?.contains('text/html') == true) {
      throw Exception(
        'Este sitio no tiene conexión con el catálogo. Abre Camello desde el servidor de la aplicación.',
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Json;
  }
}

DateTime todayInColombia() {
  final day = DateTime.now().toUtc().subtract(const Duration(hours: 5));
  return DateTime(day.year, day.month, day.day);
}

class SearchResults extends ChangeNotifier {
  SearchResults(this.api);
  final JobApi api;
  List<Job> jobs = [];
  List<Json> sources = [];
  DateTime today = todayInColombia();
  String query = '', city = '', interpretation = '';
  String? error, warning;
  bool busy = false, more = false, practices = false;

  /// Hay un barrido largo en marcha: seguirán llegando ofertas.
  bool get growing => sources.any((e) => e['status'] == 'updating');
  bool _polling = false;
  int _request = 0, page = 1;
  int refreshSeconds = 300, total = 0;
  String version = '';
  List<Job> _catalog = const [];
  DateTime? _loaded;

  // Solo anticipa resultados recientes. El servidor decide la lista definitiva.
  List<Job> _preview() {
    if (_loaded == null ||
        DateTime.now().difference(_loaded!).inSeconds >= refreshSeconds) {
      return [];
    }
    // Las frases, condiciones y abreviaturas técnicas se interpretan en el
    // servidor. La vista previa solo puede asegurar coincidencias literales.
    final word = fold(query);
    if (word.isNotEmpty && !RegExp(r'^[a-z0-9]{3,}$').hasMatch(word)) {
      return [];
    }
    final place = switch (fold(city)) {
      'colombia' => '',
      'bogota dc' || 'bogota d.c.' || 'bogota, d.c.' => 'bogota',
      final other => other,
    };
    final separators = RegExp(r'[^a-z0-9]+');
    final location = RegExp('\\b${RegExp.escape(place)}(?![a-z0-9])');
    return _catalog.where((job) {
      if (practices && !job.isPractice || job.expired(today)) return false;
      if (place.isNotEmpty && !location.hasMatch(fold(job.city))) return false;
      if (word.isEmpty) return true;
      return fold(
        '${job.title} ${job.company} ${job.portal}',
      ).split(separators).contains(word);
    }).toList();
  }

  bool get loading => sources.any((e) => e['status'] == 'loading');
  bool get incomplete =>
      sources.any((e) => !['ok', 'loading', 'updating'].contains(e['status']));

  /// Aprovecha el catálogo que ya descargó la portada.
  void adopt(SearchResults other) {
    jobs = other.jobs;
    _catalog = other._catalog;
    _loaded = other._loaded;
    sources = other.sources;
    today = other.today;
    version = other.version;
    total = other.total;
    refreshSeconds = other.refreshSeconds;
    more = other.more;
  }

  /// Ofertas de consultas puntuales, aparte del catálogo general.
  final _extra = <String, Job>{};
  int _enriching = 0;
  bool enriching = false;
  List<Job> get pool {
    final ids = {for (final job in jobs) job.id};
    return [...jobs, ..._extra.values.where((job) => !ids.contains(job.id))];
  }

  /// Consulta uno por uno los términos de un perfil. Una falla no detiene el resto.
  Future<void> enrich(List<(String, String)> queries) async {
    final turn = ++_enriching;
    enriching = true;
    // Las anteriores siguen visibles hasta terminar la nueva ronda.
    final fresh = <String>{};
    notifyListeners();
    for (final (term, place) in queries) {
      try {
        final result = await api.get('/api/jobs', {
          'q': term,
          'city': place,
          'page': '1',
        });
        if (turn != _enriching) return;
        for (final row in (result['jobs'] as List).cast<Json>()) {
          final job = Job(row);
          _extra[job.id] = job;
          fresh.add(job.id);
        }
      } on Exception {
        if (turn != _enriching) return;
        // Una consulta fallida no prueba que sus ofertas hayan cerrado.
        fresh.addAll(_extra.keys);
      }
      notifyListeners();
    }
    _extra.removeWhere((id, _) => !fresh.contains(id));
    enriching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _request++;
    _enriching++;
    super.dispose();
  }

  Future<void> search(
    String term,
    String place, {
    bool? practices,
    bool append = false,
    bool poll = false,
  }) async {
    if (poll && (busy || _polling || page > 1)) return;
    if (append && (busy || !more)) return;
    final request = ++_request;
    final target = append ? page + 1 : 1;
    if (!append && !poll) {
      query = term.trim();
      city = place.trim();
      this.practices = practices ?? this.practices;
      interpretation = '';
      version = '';
      jobs = _preview();
      total = jobs.length;
      warning = null;
      more = false;
      page = 1;
    }
    _polling = poll;
    busy = !poll;
    if (!poll) {
      error = null;
      notifyListeners();
    }
    try {
      final result = await api.get('/api/jobs', {
        'q': query,
        'city': city,
        'page': '$target',
        if (this.practices) 'practices': '1',
        if (poll && version.isNotEmpty && warning == null) 'known': version,
      });
      if (request != _request) return;
      error = null;
      if (result['unchanged'] == true) return;
      version = result['version'] as String? ?? '';
      total = result['total'] as int? ?? 0;
      sources = (result['sources'] as List).cast<Json>();
      refreshSeconds = result['refreshSeconds'] as int? ?? refreshSeconds;
      today = DateTime.parse(result['date'] as String);
      warning = result['warning'] as String?;
      if (!append) {
        final summary = result['interpretation'];
        interpretation = summary is String ? summary.trim() : '';
      }
      final found = (result['jobs'] as List).cast<Json>().map(Job.new);
      if (append) {
        final ids = jobs.map((j) => j.id).toSet();
        jobs.addAll(found.where((job) => ids.add(job.id)));
      } else {
        jobs = found.toList();
        if (query.isEmpty && city.isEmpty && !this.practices) {
          _catalog = List.of(jobs);
          _loaded = DateTime.now();
        }
      }
      if (warning == null) page = target;
      more = result['more'] == true || (append && warning != null);
    } on Exception catch (e) {
      if (request != _request) return;
      error = e.toString().startsWith('Exception: ')
          ? e.toString().substring(11)
          : 'No pudimos conectar con el catálogo. Revisa la conexión y vuelve a intentar.';
    } finally {
      if (request == _request) {
        _polling = false;
        busy = false;
        notifyListeners();
      }
    }
  }
}

/// Solo datos de este navegador. Sin perfil, `uid` queda vacío.
class Notebook {
  Notebook([this.uid = '']);
  final String uid;
  String get localKey => uid.isEmpty ? key : '$key.$uid';
  final synced = <String>{};
  final saved = <String, Job>{};
  final applied = <String, Job>{};
  final steps = <String, String>{};
  final searches = <Json>[];
  final recent = <Json>[];
  void remember(String term, String place) {
    if (term.trim().isEmpty && place.trim().isEmpty) return;
    recent.insert(0, {'query': term.trim(), 'city': place.trim()});
    if (recent.length > 12) recent.removeLast();
  }

  /// Preferencias de «Ofertas para mí». No se envían al servidor.
  Json? preferences;

  /// Configuración y bandeja de los avisos dentro de la app.
  Json? alerts;

  /// Ofertas que la persona ocultó por estar cerradas o no interesarle.
  final hidden = <String>{};
  static const hiddenLimit = 2000;

  void hide(String id) {
    hidden
      ..remove(id)
      ..add(id);
    if (hidden.length > hiddenLimit) hidden.remove(hidden.first);
  }

  final views = <String>{};
  final history = <String, Job>{};
  static const historyLimit = 100;

  void recordView(Job job) {
    views.add(job.id);
    history.remove(job.id);
    history[job.id] = job;
    if (history.length > historyLimit) history.remove(history.keys.first);
  }

  static const key = 'camello.v1';

  Future<bool> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(localKey);
      if (text == null) return true;
      final json = jsonDecode(text) as Json;
      synced.addAll((json['synced'] as List? ?? []).cast<String>());
      for (final group in ['saved', 'applied', 'history']) {
        for (final row in (json[group] as List? ?? []).cast<Json>()) {
          final job = Job(row);
          if (job.links.isNotEmpty) {
            if (group == 'history') {
              recordView(job);
            } else {
              (group == 'saved' ? saved : applied)[job.id] = job;
            }
          }
        }
      }
      steps.addAll((json['steps'] as Json).cast<String, String>());
      preferences = json['preferences'] as Json?;
      alerts = json['alerts'] as Json?;
      recent.addAll((json['recent'] as List? ?? []).cast<Json>().take(12));
      searches.addAll((json['searches'] as List).cast<Json>());
      views.addAll((json['views'] as List? ?? []).cast<String>());
      hidden.addAll((json['hidden'] as List? ?? []).cast<String>());
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Pasa a un perfil lo que se guardó antes de crearlo.
  void merge(Notebook other) {
    for (final e in other.saved.entries) {
      saved.putIfAbsent(e.key, () => e.value);
    }
    for (final e in other.applied.entries) {
      if (applied.containsKey(e.key)) continue;
      applied[e.key] = e.value;
      steps[e.key] = other.steps[e.key] ?? applicationSteps.first;
    }
    final known = searches.map(jsonEncode).toSet();
    searches.addAll(other.searches.where((e) => known.add(jsonEncode(e))));
    for (final item in other.recent.reversed) {
      remember(item['query'], item['city']);
    }
    if (preferences == null) alerts = other.alerts ?? alerts;
    preferences ??= other.preferences;
    views.addAll(other.views);
    hidden.addAll(other.hidden);
    other.history.values.forEach(recordView);
  }

  void saveJob(Job job) {
    if (uid.isEmpty) return;
    if (saved.remove(job.id) == null) saved[job.id] = job;
  }

  void track(Job j, String step) {
    if (applicationSteps.contains(step)) {
      applied[j.id] = j;
      steps[j.id] = step;
    } else {
      steps.remove(j.id);
      applied.remove(j.id);
    }
  }

  Future<bool> store() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
        localKey,
        jsonEncode({
          'synced': synced.toList(),
          'saved': saved.values.map((j) => j.data).toList(),
          'applied': applied.values.map((j) => j.data).toList(),
          'steps': steps,
          'searches': searches,
          'recent': recent,
          'preferences': ?preferences,
          'alerts': ?alerts,
          'views': views.toList(),
          if (hidden.isNotEmpty) 'hidden': hidden.toList(),
          // Limita el tamaño de las fichas que solo devolvió la búsqueda.
          'history': [
            for (final job in history.values)
              {
                ...job.data,
                if (job.field('description').length > 1000 &&
                    job.field('source') != 'Servicio Público de Empleo')
                  'description': '',
              },
          ],
        }),
      );
    } catch (_) {
      return false;
    }
  }
}

/// Mismos términos para títulos, profesiones libres y carreras del catálogo.
Set<String> professionTerms(String text) {
  final normalized = fold(text).replaceAll(_sst, 'sst');
  final terms = normalized
      .split(_wordBreak)
      .where((w) => w.length > 1 && !_stop.contains(w))
      .map((w) => _equivalents[w] ?? w)
      .toSet();
  return terms;
}

final _wordBreak = RegExp(r'[^a-z0-9+#]+');
final _sst = RegExp(
  r'\b(seguridad y salud (?:en|para) el trabajo|salud ocupacional|sg[- ]sst)\b',
);
const _stop = {
  'de',
  'la',
  'en',
  'los',
  'las',
  'el',
  'para',
  'del',
  'con',
  'soy',
  'como',
  'una',
  'un',
};
const _equivalents = {
  'abogada': 'derecho',
  'abogado': 'derecho',
  'juridica': 'derecho',
  'juridico': 'derecho',
  'ingeniero': 'ingenieria',
  'ingeniera': 'ingenieria',
  'ing': 'ingenieria',
  'psicologa': 'psicologia',
  'psicologo': 'psicologia',
  'medico': 'medicina',
  'medica': 'medicina',
  'enfermera': 'enfermeria',
  'enfermero': 'enfermeria',
  'contador': 'contaduria',
  'contadora': 'contaduria',
  'contable': 'contaduria',
  'contabilidad': 'contaduria',
  'profesor': 'docencia',
  'profesora': 'docencia',
  'docente': 'docencia',
  'desarrollador': 'desarrollo',
  'desarrolladora': 'desarrollo',
  'developer': 'desarrollo',
  'programador': 'desarrollo',
  'programadora': 'desarrollo',
  'disenador': 'diseno',
  'disenadora': 'diseno',
  'grafica': 'grafico',
  'marketing': 'mercadeo',
  'mecanico': 'mecanica',
  'electrico': 'electrica',
  'electronico': 'electronica',
  'arquitecto': 'arquitectura',
  'arquitecta': 'arquitectura',
  'administrador': 'administracion',
  'administradora': 'administracion',
  'fisioterapeuta': 'fisioterapia',
  'bacteriologo': 'bacteriologia',
  'bacteriologa': 'bacteriologia',
};

/// Pondera las últimas consultas explícitas. Los sondeos y las páginas no votan.
List<Job> recommended(
  List<Job> catalog,
  List<Json> recent,
  String profession,
  DateTime today,
) {
  const stop = {
    'de',
    'la',
    'en',
    'los',
    'las',
    'el',
    'para',
    'y',
    'del',
    'con',
    'a',
  };
  final words = RegExp(r'[^a-z0-9+#]+');
  Set<String> tokens(String text) => fold(
    text,
  ).split(words).where((w) => w.isNotEmpty && !stop.contains(w)).toSet();
  final terms = <String, double>{}, cities = <String, double>{};
  void add(String text, double weight) {
    final keys = tokens(text);
    for (final key in keys) {
      terms[key] = (terms[key] ?? 0) + weight / keys.length;
    }
  }

  final n = recent.length;
  for (var i = 0; i < n; i++) {
    final weight = 2 * (n - i) / (n * (n + 1));
    add(recent[i]['query'], weight);
    final place = fold(recent[i]['city']).split(',').first.trim();
    if (place.isNotEmpty && place != 'colombia') {
      cities[place] = (cities[place] ?? 0) + weight;
    }
  }
  final professionKeys = professionTerms(profession);
  final specific = professionKeys.difference(const {
    'ingenieria',
    'profesional',
    'especialista',
    'tecnico',
    'tecnica',
    'auxiliar',
    'analista',
    'tecnologo',
    'tecnologa',
    'asistente',
  });
  final wanted = specific.isEmpty ? professionKeys : specific;
  if (terms.isEmpty && cities.isEmpty && wanted.isEmpty) {
    return catalog.where((job) => !job.expired(today)).toList();
  }
  final ranked = <(Job, double, int)>[];
  for (final (index, job) in catalog.indexed) {
    if (job.expired(today)) continue;
    final title = tokens(job.title);
    final other = tokens(
      '${job.company} ${job.field("category")} ${job.portal}',
    );
    double score = 0;
    if (wanted.isNotEmpty) {
      final role = professionTerms(job.title);
      final direct = wanted.intersection(role);
      final signals = professionTerms(
        [
          job.field('category'),
          for (final key in ['careers', 'skills'])
            if (job.data[key] is List)
              ...(job.data[key] as List).whereType<String>(),
        ].join(' '),
      );
      final related = wanted.difference(direct).intersection(signals);
      score += (.8 * direct.length + .55 * related.length) / wanted.length;
      if (direct.isNotEmpty && role.containsAll(professionKeys)) score += .1;
    }
    for (final term in terms.entries) {
      if (title.contains(term.key)) {
        score += term.value;
      } else if (other.contains(term.key)) {
        score += .45 * term.value;
      }
    }
    if ((terms.isNotEmpty || wanted.isNotEmpty) && score == 0) continue;
    final place = fold(job.city);
    for (final city in cities.entries) {
      if (place.contains(city.key)) score += city.value * .35;
    }
    if (score > 0) {
      ranked.add((job, score, index));
    }
  }
  ranked.sort(
    (a, b) => a.$2 == b.$2 ? a.$3.compareTo(b.$3) : b.$2.compareTo(a.$2),
  );
  return ranked.map((item) => item.$1).toList();
}
