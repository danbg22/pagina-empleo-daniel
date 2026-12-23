import 'package:empleo_colombia/alerts.dart';
import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/linkedin.dart';
import 'package:empleo_colombia/match.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final today = DateTime(2026, 12, 23);
final now = DateTime(2026, 12, 23, 8);

Job job(String id, [Json changes = const {}]) => Job({
  'id': id,
  'title': 'Ingeniero $id',
  'company': 'Empresa',
  'location': 'Bucaramanga',
  'publisher': 'Computrabajo',
  'published': '2026-12-22',
  'experience': '0 meses reportados',
  'careers': ['Ingeniería Mecatrónica'],
  'skills': ['PLC'],
  'links': [
    {
      'publisher': 'SmartRecruiters',
      'url': 'https://jobs.smartrecruiters.com/SGS/123',
    },
  ],
  ...changes,
});

final me = MatchProfile(
  career: 'Ingeniería Mecatrónica',
  stages: {finished},
  city: 'Bucaramanga',
  skills: {'PLC', 'SCADA'},
);

List<Fit> found(List<Job> jobs) => rankFor(jobs, me, today);

void main() {
  setUpAll(() => initializeDateFormatting('es_CO'));

  test('la primera revisión no avisa y las siguientes solo lo nuevo', () {
    final alerts = Alerts();
    expect(alerts.due(now), isTrue);
    expect(alerts.review(found([job('1')]), now, today), isEmpty);
    expect(alerts.due(now.add(const Duration(minutes: 59))), isFalse);
    expect(alerts.due(now.add(const Duration(minutes: 60))), isTrue);
    final news = alerts.review(found([job('1'), job('2')]), now, today);
    expect(news.map((e) => e.job.id), ['2']);
    expect(alerts.unread, {'2'});
    expect(alerts.review(found([job('1'), job('2')]), now, today), isEmpty);
    alerts.every = 0;
    expect(alerts.due(now.add(const Duration(days: 3))), isFalse);
  });

  test('no avisa de requisitos lejanos ni de publicaciones antiguas', () {
    final alerts = Alerts()..review(const [], now, today);
    final news = alerts.review(
      found([
        job('5 años', {'experience': '5 años'}),
        job('un año', {'experience': '1 año'}),
        job('conte', {
          'requires': ['Matrícula CONTE o CONALTEL'],
        }),
        job('vieja', {'published': '2026-12-10'}),
        job('x', {'title': 'Coordinador de mantenimiento'}),
        job('y', {'title': 'Supervisor de planta'}),
        job('z', {'title': 'Finnish Tech Tester'}),
        job('seis', {'experience': '6 meses'}),
      ]),
      now,
      today,
    );
    expect(news.map((e) => e.job.id), ['seis']);
  });

  test('conserva la bandeja y su configuración', () {
    final alerts = Alerts()
      ..every = 240
      ..level = 70
      ..review(const [], now, today)
      ..review(found([job('9')]), now, today);
    final copy = Alerts(alerts.toJson());
    expect(copy.toJson(), alerts.toJson());
    expect((copy.every, copy.level, copy.inbox.length), (240, 70, 1));
    copy.restart();
    expect(copy.review(found([job('10')]), now, today), isEmpty);
    final broken = Alerts({
      'every': 7,
      'level': 'x',
      'unread': ['nada'],
    });
    expect((broken.every, broken.level, broken.unread.length), (60, 50, 0));
  });

  test('arma la búsqueda de LinkedIn con las preferencias', () {
    final uri = linkedInSearches(me).first.$2;
    expect(uri.host, 'www.linkedin.com');
    expect(uri.queryParameters['keywords'], 'Ingeniería Mecatrónica');
    expect(uri.queryParameters['location'], 'Bucaramanga, Colombia');
    expect(uri.queryParameters['f_E'], '1,2,3');
    final expert = MatchProfile(experience: '3 años o más');
    expect(
      linkedInSearch('x', expert).queryParameters.containsKey('f_E'),
      isFalse,
    );
  });

  test('reconoce enlaces de ofertas y rechaza los demás', () {
    final offer = linkedInOffer(
      'Mira: https://co.linkedin.com/jobs/view/ingeniero-de-datos-at-empresa-uno-4123456789?trk=x',
    )!;
    expect(
      (offer.number, offer.title, offer.company),
      ('4123456789', 'Ingeniero de datos', 'Empresa uno'),
    );
    expect(
      linkedInOffer(
        'https://www.linkedin.com/jobs/search/?currentJobId=4123456789',
      )!.number,
      '4123456789',
    );
    for (final text in [
      'https://www.linkedin.com/in/persona',
      'https://linkedin.com.ejemplo.invalid/jobs/view/4123456789',
      'https://lnkd.in/abc',
      'hola',
    ]) {
      expect(linkedInOffer(text), isNull, reason: text);
    }
    final added = linkedInJob(
      '4123456789',
      title: 'Cargo',
      company: '',
      city: '',
      today: today,
    );
    expect(added.id, hasLength(24));
    expect(added.links, hasLength(1));
  });

  for (final width in [320.0, 900.0]) {
    testWidgets('Agrega una oferta de LinkedIn a $width', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      (Job, bool)? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: camelloTheme(),
          home: Scaffold(
            body: LinkedInPanel(
              profile: me,
              today: today,
              save: (job, applied) => saved = (job, applied),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tap('Guardar oferta');
      expect(find.text('Pega primero el enlace de la oferta.'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('li-link')),
        'https://www.linkedin.com/jobs/view/analista-at-empresa-4123456789',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tap('Ya me postulé');
      expect((saved!.$1.title, saved!.$2), ('Analista', true));
    });
  }
}
