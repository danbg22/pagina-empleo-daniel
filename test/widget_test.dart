import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/entry.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalApi implements JobApi {
  final List<Map<String, String>> queries = [];
  @override
  Future<Json> get(String path, [Map<String, String>? args]) async {
    if (path.startsWith('/api/detail/')) {
      return {
        'description': 'Toma de muestras',
        'salaryMin': 2500000,
        'salaryMax': 3000000,
        'currency': 'COP',
      };
    }
    queries.add(args!);
    return {
      if (args['q'] == 'seguridad y salud para el trabajo')
        'interpretation': 'SST y salud ocupacional',
      'date': '2026-12-15',
      'more': false,
      'sources': [
        {'name': 'SmartRecruiters', 'count': 2, 'status': 'ok'},
      ],
      'jobs': [
        for (final id in ['1', '2'])
          {
            'id': id,
            'title': 'Auxiliar de laboratorio $id',
            'company': 'Empresa de ejemplo',
            'location': 'Barranquilla',
            'source': 'SmartRecruiters',
            'publisher': 'SmartRecruiters',
            'mode': id == '1' ? 'Presencial' : 'Híbrido',
            'contract': 'Tiempo completo',
            'skills': ['Laboratorio', 'Calidad'],
            'published': '2026-12-14',
            'expires': '2026-12-20',
            'links': [
              {
                'publisher': 'SmartRecruiters',
                'url': 'https://jobs.smartrecruiters.com/SGS/$id',
              },
            ],
          },
      ],
    };
  }
}

class GuestApi extends LocalApi {
  @override
  Future<Json> get(String path, [Map<String, String>? args]) async =>
      path == '/api/session'
      ? {'storage': 'Local', 'user': null}
      : super.get(path, args);
}

class TestAccount extends Account {
  TestAccount(super.api) {
    accept({
      'storage': 'Local',
      'user': {'uid': 'test', 'name': 'Prueba', 'views': []},
    });
  }

