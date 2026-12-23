import 'dart:async';
import 'dart:convert';

import 'package:empleo_colombia/jobs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeJobApi implements JobApi {
  final requests = <Map<String, String>>[];
  final responses = <Completer<Json>>[];

  @override
  Future<Json> get(String path, [Map<String, String>? args]) {
    expect(path, '/api/jobs');
    requests.add(args!);
    final response = Completer<Json>();
    responses.add(response);
    return response.future;
  }
}

Json vacancy(String id, [Json? changes]) => {
  'id': id,
  'title': 'Analista de datos',
  'company': 'Ejemplo',
  'location': 'Medellín',
  'mode': 'Híbrido',
  'publisher': 'Lever',
  'published': '2026-09-11',
  'expires': '2026-09-12',
  'currency': 'COP',
  'salaryMin': 3000000,
  'salaryMax': 4000000,
  'links': [
    {
      'publisher': 'Lever',
      'url': 'https://jobs.lever.co/aleph/00000000-0000-4000-9000-000000000001',
    },
    {
      'publisher': 'Magneto',
      'url': 'https://www.magneto365.com/co/empleos/$id',
    },
  ],
  ...?changes,
};

Json result(List<String> ids, {bool more = false, String? warning}) => {
  'date': '2026-09-12',
  'sources': [
    {'name': 'Lever', 'status': 'ok'},
  ],
  'jobs': ids.map(vacancy).toList(),
  'more': more,
  'warning': warning,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime(2026, 9, 12);

  test('recomienda por frecuencia, actualidad, ciudad y profesión', () {
    final book = Notebook();
    final jobs = [
      Job(vacancy('a')),
      Job(vacancy('b', {'title': 'Abogado'})),
      Job(vacancy('c', {'location': 'Cali'})),
      Job(vacancy('d', {'expires': '2001-01-01'})),
    ];
    book.remember('abogado', '');
    book.remember('datos', 'Medellin');
    expect(recommended(jobs, book.recent, '', today).map((j) => j.id), [
      'a',
      'c',
      'b',
    ]);
    expect(recommended(jobs, book.recent, 'Abogado', today).first.id, 'b');
    for (var i = 0; i < 12; i++) {
      book.remember('datos', '');
    }
    expect(book.recent.length, 12);
    expect(recommended(jobs, book.recent, '', today).map((j) => j.id), [
      'a',
      'c',
    ]);
    expect(recommended(jobs, [], '', today).length, 3);
  });

  group('Búsquedas', () {
    late FakeJobApi api;
    late SearchResults state;
    setUp(() {
      api = FakeJobApi();
      state = SearchResults(api);
      addTearDown(state.dispose);
    });

    Future<void> firstPage() async {
      final loading = state.search('  Datos  ', ' Medellín ');
      api.responses.last.complete(result(['1', '2'], more: true));
      await loading;
    }

    test('una respuesta tardía no reemplaza la última búsqueda', () async {
      final old = state.search('Docente', 'Cali');
      final current = state.search(' Analista ', ' Bogotá ');
      expect(state.busy, isTrue);
      expect(api.requests.last, {
        'q': 'Analista',
        'city': 'Bogotá',
        'page': '1',
      });
      api.responses.last.complete(result(['nuevo']));
      await current;
      expect(state.busy, isFalse);
      api.responses.first.complete(
        result(['anterior'], more: true, warning: 'antigua'),
      );
      await old;
      expect(state.jobs.single.id, 'nuevo');
      expect(state.query, 'Analista');
      expect(state.warning, isNull);
      expect(state.more, isFalse);
      expect(state.today, today);
    });

    test(
      'anticipa coincidencias locales y las conserva al perder conexión',
      () async {
        final initial = state.search('', '');
        api.responses.first.complete(result(['1']));
        await initial;
        final request = state.search('datos', 'Medellin');
        expect(state.busy, isTrue);
        expect(state.jobs.single.id, '1');
        api.responses.last.completeError(TimeoutException('fallo'));
        await request;
        expect(state.error, isNotNull);
        expect(state.jobs.single.id, '1');
        final different = state.search('medico', '');
        expect(state.jobs, isEmpty);
        api.responses.last.complete(result(['2']));
        await different;
        expect(state.jobs.single.id, '2');
      },
    );

    test(
      'no anticipa fragmentos ni interpreta condiciones localmente',
      () async {
        final initial = state.search('', '');
        api.responses.last.complete(result(['1']));
        await initial;
        for (final query in [
          'lista',
          'datos sin experiencia',
          'datos en Cali',
        ]) {
          final request = state.search(query, '');
          expect(state.jobs, isEmpty);
          api.responses.last.complete(result([]));
          await request;
        }
      },
    );

    test(
      'conserva la interpretación al paginar y la borra al buscar',
      () async {
        final first = state.search('seguridad y salud para el trabajo', '');
        api.responses.last.complete({
          ...result(['1'], more: true),
          'interpretation': 'SST',
        });
        await first;
        expect(state.interpretation, 'SST');
        final next = state.search('', '', append: true);
        api.responses.last.complete(result(['2']));
        await next;
        expect(state.interpretation, 'SST');
        final other = state.search('ventas', '');
        expect(state.interpretation, isEmpty);
        api.responses.last.complete(result([]));
        await other;
      },
    );

    test('un error anterior no detiene la búsqueda vigente', () async {
      final old = state.search('Arquitectura', '');
      final current = state.search('Ventas', '');
      api.responses.first.completeError(Exception('error anterior'));
      await old;
      expect(state.error, isNull);
      expect(state.busy, isTrue);
      api.responses.last.complete(result([]));
      await current;
      expect(state.error, isNull);
      expect(state.jobs, isEmpty);
      expect(state.busy, isFalse);
    });

    test(
      'la página siguiente mantiene filtros y evita duplicados y cargas paralelas',
      () async {
        await firstPage();
        final next = state.search('', '', append: true);
        await state.search('', '', append: true);
        expect(api.requests, hasLength(2));
        expect(api.requests.last, {
          'q': 'Datos',
          'city': 'Medellín',
          'page': '2',
        });
        api.responses.last.complete(result(['2', '3', '3']));
        await next;
        expect(state.jobs.map((job) => job.id), ['1', '2', '3']);
        expect(state.page, 2);
        await state.search('', '', append: true);
        expect(api.requests, hasLength(2));
      },
    );

    test('un sondeo lento termina antes de iniciar el siguiente', () async {
      await firstPage();
      final slow = state.search('', '', poll: true);
      await state.search('', '', poll: true);
      expect(api.requests, hasLength(2));
      api.responses.last.complete(result(['3']));
      await slow;
      expect(state.jobs.single.id, '3');
    });

    test('el sondeo respeta cargas en curso y páginas ya añadidas', () async {
      await firstPage();
      final next = state.search('', '', append: true);
      final background = state.search('', '', poll: true);
      expect(api.requests, hasLength(2));
      await background;
      api.responses.last.complete(result(['3']));
      await next;
      final refresh = state.search('', '', poll: true);
      expect(api.requests, hasLength(2));
      await refresh;
      expect(state.page, 2);
      expect(state.jobs, hasLength(3));
    });

    test('ignora respuestas recibidas después de cerrar el modelo', () async {
      final temporary = SearchResults(api);
      final loading = temporary.search('Redes', 'Bogotá');
      temporary.dispose();
      api.responses.single.complete(result(['1']));
      await loading;
      expect(temporary.jobs, isEmpty);
    });

    test('una página tardía no se incorpora a la siguiente consulta', () async {
      await firstPage();
      final next = state.search('', '', append: true);
      final replacement = state.search('Compras', 'Cali');
      api.responses.last.complete(result(['4']));
      await replacement;
      api.responses[1].complete(result(['3']));
      await next;
      expect(state.jobs.single.id, '4');
      expect(state.page, 1);
    });

    test(
      'una carga parcial permite reintentar la misma página sin perder vacantes',
      () async {
        await firstPage();
        final partial = state.search('', '', append: true);
        api.responses.last.complete(
          result([], warning: 'Servicio no disponible'),
        );
        await partial;
        expect(state.warning, isNotEmpty);
        expect(state.jobs, hasLength(2));
        expect(state.more, isTrue);
        final retry = state.search('', '', append: true);
        expect(api.requests.last['page'], '2');
        api.responses.last.complete(result(['3']));
        await retry;
        expect(state.warning, isNull);
        expect(state.page, 2);
      },
    );

    test(
      'distingue fuentes pendientes, fallidas y resultados sin coincidencias',
      () async {
        final request = state.search('', '');
        api.responses.single.complete({
          ...result([]),
          'sources': [
            {'status': 'loading'},
            {'status': 'stale'},
          ],
        });
        await request;
        expect(state.loading, isTrue);
        expect(state.incomplete, isTrue);
        final refresh = state.search('', '', poll: true);
        api.responses.last.complete(result([]));
        await refresh;
        expect(state.loading, isFalse);
        expect(state.incomplete, isFalse);
        expect(state.jobs, isEmpty);
      },
    );

    test('informa un error actual y lo limpia al volver a intentar', () async {
      final request = state.search('', '');
      api.responses.last.completeError(
        Exception('Servicio temporalmente caído'),
      );
      await request;
      expect(state.error, 'Servicio temporalmente caído');
      expect(state.busy, isFalse);
      await firstPage();
      expect(state.error, isNull);
    });
  });

  group('Vacantes y filtros', () {
    final job = Job(vacancy('1'));

    test('solo ofrece enlaces de postulación HTTPS en portales admitidos', () {
      final row = vacancy('1');
      for (final url in [
        'http://jobs.lever.co/empleo',
        'https://jobs.lever.co.otro.example/oferta',
        'https://otro@jobs.lever.co/oferta',
        'https://jobs.lever.co:8000/oferta',
        'javascript:alert(1)',
        'https://jobs.lever.co/ruta\\otra',
      ]) {
        (row['links'] as List).add({'url': url});
      }
      expect(Job(row).links.map((item) => item['publisher']), [
        'Lever',
        'Magneto',
      ]);
    });

    test('muestra los rangos en pesos y evita presentar divisas como COP', () {
      expect(job.salary, r'$3.000.000 – $4.000.000');
      expect(
        Job(vacancy('2', {'salaryMax': null})).salary,
        r'Desde $3.000.000',
      );
      expect(
        Job(vacancy('3', {'currency': 'USD'})).salary,
        'Salario no informado',
      );
      expect(job.age(today), 'Ayer');
      expect(job.expired(today), isFalse);
      expect(job.expired(DateTime(2026, 9, 13)), isTrue);
    });

    test(
      'acepta varias modalidades, agrupa por portal y exige todos los filtros',
      () {
        final filters = Filters()
          ..toggle('mode', 'Remoto')
          ..toggle('mode', 'Híbrido')
          ..toggle('publisher', 'Magneto');
        expect(filters.count, 3);
        expect(filters.matches(job, today), isTrue);
        final saved = Filters(filters.toJson());
        saved.toggle('mode', 'Híbrido');
        expect(saved.matches(job, today), isFalse);
        expect(filters.count, 3);
      },
    );

    test(
      'ignora listas vacías y excluye fechas futuras al filtrar por hoy',
      () {
        final filters = Filters({'published': [], 'salary': []});
        expect(filters.matches(job, today), isTrue);
        filters.toggle('published', 'Hoy');
        expect(
          filters.matches(
            Job(vacancy('2', {'published': '2026-09-12'})),
            today,
          ),
          isTrue,
        );
        expect(
          filters.matches(
            Job(vacancy('3', {'published': '2026-09-13'})),
            today,
          ),
          isFalse,
        );
      },
    );

    test('salario y fecha tienen selección única y límites inclusivos', () {
      final filters = Filters()
        ..toggle('salary', 'Desde 5 millones')
        ..toggle('published', 'Hoy');
      expect(filters.matches(job, today), isFalse);
      filters.toggle('salary', 'Desde 3 millones');
      expect(filters.matches(job, today), isFalse);
      filters.toggle('published', 'Últimos 3 días');
      expect(filters.count, 2);
      expect(filters.matches(job, today), isTrue);
      expect(
        filters.matches(Job(vacancy('2', {'published': '2026-09-09'})), today),
        isFalse,
      );
      expect(
        filters.matches(Job(vacancy('3', {'salaryMin': null})), today),
        isFalse,
      );
    });
  });

  test('empresas del exterior y enlaces de portales remotos', () {
    final job = Job(vacancy('1', {'origin': 'Internacional'}));
    final filters = Filters()..toggle('abroad', abroadFilter);
    expect(filters.matches(job, today), isTrue);
    expect(filters.matches(Job(vacancy('2')), today), isFalse);
    const page = 'https://himalayas.app/companies/acme/jobs/analyst';
    expect(allowedJobUrl('$page?utm_source=api'), isTrue);
    expect(allowedJobUrl(page), isFalse);
    expect(allowedJobUrl('https://jobicy.com/jobs/12-analyst'), isTrue);
    expect(allowedJobUrl('https://jobicy.com/otra'), isFalse);
  });

  test('no recarga el catálogo si el servidor no tiene cambios', () async {
    final api = FakeJobApi();
    final state = SearchResults(api);
    addTearDown(state.dispose);
    final first = state.search('', '');
    api.responses.last.complete({
      ...result(['1']),
      'version': '2026-09-12-3',
    });
    await first;
    final poll = state.search('', '', poll: true);
    expect(api.requests.last['known'], '2026-09-12-3');
    api.responses.last.complete({'unchanged': true});
    await poll;
    expect(state.jobs.single.id, '1');
    expect(state.busy, isFalse);
  });

  group('Prácticas, áreas y experiencia', () {
    Job job(Json changes) => Job(vacancy('1', changes));

    test('agrupa los niveles de experiencia', () {
      for (final e in {
        '0 meses reportados': noExperience,
        'Practicante': noExperience,
        '6 meses': 'Hasta 1 año',
        '1 año': 'Hasta 1 año',
        'Intermedio': '2 a 3 años',
        '3 años': '2 a 3 años',
        '10 años': '4 años o más',
        '': unspecified,
      }.entries) {
        expect(
          job({'experience': e.key}).filterValue('experience'),
          e.value,
          reason: e.key,
        );
      }
    });

    test('deduce el área del cargo antes que del sector', () {
      for (final e in {
        'Practicante de Derecho': 'Legal',
        'Analista de Seguridad y Salud en el Trabajo': 'Talento humano y SST',
        'Auxiliar de enfermería': 'Salud',
        'Desarrollador de software': 'Tecnología y datos',
        'Ingeniero civil residente': 'Ingeniería y construcción',
        'Auxiliar contable': 'Administración y finanzas',
        'Vigía': otherArea,
      }.entries) {
        expect(
          job({'title': e.key, 'category': 'RRHH / Personal'}).area,
          e.value,
          reason: e.key,
        );
      }
      expect(job({'title': 'Auxiliar', 'category': 'Salud'}).area, 'Salud');
    });

    test('filtra prácticas y descarta opciones antiguas', () {
      final filters = Filters({
        'practice': [practiceFilter],
        'experience': ['2 años'],
        'category': ['RRHH / Personal'],
      });
      expect(filters.selected.keys, ['practice']);
      expect(filters.matches(job({}), today), isFalse);
      expect(
        filters.matches(job({'practice': 'Contrato de aprendizaje'}), today),
        isTrue,
      );
    });

    test('sin perfil solo se transfieren el seguimiento y las vistas', () {
      final guest = Notebook()
        ..saveJob(job({}))
        ..track(job({}), 'Entrevista')
        ..views.add('1');
      final own = Notebook('ana')..merge(guest);
      expect(own.saved, isEmpty);
      expect(own.steps['1'], 'Entrevista');
      expect(own.views, {'1'});
    });
  });

  group('Seguimiento local', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'guardados, búsqueda y estado se recuperan tras volver a abrir',
      () async {
        final job = Job(vacancy('1'));
        final original = Notebook("ana")
          ..saveJob(job)
          ..track(job, 'Postulado')
          ..track(job, 'Entrevista');
        original.searches.add({'query': 'Datos', 'city': 'Medellín'});
        expect(await original.store(), isTrue);
        final notebook = Notebook("ana");
        expect(await notebook.restore(), isTrue);
        expect(notebook.saved.keys, ['1']);
        expect(notebook.applied.keys, ['1']);
        expect(notebook.steps['1'], 'Entrevista');
        expect(notebook.searches.single['city'], 'Medellín');
        notebook.saveJob(job);
        expect(notebook.saved, isEmpty);
        expect(notebook.applied, isNotEmpty);
        notebook.track(job, '');
        expect(notebook.applied, isEmpty);
        expect(notebook.steps, isEmpty);
      },
    );

    test(
      'el historial conserva el orden y evita duplicados al reabrir',
      () async {
        final book = Notebook()
          ..recordView(Job(vacancy('1')))
          ..recordView(Job(vacancy('2')))
          ..recordView(Job(vacancy('1')));
        expect(await book.store(), isTrue);
        final restored = Notebook();
        expect(await restored.restore(), isTrue);
        expect(restored.history.keys.toList(), ['2', '1']);
        expect(restored.views, {'1', '2'});
        final profile = Notebook('ana')..merge(restored);
        expect(profile.history.keys.toList(), ['2', '1']);
        for (var i = 3; i <= Notebook.historyLimit + 2; i++) {
          profile.recordView(Job(vacancy('$i')));
        }
        expect(profile.history.length, Notebook.historyLimit);
        expect(profile.history.keys.first, '3');
        expect(profile.views.contains('1'), isTrue);
      },
    );

    test('descarta ofertas locales sin enlaces válidos', () async {
      final data = jsonEncode({
        'saved': [
          vacancy('1', {
            'links': [
              {'url': 'https://otro.example'},
            ],
          }),
        ],
        'applied': [],
        'steps': {},
        'searches': [],
      });
      SharedPreferences.setMockInitialValues({Notebook.key: data});
      final notebook = Notebook();
      expect(await notebook.restore(), isTrue);
      expect(notebook.saved, isEmpty);
    });

    test('informa una copia dañada sin bloquear el inicio', () async {
      SharedPreferences.setMockInitialValues({Notebook.key: 'texto inválido'});
      expect(await Notebook().restore(), isFalse);
    });
  });
}
