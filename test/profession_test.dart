import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/match.dart';
import 'package:empleo_colombia/profession_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'El catálogo busca palabras sin tildes y admite variantes femeninas',
    () async {
      final index = await ProfessionIndex.load();
      expect(index.entries.length, greaterThan(26000));
      expect(index.entries.values.every((s) => s.runes.length <= 256), isTrue);
      expect(
        index.search('auxiliar enfermeria'),
        contains('Auxiliar en enfermería'),
      );
      expect(index.search('abogada').first, 'Abogada');
    },
  );
  test('Profesión libre e identificación de carreras no ambiguas', () {
    expect(
      careerForProfession('Ingeniera de sistemas'),
      'Ingeniería de Sistemas',
    );
    expect(careerForProfession('SST'), 'Seguridad y Salud en el Trabajo');
    expect(careerForProfession('Ingeniero'), '');
    final jobs = [
      Job({
        'id': '1',
        'title': 'Asesor',
        'careers': ['Derecho'],
      }),
      Job({'id': '2', 'title': 'Abogado laboral'}),
      Job({'id': '3', 'title': 'Ingeniero civil'}),
    ];
    expect(recommended(jobs, [], 'Abogada', DateTime(2026)).map((j) => j.id), [
      '2',
      '1',
    ]);
    expect(
      recommended(jobs, [], 'Ingeniera de sistemas', DateTime(2026)),
      isEmpty,
    );
  });
  testWidgets('Otra permite escribir un oficio y quitarlo', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfessionPicker(controller: controller, onChanged: () {}),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.runAsync(ProfessionIndex.load);
    await tap(find.byTooltip('Elegir profesión'));
    await tester.enterText(find.byType(TextField).last, 'otra');
    await tester.pumpAndSettle();
    await tap(find.text('Otra'));
    await tester.enterText(find.byType(TextField).last, 'Diseñadora de sonido');
    await tester.pumpAndSettle();
    await tap(find.text('Usar profesión'));
    expect(controller.text, 'Diseñadora de sonido');
    await tap(find.byTooltip('Elegir profesión'));
    await tap(find.text('Quitar'));
    expect(controller.text, isEmpty);
  });
}
