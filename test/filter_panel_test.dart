import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/discovery.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final examples = [
  Job({
    'mode': 'Remoto',
    'category':
        'Actividades de atención de la salud humana y de asistencia social',
    'links': [
      {'publisher': 'Lever', 'url': 'https://jobs.lever.co/empresa/1'},
      {
        'publisher': 'Magneto',
        'url': 'https://www.magneto365.com/co/empleos/1',
      },
    ],
  }),
  Job({'mode': 'Remoto'}),
  Job({'mode': 'Presencial'}),
];

Future<void> panel(
  WidgetTester tester,
  Filters filters, {
  double width = 1200,
  double scale = 1,
  VoidCallback? onChange,
}) async {
  tester.view.physicalSize = Size(width, 880);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
              onChanged: () {
                onChange?.call();
                setState(() {});
              },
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
  testWidgets('Expone filtros sin desplegar listas antes del toque', (
    tester,
  ) async {
    await panel(tester, Filters());
    for (final field in filterNames.keys) {
      expect(chip(field), findsOneWidget);
    }
    expect(find.text('Remoto'), findsNothing);
    expect(find.text('Magneto'), findsNothing);
    await tap(tester, chip('contract'));
    expect(find.text('Sin datos en estas ofertas'), findsOneWidget);
    await tap(tester, find.text('Listo'));
    expect(find.text('Sin datos en estas ofertas'), findsNothing);
  });

  testWidgets('Cuenta modalidades, admite varias y limpia la selección', (
    tester,
  ) async {
    final filters = Filters();
    var changes = 0;
    await panel(tester, filters, onChange: () => changes++);
    await tap(tester, chip('mode'));
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tap(tester, option('mode', 'Remoto'));
    await tap(tester, option('mode', 'Presencial'));
    expect(filters.selected['mode'], {'Presencial', 'Remoto'});
    expect(find.byIcon(Icons.check_box_rounded), findsNWidgets(2));
    await tap(tester, find.text('Listo'));
    expect(find.text('Modalidad · 2'), findsOneWidget);
    expect(find.text('Remoto'), findsNothing);
    await tap(tester, find.text('Limpiar filtros'));
    expect(filters.count, 0);
    expect(changes, 3);
  });

  testWidgets('Escape cierra el menú y conserva el filtro', (tester) async {
    final filters = Filters();
    await panel(tester, filters, width: 768);
    await tap(tester, chip('mode'));
    await tap(tester, option('mode', 'Remoto'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Listo'), findsNothing);
    expect(filters.selected['mode'], {'Remoto'});
    await tap(tester, find.byTooltip('Quitar Modalidad'));
    expect(filters.count, 0);
  });

  testWidgets('Permite un solo intervalo salarial y hasta 7 días', (
    tester,
  ) async {
    final filters = Filters();
    await panel(tester, filters, width: 320);
    await tap(tester, chip('salary'));
    await tap(tester, option('salary', 'Desde 2 millones'));
    await tap(tester, chip('salary'));
    await tap(tester, option('salary', 'Desde 5 millones'));
    await tap(tester, chip('published'));
    expect(find.text('Últimos 30 días'), findsNothing);
    await tap(tester, option('published', 'Hoy'));
    await tap(tester, chip('published'));
    await tap(tester, option('published', 'Últimos 7 días'));
    expect(filters.selected['salary'], {'Desde 5 millones'});
    expect(filters.selected['published'], {'Últimos 7 días'});
    await tap(tester, find.byTooltip('Quitar ${filterNames['published']}'));
    expect(filters.selected.keys, ['salary']);
  });

  testWidgets(
    'Mantiene valores sin resultados y todos los portales vinculados',
    (tester) async {
      final filters = Filters({
        'mode': ['Híbrido'],
      });
      await panel(tester, filters, width: 390);
      await tap(tester, chip('mode'));
      expect(find.text('0'), findsOneWidget);
      await tap(tester, option('mode', 'Híbrido'));
      await tap(tester, find.text('Listo'));
      expect(find.text('Híbrido'), findsNothing);
      await tap(tester, chip('publisher'));
      expect(find.text('Lever'), findsOneWidget);
      await tap(tester, option('publisher', 'Magneto'));
      expect(filters.selected['publisher'], {'Magneto'});
    },
  );

  testWidgets('Admite nombres largos y texto ampliado en pantallas pequeñas', (
    tester,
  ) async {
    final filters = Filters();
    await panel(tester, filters, width: 320, scale: 1.65);
    await tap(tester, chip('category'));
    final category = examples.first.field('category');
    await tap(tester, option('category', category));
    expect(filters.selected['category'], {category});
    expect(tester.takeException(), isNull);
  });
}
