import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
const recency = {'Hoy': 1, 'Últimos 3 días': 3, 'Últimos 7 días': 7};
const filterNames = {
  'mode': 'Modalidad',
  'salary': 'Salario mensual (COP)',
  'published': 'Fecha de publicación',
  'contract': 'Contrato o jornada',
  'publisher': 'Portal',
  'experience': 'Experiencia',
  'education': 'Nivel de estudios',
  'category': 'Área profesional',
};
const allowedSites = {
  'personas.serviciodeempleo.gov.co',
  'www.magneto365.com',
  'co.computrabajo.com',
  'www.elempleo.com',
  'jobs.smartrecruiters.com',
  'job-boards.greenhouse.io',
  'jobs.lever.co',
  'www.linkedin.com',
  'career4.successfactors.com',
  'tpjobs.typeform.com',
  'tpjobs.pro.typeform.com',
  'jobs.ashbyhq.com',
  'careers.rappi.com',
};

bool allowedJobUrl(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      allowedSites.contains(uri.host) &&
      (uri.host != 'career4.successfactors.com' ||
          (uri.path == '/sfcareer/jobreqcareer' &&
              uri.queryParameters['company'] == 'CerrejonProd' &&
              uri.queryParameters.length == 2 &&
              RegExp(
                r'^\d{1,12}$',
              ).hasMatch(uri.queryParameters['jobId'] ?? ''))) &&
      (!{'tpjobs.typeform.com', 'tpjobs.pro.typeform.com'}.contains(uri.host) ||
          (RegExp(r'^/[A-Za-z0-9-]{1,80}$').hasMatch(uri.path) &&
              uri.queryParameters['utm_source'] == 'tpjobs' &&
              (uri.queryParameters['utm_term']?.isNotEmpty ?? false))) &&
      (uri.host != 'jobs.ashbyhq.com' ||
          RegExp(
            r'^/(?:nubank|addi|sugarai|sokin|pebl)/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
          ).hasMatch(uri.path)) &&
      (uri.host != 'careers.rappi.com' ||
          RegExp(
            r'^/es/careers/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
          ).hasMatch(uri.path)) &&
      (uri.host != 'www.linkedin.com' ||
          RegExp(
            r'^/jobs/view/(?:[A-Za-z0-9-]+-)?[0-9]{1,20}$',
          ).hasMatch(uri.path)) &&
      !url.contains(r'\');
}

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
  List<Json> get links => (data['links'] as List)
      .cast<Json>()
      .where((l) => allowedJobUrl(l['url'] as String))
      .toList();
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
    if (published == null)
      return data['activeListing'] == true
          ? 'Convocatoria activa · sin fecha'
          : 'Sin fecha';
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
        selected[k] = list.cast<String>().toSet();
      }
    });
  }
  final Map<String, Set<String>> selected = {};
  Json toJson() => {
    for (final e in selected.entries) e.key: e.value.toList()..sort(),
  };
  int get count => selected.values.fold(0, (a, b) => a + b.length);

  void toggle(String key, String value) {
    final items = selected.putIfAbsent(key, () => {});
    if (!items.remove(value)) {
      if (key == 'published' || key == 'salary') items.clear();
      items.add(value);
    }
    if (items.isEmpty) selected.remove(key);
  }

  bool matches(Job job, DateTime today) {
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
        case 'publisher':
          if (!job.links.any((l) => e.value.contains(l['publisher']))) {
            return false;
          }
        default:
          if (!e.value.contains(job.field(e.key))) return false;
      }
    }
    return true;
  }
}

class JobApi {
  Future<Json> get(String path, [Map<String, String>? args]) async {
    final response = await http
        .get(Uri.base.resolve(path).replace(queryParameters: args))
        .timeout(const Duration(seconds: 22));
    if (response.statusCode != 200) {
      throw Exception(
        response.statusCode == 400
            ? 'Revisa el texto de la búsqueda. Usa letras, números y signos comunes.'
            : 'No se pudo consultar el servidor. Inténtalo de nuevo.',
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
  String query = '', city = '';
  String? error, warning;
  bool busy = false, more = false;
  int _request = 0, page = 1;
  int refreshSeconds = 300;
  bool get loading => sources.any((e) => e['status'] == 'loading');
  bool get incomplete =>
      sources.any((e) => !['ok', 'loading'].contains(e['status']));

  @override
  void dispose() {
    _request++;
    super.dispose();
  }

  Future<void> search(
    String term,
    String place, {
    bool append = false,
    bool poll = false,
  }) async {
    if (poll && (busy || page > 1)) return;
    if (append && (busy || !more)) return;
    final request = ++_request;
    final target = append ? page + 1 : 1;
    if (!append && !poll) {
      query = term.trim();
      city = place.trim();
      jobs = [];
      warning = null;
      more = false;
      page = 1;
    }
    busy = !poll;
    error = null;
    notifyListeners();
    try {
      final result = await api.get('/api/jobs', {
        'q': query,
        'city': city,
        'page': '$target',
      });
      if (request != _request) return;
      sources = (result['sources'] as List).cast<Json>();
      refreshSeconds = result['refreshSeconds'] as int? ?? refreshSeconds;
      today = DateTime.parse(result['date'] as String);
      warning = result['warning'] as String?;
      final found = (result['jobs'] as List).cast<Json>().map(Job.new);
      if (append) {
        final ids = jobs.map((j) => j.id).toSet();
        jobs.addAll(found.where((job) => ids.add(job.id)));
      } else {
        jobs = found.toList();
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
        busy = false;
        notifyListeners();
      }
    }
  }
}

/// Solo datos de este navegador. No hay cuentas ni credenciales de terceros.
class Notebook {
  Notebook([this.uid = '']);
  final String uid;
  String get localKey => uid.isEmpty ? key : '$key.$uid';
  final saved = <String, Job>{};
  final applied = <String, Job>{};
  final steps = <String, String>{};
  final searches = <Json>[];
  static const key = 'camello.v1';

  Future<bool> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(localKey);
      if (text == null) return true;
      final json = jsonDecode(text) as Json;
      for (final group in ['saved', 'applied']) {
        for (final row in (json[group] as List).cast<Json>()) {
          final job = Job(row);
          if (job.links.isNotEmpty) {
            (group == 'saved' ? saved : applied)[job.id] = job;
          }
        }
      }
      steps.addAll((json['steps'] as Json).cast<String, String>());
      searches.addAll((json['searches'] as List).cast<Json>());
      return true;
    } catch (_) {
      return false;
    }
  }

  void saveJob(Job job) {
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
          'saved': saved.values.map((j) => j.data).toList(),
          'applied': applied.values.map((j) => j.data).toList(),
          'steps': steps,
          'searches': searches,
        }),
      );
    } catch (_) {
      return false;
    }
  }
}
