import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/origin_filters.dart';
import 'package:empleo_colombia/design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Job listing(String company, String portal, String mode) => Job({
  'company': company,
  'mode': mode,
  'links': [
    for (var i = 0; i < 2; i++)
      {
        'publisher': portal,
        'url': switch (portal) {
          'Cerrejón' =>
            'https://career4.successfactors.com/sfcareer/jobreqcareer?jobId=$i&company=CerrejonProd',
          'Lever' =>
            'https://jobs.lever.co/aleph/00000000-0000-4000-9000-00000000000$i',
          _ => 'https://www.magneto365.com/co/empleos/$i',
        },
      },
  ],
});
void main() {
  final jobs = [
    listing('Cerrejón', 'Cerrejón', 'Presencial'),
    listing('Drummond', 'Lever', 'Remoto'),
    listing('Empresa no informada', 'Magneto', 'Presencial'),
  ];
  test(
    'Cuenta ofertas únicas y combina empresas y portales con los demás filtros',
    () {
      final filters = Filters();
      final options = originOptions(jobs, filters);
      expect(options.length, 4);
      expect(options.every((o) => o.count == 1), isTrue);
      filters.toggle('company', 'Drummond');
      filters.toggle('publisher', 'Magneto');
      expect(jobs.where(filters.acceptsOrigin), [jobs[1], jobs[2]]);
      filters.toggle('mode', 'Remoto');
      final saved = Filters(filters.toJson());
      expect(jobs.where((j) => saved.matches(j, DateTime(2026, 12, 22))), [
        jobs[1],
      ]);
      expect(originOptions([], saved).map((o) => o.count), [0, 0]);
    },
  );
  testWidgets(
    'El mosaico ordena de izquierda a derecha sin distinguir tildes',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final filters = Filters();
      await tester.pumpWidget(
        MaterialApp(
          theme: camelloTheme(),
          home: Scaffold(
            body: OriginFilters(
              options: originOptions([
                ...jobs,
                listing('Ágil', 'Lever', 'Remoto'),
              ], filters),
              filters: filters,
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('all-origins')));
      await tester.pumpAndSettle();
      Offset pos(String label) => tester.getTopLeft(
        find.descendant(of: find.byType(GridView), matching: find.text(label)),
      );
      expect(pos('Ágil').dx, lessThan(pos('Cerrejón').dx));
      expect(pos('Cerrejón').dx, lessThan(pos('Drummond').dx));
      expect(pos('Lever').dy, greaterThan(pos('Drummond').dy));
      expect(pos('Lever').dx, lessThan(pos('Magneto').dx));
    },
  );
  testWidgets(
    'Permite elegir, buscar sin tildes y quitar las opciones en móvil',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final filters = Filters();
      await tester.pumpWidget(
        MaterialApp(
          theme: camelloTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, refresh) => OriginFilters(
                options: originOptions(jobs, filters),
                filters: filters,
                onChanged: () => refresh(() {}),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Magneto'));
      await tester.pumpAndSettle();
      expect(jobs.where(filters.acceptsOrigin), [jobs.last]);
      await tester.tap(find.byKey(const ValueKey('all-origins')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'cerrejon');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Cerrejón'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(filters.count, 2);
      await tester.tap(find.byTooltip('Quitar empresas y portales'));
      await tester.pumpAndSettle();
      expect(filters.count, 0);
    },
  );
}
