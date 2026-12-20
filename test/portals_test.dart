import 'package:empleo_colombia/portals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('envía profesión y ciudad usando la ruta de cada portal', () {
    final urls = portalLinks(' Auxiliar de enfermería ', 'Bogotá, D.C.');
    expect(urls['LinkedIn']!.queryParameters, {
      'keywords': 'Auxiliar de enfermería',
      'location': 'Bogotá, Colombia',
    });
    expect(
      urls['Computrabajo']!.path,
      '/trabajo-de-auxiliar-de-enfermeria-en-bogota-dc',
    );
    expect(
      urls['Magneto']!.path,
      '/co/trabajos/buscar/loc-bogota-d.c.-co/auxiliar-de-enfermeria',
    );
    expect(
      urls['elempleo.com']!.path,
      '/co/ofertas-empleo/bogota/trabajo-auxiliar-de-enfermeria',
    );
    expect(urls['Indeed']!.queryParameters, {
      'q': 'Auxiliar de enfermería',
      'l': 'Bogotá',
    });
    expect(urls['Servicio Público de Empleo']!.hasQuery, isFalse);
  });
  test('sin filtros se abre el buscador nacional', () {
    final urls = portalLinks('   ', '');
    expect(urls['LinkedIn']!.queryParameters, {'location': 'Colombia'});
    expect(urls['Computrabajo']!.path, '/offersgrid/search');
    expect(urls['Magneto']!.path, '/co/trabajos/buscar');
    expect(urls['elempleo.com']!.path, '/co/ofertas-empleo');
    expect(urls['Indeed']!.path, '/jobs');
  });
  test('el cargo y la ciudad funcionan por separado', () {
    final city = portalLinks('', 'Medellín');
    expect(city['Computrabajo']!.path, '/empleos-en-medellin');
    expect(city['Magneto']!.path, '/co/trabajos/buscar/loc-medellin-antioquia');
    expect(city['elempleo.com']!.path, '/co/ofertas-empleo/medellin');
    final job = portalLinks('Contador', 'Colombia');
    expect(job['Computrabajo']!.path, '/trabajo-de-contador');
    expect(job['Magneto']!.path, '/co/trabajos/buscar/contador');
    expect(job['elempleo.com']!.path, '/co/ofertas-empleo/trabajo-contador');
  });
  test('la ciudad sin departamento se conserva como palabra en Magneto', () {
    final urls = portalLinks('Docente', 'Villa de Leyva');
    expect(urls['Magneto']!.path, '/co/trabajos/buscar/docente-villa-de-leyva');
  });
  test('la entrada no reemplaza el host ni inyecta rutas o parámetros', () {
    const term = 'C++ #/%../a?l=otra&x=1';
    final urls = portalLinks(term, '//example.org/@otro');
    expect(urls['Indeed']!.queryParameters, {
      'q': term,
      'l': '//example.org/@otro',
    });
    expect(urls['LinkedIn']!.queryParameters.keys, ['keywords', 'location']);
    final base = portalLinks('', '');
    for (final entry in urls.entries) {
      expect(entry.value.scheme, 'https');
      expect(entry.value.host, base[entry.key]!.host);
      expect(entry.value.hasFragment, isFalse);
      expect(entry.value.pathSegments, isNot(contains('..')));
    }
  });
}
