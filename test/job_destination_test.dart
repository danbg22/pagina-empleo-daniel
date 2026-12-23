import 'package:empleo_colombia/jobs.dart';
import 'package:empleo_colombia/portals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const spe =
      'https://personas.serviciodeempleo.gov.co/detalle_oferta.aspx?sede_id=4&proceso_id=3&dep_id=03';
  const form =
      'https://tpjobs.typeform.com/MED-ESP?utm_source=tpjobs&utm_term=salud';
  const job = 'https://www.magneto365.com/co/empleos/tecnico-3';

  test('Se mantienen las rutas de detalle de los conectores', () {
    for (final entry in {
      'Servicio Público de Empleo': spe,
      'Teleperformance': form,
      'Magneto': job,
      'Computrabajo':
          'https://co.computrabajo.com/ofertas-de-trabajo/oferta-123',
      'elempleo.com':
          'https://www.elempleo.com/co/ofertas-trabajo/T%C3%A9cnico-3',
      'Greenhouse': 'https://job-boards.greenhouse.io/clara/jobs/456',
      'LinkedIn': 'https://www.linkedin.com/jobs/view/cargo-123',
      'Hire Hangar':
          'https://jobs.ashbyhq.com/hirehangar/00000000-0000-4000-9000-000000000001',
      'Jooble': 'https://co.jooble.org/desc/-812345678901',
      'Nu Colombia':
          'https://jobs.ashbyhq.com/nubank/00000000-0000-4000-9000-000000000001',
    }.entries) {
      expect(
        jobDestination(entry.value, publisher: entry.key)?.toString(),
        entry.value,
      );
    }
  });

  test(
    'Restringe los destinos al portal, ruta y parámetros de la publicación',
    () {
      for (final address in [
        ...portalLinks('operario', 'Cali').values.map((u) => u.toString()),
        '$job?pagina=1',
        '$job#seccion',
        '$job/../otra',
        '$job/%2F',
        '$job/%FF',
        '$spe&sede_id=5',
        '$form&utm_term=otro',
        '$form&extra=1',
        'https://jobs.smartrecruiters.com/SGS/home',
        'https://jobs.lever.co/aleph',
        'https://job-boards.greenhouse.io/clara/jobs',
        'https://www.linkedin.com/jobs/view/123?otra=1',
      ]) {
        expect(allowedJobUrl(address), isFalse, reason: address);
      }
      expect(jobDestination(job, publisher: 'LinkedIn'), isNull);
    },
  );

  test('No ofrece enlaces dañados ni cambia el destino tras su validación', () {
    final original = {'url': job, 'publisher': 'Magneto'};
    final row = Job({
      'links': [
        null,
        {},
        {'publisher': 'Magneto', 'url': 12},
        original,
      ],
    });
    expect(row.links.single['url'], job);
    original['url'] = 'https://otro.example/';
    expect(row.links.single['url'], job);
    expect(() => row.links.single.clear(), throwsUnsupportedError);
    expect(Job({'links': false}).links, isEmpty);
  });
}
