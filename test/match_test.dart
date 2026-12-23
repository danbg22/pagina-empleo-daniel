import 'package:empleo_colombia/for_me.dart';
import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/match.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final today = DateTime(2026, 12, 22);

Job job(String title, [Json changes = const {}]) => Job({
  'id': title,
  'title': title,
  'company': 'Empresa no informada',
  'location': 'Bogotá',
  'publisher': 'Computrabajo',
  'published': '2026-12-20',
  'experience': '0 meses reportados',
  'education': 'Universitario',
  'links': [],
  ...changes,
});

MatchProfile profile() => MatchProfile(
  career: 'Ingeniería Mecatrónica',
  stages: {finished, postgraduate},
  city: 'Bucaramanga',
  skills: {'PLC', 'SCADA', 'Python', 'Excel', 'Inglés'},
);

void main() {
  test('ordena por afinidad y explica el motivo', () {
    final found = rankFor(
      [
        job('Desarrollador', {
          'skills': ['Python'],
          'careers': ['Ingeniería de Sistemas'],
        }),
        job('Mesero'),
        job('Ingeniero de automatización', {
          'location': 'Girón',
          'careers': ['Ingeniería Mecatrónica'],
          'skills': ['PLC', 'SCADA'],
          'accepts': ['Recién graduados'],
        }),
      ],
      profile(),
      today,
    );
    expect(found.map((e) => e.job.title), [
      'Ingeniero de automatización',
      'Desarrollador',
    ]);
    expect(found.first.label, 'Muy afín');
    expect(found.first.reasons, [
      'Pide Ingeniería Mecatrónica',
      'Menciona PLC y SCADA',
      'Acepta recién graduados',
      'En Girón',
    ]);
    expect(found.first.cautions, ['Confirma si te reciben antes del grado']);
  });

  test('descarta cargos lejanos en experiencia, nivel o afinidad', () {
    final me = profile();
    final base = {
      'careers': ['Ingeniería Mecatrónica'],
    };
    expect(fit(job('Ingeniero', base), me, today), isNotNull);
    expect(
      fit(
        job('Ingeniero senior', {...base, 'experience': '5 años'}),
        me,
        today,
      ),
      isNull,
    );
    expect(
      fit(
        job('Auxiliar', {
          'skills': ['Excel', 'Inglés'],
        }),
        me,
        today,
      ),
      isNull,
    );
    expect(
      fit(job('Ingeniero para personas con discapacidad', base), me, today),
      isNull,
    );
    expect(
      fit(job('Ingeniero', {...base, 'expires': '2026-12-01'}), me, today),
      isNull,
    );
    expect(
      fit(job('Ingeniero', {...base, 'experience': null}), me, today)!.cautions,
      ['No informa cuánta experiencia pide'],
    );
    expect(
      fit(
        job('Ingeniero', {...base, 'experience': 'Principiante'}),
        me,
        today,
      )!.cautions,
      isEmpty,
    );
    me.anywhere = false;
    expect(fit(job('Ingeniero', base), me, today), isNull);
    expect(
      fit(job('Ingeniero', {...base, 'mode': 'Remoto'}), me, today),
      isNotNull,
    );
  });

  test('las prácticas dependen de la situación académica', () {
    final practice = job('Practicante mecatrónico', {
      'practice': 'Práctica o pasantía',
      'careers': ['Ingeniería Mecatrónica'],
    });
    final me = profile();
    expect(
      fit(practice, me, today)!.cautions,
      contains('Pregunta si aceptan estudiantes de posgrado'),
    );
    me.practices = false;
    expect(fit(practice, me, today), isNull);
    final done = MatchProfile(
      career: 'Ingeniería Mecatrónica',
      stages: {graduated},
    );
    expect(fit(practice, done, today), isNull);
  });

  test('conserva las preferencias e ignora valores desconocidos', () {
    final copy = MatchProfile.of(profile().toJson());
    expect(copy.toJson(), profile().toJson());
    final broken = MatchProfile.of({
      'career': 'Otra',
      'stages': ['x', 3],
      'experience': 9,
      'skills': ['PLC', 'Inventada'],
    });
    expect(broken.career, '');
    expect(broken.stages, isEmpty);
    expect(broken.skills, {'PLC'});
    expect(broken.ready, isFalse);
  });

  for (final width in [320.0, 900.0]) {
    testWidgets('El formulario guarda las preferencias a $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      MatchProfile? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: camelloTheme(),
          home: Scaffold(
            body: MatchForm(
              initial: MatchProfile(),
              onSave: (value) => saved = value,
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(find.text('Elige tu carrera o dos habilidades'), findsOneWidget);
      await tap(find.byKey(const ValueKey('me-$finished')));
      await tap(find.byKey(const ValueKey('me-PLC')));
      await tap(find.byKey(const ValueKey('me-SCADA')));
      expect(tester.takeException(), isNull);
      await tap(find.text('Ver ofertas para mí'));
      expect(saved!.skills, {'PLC', 'SCADA'});
      expect(saved!.stages, {finished});
    });
  }
}
