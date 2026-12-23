import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/discovery.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final examples = [
  Job({
    'title': 'Practicante',
    'practice': 'Práctica o pasantía',
    'mode': 'Remoto',
    'category':
        'Actividades de atención de la salud humana y de asistencia social',
    'links': [
      {
        'publisher': 'Lever',
        'url':
            'https://jobs.lever.co/aleph/00000000-0000-4000-9000-000000000001',
      },
      {
        'publisher': 'Magneto',
        'url': 'https://www.magneto365.com/co/empleos/1',
      },
    ],
  }),
  Job({'mode': 'Remoto', 'links': []}),
  Job({'mode': 'Presencial', 'links': []}),
];

Future<void> show(
  WidgetTester tester,
  Filters filters, {
  double width = 1200,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 880);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: camelloTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: StatefulBuilder(
            builder: (_, setState) => DiscoveryFilters(
              jobs: examples,
              filters: filters,
              onChanged: () => setState(() {}),
              count: () => examples
                  .where((j) => filters.matches(j, DateTime(2026, 12, 21)))
                  .length,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder chip(String field) => find.byKey(ValueKey('filter-$field'));
Finder option(String field, String value) =>
    find.byKey(ValueKey('option-$field-$value'));

void main() {
  testWidgets('Los filtros rápidos se activan y se quitan con un toque', (
    tester,
  ) async {
    final filters = Filters();
    await show(tester, filters);
    for (final key in ['practice', 'experience', 'mode']) {
      await tap(tester, chip(key));
    }
    expect(filters.toJson(), {
      'practice': [practiceFilter],
      'experience': [noExperience],
      'mode': ['Remoto'],
    });
    await tap(tester, chip('mode'));
    expect(filters.count, 2);
    await tap(tester, find.text('Limpiar filtros'));
    expect(filters.count, 0);
  });

  testWidgets('Salario y fecha admiten una sola opción', (tester) async {
    final filters = Filters();
    await show(tester, filters, width: 320);
    await tap(tester, chip('salary'));
    await tap(tester, option('salary', 'Desde 2 millones'));
    await tap(tester, chip('salary'));
    await tap(tester, option('salary', 'Desde 5 millones'));
    expect(filters.selected['salary'], {'Desde 5 millones'});
    await tap(tester, chip('published'));
    await tap(tester, option('published', 'Hoy'));
    await tap(tester, chip('published'));
    await tap(tester, find.text('Cualquiera'));
    expect(filters.selected.keys, ['salary']);
  });

  testWidgets('El panel cuenta ofertas y muestra lo elegido afuera', (
    tester,
  ) async {
    final filters = Filters();
    await show(tester, filters);
    await tap(tester, chip('more'));
    expect(find.text('Remoto  2'), findsOneWidget);
    expect(find.text('Lever  1'), findsOneWidget);
    expect(find.text('Ver 3 ofertas'), findsOneWidget);
    await tap(tester, option('category', 'Salud'));
    await tap(tester, option('mode', 'Presencial'));
    expect(find.text('Sin coincidencias'), findsOneWidget);
    await tap(tester, option('mode', 'Presencial'));
    await tap(tester, find.text('Ver 1 oferta'));
    expect(find.text('Más filtros · 1'), findsOneWidget);
    await tap(tester, find.byTooltip('Quitar Salud'));
    expect(filters.count, 0);
  });

  testWidgets('Admite texto ampliado en pantallas pequeñas', (tester) async {
    await show(tester, Filters(), width: 320, scale: 1.65);
    await tap(tester, chip('more'));
    expect(tester.takeException(), isNull);
  });
}
