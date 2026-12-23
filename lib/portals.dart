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

// Las búsquedas de portalLinks y los destinos de postulación tienen rutas
// distintas. Solo se admiten las fichas que producen los conectores de Camello.
const _uuid = r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const _ashby = {
  'nubank': 'Nu Colombia',
  'addi': 'Addi',
  'sugarai': 'SugarAI',
  'sokin': 'Sokin',
  'pebl': 'Pebl',
  'elevenlabs': 'ElevenLabs',
  'whop': 'Whop',
  'simetrik': 'Simetrik',
  'hirehangar': 'Hire Hangar',
  'berlitz': 'Berlitz',
  'hopper': 'Hopper',
};

final _routes = <String, (String, RegExp)>{
  'personas.serviciodeempleo.gov.co': (
    'Servicio Público de Empleo',
    RegExp(
      r'^/detalle_oferta\.aspx\?sede_id=\d{1,18}&proceso_id=\d{1,18}&dep_id=\d{1,18}$',
    ),
  ),
  'jobs.smartrecruiters.com': (
    'SmartRecruiters',
    RegExp(r'^/[A-Za-z0-9]+/[0-9]{1,20}$'),
  ),
  'job-boards.greenhouse.io': (
    'Greenhouse',
    RegExp(r'^/[a-z0-9-]+/jobs/[0-9]{1,20}$'),
  ),
  'jobs.lever.co': ('Lever', RegExp('^/[a-z0-9-]+/$_uuid\$')),
  'www.linkedin.com': (
    'LinkedIn',
    RegExp(r'^/jobs/view/(?:[A-Za-z0-9-]+-)?[0-9]{1,20}$'),
  ),
  for (final host in ['jooble.org', 'co.jooble.org'])
    host: ('Jooble', RegExp(r'^/(?:desc|jdp)/-?[0-9]{5,25}$')),
  'career4.successfactors.com': (
    'Cerrejón',
    RegExp(r'^/sfcareer/jobreqcareer\?jobId=[0-9]{1,12}&company=CerrejonProd$'),
  ),
  'careers.rappi.com': ('Rappi', RegExp('^/es/careers/$_uuid\$')),
  'himalayas.app': (
    'Himalayas',
    RegExp(r'^/companies/[\w.%-]+/jobs/[\w.%-]+\?utm_source=api$'),
  ),
  'jobicy.com': ('Jobicy', RegExp(r'^/jobs/[0-9]+-[\w%-]+$')),
  for (final host in ['tpjobs.typeform.com', 'tpjobs.pro.typeform.com'])
    host: ('Teleperformance', RegExp(r'^/[A-Za-z0-9-]{1,80}\?.+$')),
  'www.magneto365.com': ('Magneto', RegExp(r'^/co/empleos/[^?]+$')),
  'co.computrabajo.com': (
    'Computrabajo',
    RegExp(r'^/ofertas-de-trabajo/[^?]+$'),
  ),
  'www.elempleo.com': (
    'elempleo.com',
    RegExp(r'^/co/(?:ofertas-trabajo|sitio-empresarial)/[^?]+$'),
  ),
};
final _ashbyPath = RegExp('^/([a-z0-9-]+)/$_uuid\$');
final _invalidRaw = RegExp(r'[\s\\#\x00-\x1f\x7f]|%(?![a-fA-F0-9]{2})');
final _detailSegment = RegExp(r"^[\p{L}\p{N}_.()+, @&'–-]+$", unicode: true);

bool _validForm(Uri uri) {
  const keys = {
    'utm_source',
    'utm_medium',
    'utm_campaign',
    'utm_content',
    'utm_id',
    'utm_term',
    'typeform-source',
  };
  final params = uri.queryParametersAll;
  return params['utm_source']?.first == 'tpjobs' &&
      (params['utm_term']?.first.isNotEmpty ?? false) &&
      params.entries.every(
        (e) =>
            keys.contains(e.key) &&
            e.value.length == 1 &&
            !RegExp(r'[:/\\<>\x00-\x1f\x7f]').hasMatch(e.value.first),
      );
}

/// Valida también las ofertas recuperadas del almacenamiento del navegador.
/// Se comprueba la ruta original antes de la normalización que realiza Uri.
Uri? jobDestination(Object? raw, {String? publisher}) {
  if (raw is! String || raw.length > 2048 || _invalidRaw.hasMatch(raw)) {
    return null;
  }
  try {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        !raw.startsWith('https://${uri.host}/')) {
      return null;
    }
    final route = raw.substring('https://'.length + uri.host.length);
    final String? expected;
    if (uri.host == 'jobs.ashbyhq.com') {
      expected = _ashby[_ashbyPath.firstMatch(route)?.group(1)];
    } else {
      final rule = _routes[uri.host];
      if (rule == null || !rule.$2.hasMatch(route)) return null;
      expected = rule.$1;
    }
    if (expected == null || (publisher != null && publisher != expected)) {
      return null;
    }
    if (expected == 'Teleperformance' && !_validForm(uri)) return null;
    for (final part in route.split('?').first.split('/').skip(1)) {
      final decoded = Uri.decodeComponent(part);
      if (decoded == '.' ||
          decoded == '..' ||
          !_detailSegment.hasMatch(decoded)) {
        return null;
      }
    }
    return uri;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}
