import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
    await tester.pumpWidget(Camello(api: api));
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('Detalle, salario, guardado y seguimiento de postulación', (
    tester,
  ) async {
    await start(tester, 1366);
    expect(find.text('2 ofertas'), findsOneWidget);
    await tap(tester, find.byType(JobCard));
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
  testWidgets('Repetir una búsqueda con filtros y consultar fuentes', (
    tester,
  ) async {
    final api = await start(tester, 1280);
    await tester.enterText(find.byType(TextField).first, 'laboratorio');
    await tester.enterText(find.byType(TextField).last, 'Barranquilla');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Híbrido'));
    expect(find.text('1 oferta'), findsOneWidget);
    await tap(tester, find.text('Guardar búsqueda'));
    await tap(tester, find.text('Mis búsquedas'));
    await tap(tester, find.text('laboratorio'));
    expect(find.text('1 oferta'), findsOneWidget);
    expect(api.queries.last, {
      'q': 'laboratorio',
      'city': 'Barranquilla',
      'page': '1',
    });
    await tap(tester, find.text('Fuentes'));
    expect(find.text('Fuentes de empleo'), findsOneWidget);
  });
  testWidgets('Comparador y eliminación de selección', (tester) async {
    await start(tester, 1366);
    await tap(tester, find.text('Comparar'));
    await tap(tester, find.text('Comparar'));
    await tap(tester, find.text('Comparar'));
    expect(find.text('Comparar ofertas'), findsOneWidget);
    await tap(tester, find.byTooltip('Cerrar'));
    await tap(tester, find.byTooltip('Vaciar comparación'));
    expect(find.text('Comparar'), findsNWidgets(2));
  });
  for (final width in [320.0, 390.0, 768.0, 920.0, 1065.0]) {
    testWidgets('Ofertas y panel de detalle a $width px', (tester) async {
      await start(tester, width);
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('Auxiliar de laboratorio 1'));
      expect(find.text('Detalle de la oferta'), findsOneWidget);
      await tap(tester, find.byTooltip('Cerrar'));
      if (width < 920) {
        await tap(tester, find.text('Filtros'));
        await tap(
          tester,
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Presencial'),
          ),
        );
        await tap(tester, find.text('Ver 1 oferta'));
        expect(find.byType(JobCard), findsOneWidget);
      }
    });
  }
}
