/// Búsquedas externas. Los portales reciben datos solo cuando se abre un enlace.
/// El Servicio Público de Empleo ofrece el acceso de personas sin parámetros.
Map<String, Uri> portalLinks(String query, String city) {
  final term = query.trim();
  final place = city.split(',').first.trim();
  final cargo = _slug(term);
  final municipio = switch (_slug(place)) {
    'bogota-d-c' || 'bogota-dc' => 'bogota',
    'cartagena-de-indias' => 'cartagena',
    'colombia' => '',
    final other => other,
  };
  final ctCity = switch (municipio) {
    'bogota' => 'bogota-dc',
    'cartagena' => 'cartagena-de-indias',
    _ => municipio,
  };
  final ctPath = cargo.isEmpty
      ? (ctCity.isEmpty ? '/offersgrid/search' : '/empleos-en-$ctCity')
      : '/trabajo-de-$cargo${ctCity.isEmpty ? '' : '-en-$ctCity'}';
  final magnetoLocation = _magnetoCities[municipio];

  return {
    'LinkedIn': Uri.https('www.linkedin.com', '/jobs/search/', {
      if (term.isNotEmpty) 'keywords': term,
      'location': municipio.isEmpty ? 'Colombia' : '$place, Colombia',
    }),
    'Computrabajo': Uri.https('co.computrabajo.com', ctPath),
    'Magneto': Uri.https(
      'www.magneto365.com',
      [
        '/co/trabajos/buscar',
        if (magnetoLocation != null) 'loc-$magnetoLocation',
        // En otras ciudades, incluir el municipio en el texto de búsqueda.
        if (cargo.isNotEmpty ||
            (magnetoLocation == null && municipio.isNotEmpty))
          [
            if (cargo.isNotEmpty) cargo,
            if (magnetoLocation == null && municipio.isNotEmpty) municipio,
          ].join('-'),
      ].join('/'),
    ),
    'elempleo.com': Uri.https(
      'www.elempleo.com',
      [
        '/co/ofertas-empleo',
        if (municipio.isNotEmpty) municipio,
        if (cargo.isNotEmpty) 'trabajo-$cargo',
      ].join('/'),
    ),
    'Indeed': Uri.https('co.indeed.com', '/jobs', {
      if (term.isNotEmpty) 'q': term,
      if (municipio.isNotEmpty) 'l': place,
    }),
    'Servicio Público de Empleo': Uri.https(
      'personas.serviciodeempleo.gov.co',
      '/',
    ),
  };
}

String _slug(String text) {
  const accents = {
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
  };
  return text
      .toLowerCase()
      .replaceAllMapped(RegExp('[áéíóúüñ]'), (m) => accents[m[0]]!)
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
}

// Magneto usa el nombre del departamento para desambiguar ciudades.
const _magnetoCities = {
  'bogota': 'bogota-d.c.-co',
  'medellin': 'medellin-antioquia',
  'cali': 'cali-valle-del-cauca',
  'barranquilla': 'barranquilla-atlantico',
  'cartagena': 'cartagena-bolivar',
  'bucaramanga': 'bucaramanga-santander',
  'cucuta': 'cucuta-norte-de-santander',
  'pereira': 'pereira-risaralda',
  'manizales': 'manizales-caldas',
  'armenia': 'armenia-quindio',
  'ibague': 'ibague-tolima',
  'neiva': 'neiva-huila',
  'santa-marta': 'santa-marta-magdalena',
  'villavicencio': 'villavicencio-meta',
  'pasto': 'pasto-narino',
  'monteria': 'monteria-cordoba',
  'tunja': 'tunja-boyaca',
  'popayan': 'popayan-cauca',
  'valledupar': 'valledupar-cesar',
  'sincelejo': 'sincelejo-sucre',
  'soacha': 'soacha-cundinamarca',
  'bello': 'bello-antioquia',
  'envigado': 'envigado-antioquia',
};