  @override
  Future<Json> post(String action, Json data) async => {};
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Plus Jakarta Sans')
      ..addFont(rootBundle.load('assets/PlusJakartaSans.ttf'));
    await font.load();
  });

  Future<LocalApi> start(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final api = LocalApi();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('es', 'CO'),
        supportedLocales: const [Locale('es', 'CO')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: camelloTheme(),
        home: Home(
          api: api,
          account: TestAccount(api),
          logout: () async {},
          openProfile: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
    });
    return api;
  }

  testWidgets('La consulta natural llega íntegra y se explica en móvil', (
    tester,
  ) async {
    final api = await start(tester, 320);
    final input = find.byKey(const ValueKey('career'));
    expect(tester.widget<TextField>(input).maxLength, 200);
    const query = 'seguridad y salud para el trabajo';
    await tester.enterText(input, query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(api.queries.last['q'], query);
    expect(find.text('SST y salud ocupacional'), findsOneWidget);
  });

  testWidgets('Detalle, salario, guardado y seguimiento de postulación', (
    tester,
  ) async {
    await start(tester, 1366);
    expect(find.text('2 ofertas'), findsOneWidget);
    await tap(tester, find.text('Ver oferta'));
    expect(find.text('Toma de muestras'), findsOneWidget);
    expect(find.text(r'$2.500.000 – $3.000.000'), findsWidgets);
    await tap(
      tester,
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byTooltip('Guardar empleo'),
      ),
    );
    await tap(tester, find.text('Entrevista'));
    await tap(tester, find.byTooltip('Cerrar'));
    await tap(tester, find.text('Guardados'));
    expect(find.byType(JobCard), findsOneWidget);
    await tap(tester, find.text('Postulaciones'));
    expect(find.text('Entrevista'), findsOneWidget);
    expect(find.text(r'$2.500.000 – $3.000.000'), findsOneWidget);
  });
  testWidgets('Repetir una búsqueda con filtros desde Guardados', (
    tester,
  ) async {
    final api = await start(tester, 1280);
    await tap(tester, find.byKey(const ValueKey('career')));
    await tester.enterText(find.byKey(const ValueKey('career')), 'laboratorio');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Elegir ciudad'));
    await tap(
      tester,
      find.widgetWithText(PopupMenuItem<String>, 'Barranquilla'),
    );
    await tap(tester, find.byKey(const ValueKey('filter-more')));
    await tap(tester, find.byKey(const ValueKey('option-mode-Híbrido')));
    await tap(tester, find.text('Ver 1 oferta'));
    expect(find.text('1 oferta'), findsOneWidget);
    await tap(tester, find.text('Guardar búsqueda'));
    await tap(tester, find.text('Guardados'));
    await tap(tester, find.text('Búsquedas guardadas (1)'));
    await tap(tester, find.text('laboratorio'));
    expect(find.text('1 oferta'), findsOneWidget);
    expect(api.queries.last, {
      'q': 'laboratorio',
      'city': 'Barranquilla',
      'page': '1',
    });
    expect(find.textContaining('Buscar también'), findsNothing);
  });

  testWidgets('Información del catálogo y opciones del perfil', (tester) async {
    await start(tester, 1280);
    expect(find.text('Fuentes'), findsNothing);
    await tap(tester, find.byTooltip('Acerca del catálogo'));
    expect(find.textContaining('cada 5 minutos'), findsOneWidget);
    await tap(tester, find.byTooltip('Cerrar'));
    await tap(tester, find.byTooltip('Mi perfil'));
    expect(find.text('Cerrar sesión'), findsOneWidget);
  });

  testWidgets('Recomendaciones y menú de búsqueda', (tester) async {
    await start(tester, 1280);
    await tap(tester, find.byTooltip('Más opciones'));
    expect(find.text('Opciones de búsqueda'), findsOneWidget);
    await tap(tester, find.text('Todas'));
    await tester.enterText(find.byKey(const ValueKey('career')), 'laboratorio');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Ofertas para mí'));
    expect(find.textContaining('tus búsquedas más recientes'), findsOneWidget);
    expect(find.byType(JobCard), findsNWidgets(2));
  });
  testWidgets('Las preferencias consultan y explican ofertas afines', (
    tester,
  ) async {
    final api = await start(tester, 1280);
    await tap(tester, find.text('Ofertas para mí'));
    await tap(tester, find.byKey(const ValueKey('preferences')));
    await tap(tester, find.byKey(const ValueKey('me-Laboratorio')));
    await tap(tester, find.byKey(const ValueKey('me-Calidad')));
    await tap(tester, find.text('Ver ofertas para mí'));
    expect(api.queries.map((q) => q['q']), containsAll(['Laboratorio']));
    expect(find.text('Editar preferencias'), findsOneWidget);
    expect(find.byType(JobCard), findsNWidgets(2));
    expect(find.textContaining('Menciona Laboratorio'), findsWidgets);
  });
  for (final width in [320.0, 1280.0]) {
    testWidgets('Los avisos piden preferencias y se configuran a $width', (
      tester,
    ) async {
      await start(tester, width);
      await tap(tester, find.byKey(const ValueKey('alerts')));
      await tap(tester, find.text('Personalizar con mi perfil'));
      await tap(tester, find.byKey(const ValueKey('me-Laboratorio')));
      await tap(tester, find.byKey(const ValueKey('me-Calidad')));
      await tap(tester, find.text('Ver ofertas para mí'));
      await tap(tester, find.byKey(const ValueKey('alerts')));
      expect(find.textContaining('Aún no hay novedades'), findsOneWidget);
      await tap(tester, find.text('Apagados'));
      expect(find.text('Los avisos están apagados.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Oculta una oferta y permite recuperarla', (tester) async {
    await start(tester, 1280);
    final before = tester.widgetList(find.byType(JobCard)).length;
    await tap(tester, find.text('Ver oferta').first);
    await tap(tester, find.byKey(const ValueKey('hide')));
    expect(find.byType(JobCard), findsNWidgets(before - 1));
    await tap(tester, find.text('Historial'));
    await tap(tester, find.textContaining('Volver a mostrar'));
    await tap(tester, find.text('Buscar empleo'));
    expect(find.byType(JobCard), findsNWidgets(before));
  });
  testWidgets('Marca las ofertas abiertas y las añade al historial', (
    tester,
  ) async {
    await start(tester, 1280);
    await tap(tester, find.text('Auxiliar de laboratorio 2'));
    await tap(tester, find.byTooltip('Cerrar'));
    expect(find.text('Vista'), findsOneWidget);
    expect(tester.widget<JobCard>(find.byType(JobCard).last).viewed, isTrue);
    expect(tester.widget<JobCard>(find.byType(JobCard).first).viewed, isFalse);
    await tap(tester, find.text('Historial'));
    expect(find.byType(JobCard), findsOneWidget);
    expect(find.text('Auxiliar de laboratorio 2'), findsOneWidget);
  });
  testWidgets('Comparador y eliminación de selección', (tester) async {
    await start(tester, 1366);
    await tap(
      tester,
      find.descendant(
        of: find.byType(JobCard).first,
        matching: find.text('Comparar'),
      ),
    );
    await tap(
      tester,
      find.descendant(
        of: find.byType(JobCard).last,
        matching: find.text('Comparar'),
      ),
    );
    await tap(tester, find.widgetWithText(FilledButton, 'Comparar'));
    expect(find.text('Comparar ofertas'), findsOneWidget);
    await tap(tester, find.byTooltip('Cerrar'));
    await tap(tester, find.byTooltip('Vaciar comparación'));
    expect(find.text('Comparar'), findsNWidgets(2));
  });
  testWidgets('Las prácticas se consultan aparte', (tester) async {
    final api = await start(tester, 1280);
    await tap(tester, find.byKey(const ValueKey('filter-practice')));
    expect(api.queries.last['practices'], '1');
    await tap(tester, find.byKey(const ValueKey('filter-practice')));
    expect(api.queries.last.containsKey('practices'), isFalse);
  });
  testWidgets('Se entra sin registro y el perfil se ofrece al guardar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final api = GuestApi();
    await tester.pumpWidget(Camello(api: api));
    await tester.pump(const Duration(seconds: 1));
    // La portada tiene una animación continua, así que no se espera a que pare.
    await tester.tap(find.text('Iniciar mi búsqueda'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(JobCard), findsWidgets);
    // La portada ya descargó el catálogo. No se pide de nuevo al entrar.
    expect(api.queries.length, 1);
    expect(find.text('Crea tu perfil'), findsNothing);
    await tap(tester, find.byTooltip('Mi perfil'));
    expect(find.text('Crear perfil'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await tester.tapAt(const Offset(20, 380));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Guardar empleo'));
    expect(find.text('Ingresa para guardar ofertas.'), findsOneWidget);
    await tap(tester, find.text('Ingresar'));
    await tap(tester, find.text('Crear una cuenta'));
    expect(find.textContaining('Cédula'), findsNothing);
    expect(find.textContaining('huella protegida'), findsNothing);
    expect(find.text('Profesión (opcional)'), findsOneWidget);
    expect(find.text('Crea tu perfil'), findsOneWidget);
    await tap(tester, find.text('Volver'));
    await tap(tester, find.text('Guardados'));
    expect(find.byType(JobCard), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final width in [320.0, 390.0, 768.0, 920.0, 1065.0]) {
    testWidgets('Ofertas y panel de detalle a $width px', (tester) async {
      await start(tester, width);
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Auxiliar de laboratorio 1'));
      expect(find.text('Detalle de la oferta'), findsOneWidget);
      await tap(tester, find.byTooltip('Cerrar'));
      await tap(tester, find.byKey(const ValueKey('filter-more')));
      await tap(tester, find.byKey(const ValueKey('option-mode-Presencial')));
      await tap(tester, find.text('Ver 1 oferta'));
      expect(find.byType(JobCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
