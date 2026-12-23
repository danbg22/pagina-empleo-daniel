import 'jobs.dart';

/// Preferencias de «Ofertas para mí». Se guardan solo en el navegador.
/// Las carreras y habilidades deben coincidir con backend/signals.py.
const careerSkills = <String, List<String>>{
  'Ingeniería Mecatrónica': [_engineering, _design, _software],
  'Ingeniería Electrónica': [_engineering, _software],
  'Ingeniería Eléctrica': [_engineering, _design],
  'Ingeniería Electromecánica': [_engineering, _design],
  'Ingeniería Mecánica': [_engineering, _design],
  'Automatización': [_engineering, _software],
  'Ingeniería de Sistemas': [_software],
  'Ingeniería Industrial': [_operations, _office, _software],
  'Ingeniería Civil': [_design, _operations],
  'Ingeniería Química': [_operations, _health],
  'Ingeniería Ambiental': [_operations, _people],
  'Ingeniería de Petróleos': [_engineering, _operations],
  'Ingeniería Biomédica': [_engineering, _health, _software],
  'Ingeniería de Telecomunicaciones': [_software, _engineering],
  'Arquitectura': [_design, _operations],
  'Administración de Empresas': [_office, _sales, _people],
  'Contaduría': [_office],
  'Economía y Finanzas': [_office, _software],
  'Negocios Internacionales': [_sales, _operations, _office],
  'Mercadeo': [_media, _sales],
  'Comunicación Social': [_media],
  'Publicidad': [_media, _sales],
  'Diseño Gráfico': [_media],
  'Diseño Industrial': [_design, _media],
  'Derecho': [_office, _people],
  'Psicología': [_people],
  'Trabajo Social': [_people],
  'Medicina': [_health],
  'Enfermería': [_health],
  'Bacteriología': [_health],
  'Fisioterapia': [_health],
  'Seguridad y Salud en el Trabajo': [_people, _operations],
  'Licenciatura y Docencia': [_people, _media],
  'Gastronomía y Hotelería': [_operations, _sales],
  'Tecnología en Logística': [_operations, _office],
};

/// Una profesión libre solo preselecciona una carrera si no hay ambigüedad.
String careerForProfession(String text) {
  final wanted = professionTerms(text);
  if (wanted.isEmpty) return '';
  final matches = careerSkills.keys.where((career) {
    final terms = professionTerms(career);
    return terms.containsAll(wanted) || wanted.containsAll(terms);
  }).toList();
  return matches.length == 1 ? matches.first : '';
}

const _engineering = 'Ingeniería y automatización',
    _design = 'Diseño técnico',
    _software = 'Software y datos',
    _office = 'Administración y finanzas',
    _sales = 'Comercial y servicio',
    _operations = 'Producción y logística',
    _people = 'Personas y formación',
    _media = 'Mercadeo y diseño',
    _health = 'Salud';

const skillGroups = <String, List<String>>{
  _engineering: [
    'PLC',
    'SCADA',
    'HMI',
    'Control PID',
    'Instrumentación',
    'Automatización',
    'Robótica',
    'CNC',
    'Comunicaciones industriales',
    'Variadores y motores',
    'Electrónica',
    'Sistemas eléctricos',
    'Energía solar',
    'Mantenimiento',
    'Neumática e hidráulica',
    'HVAC',
    'IoT',
  ],
  _design: ['AutoCAD', 'SolidWorks', 'Revit y BIM', 'Modelado 3D'],
  _software: [
    'Python',
    'Java',
    'JavaScript',
    'C y C++',
    'C#',
    'PHP',
    'SQL',
    'Bases de datos',
    'Desarrollo web',
    'Apps móviles',
    'Machine learning',
    'Deep learning',
    'Inteligencia artificial',
    'Análisis de datos',
    'Power BI',
    'Nube',
    'Git',
    'RPA',
    'MATLAB',
    'Redes',
    'Soporte técnico',
    'Pruebas de software',
  ],
  _office: [
    'Excel',
    'SAP',
    'Asistencia administrativa',
    'Contabilidad',
    'Facturación',
    'Cartera',
    'Nómina',
    'Gestión documental',
    'Compras',
    'Presupuestos',
    'Tesorería',
  ],
  _sales: ['Atención al cliente', 'Ventas', 'CRM', 'Call center'],
  _operations: [
    'Inventarios',
    'Logística',
    'Despachos',
    'Comercio exterior',
    'Conducción',
    'Calidad',
    'Producción',
    'Obra civil',
    'Cocina',
  ],
  _people: ['Selección de personal', 'SST', 'Capacitación', 'Docencia'],
  _media: [
    'Redes sociales',
    'Marketing digital',
    'Diseño gráfico',
    'Edición de video',
    'SEO',
    'Redacción',
  ],
  _health: ['Enfermería', 'Farmacia', 'Laboratorio'],
  'Para cualquier área': ['Inglés', 'Gestión de proyectos'],
};

/// Habilidades tan comunes que solas no indican afinidad con una carrera.
const _common = {
  'Excel',
  'Inglés',
  'Atención al cliente',
  'Capacitación',
  'Gestión de proyectos',
};

/// Carreras que suelen aparecer juntas en una misma convocatoria.
const _families = [
  {
    'Ingeniería Mecatrónica',
    'Ingeniería Electrónica',
    'Ingeniería Eléctrica',
    'Ingeniería Electromecánica',
    'Ingeniería Mecánica',
    'Automatización',
  },
  {
    'Ingeniería de Sistemas',
    'Ingeniería Electrónica',
    'Ingeniería de Telecomunicaciones',
    'Ingeniería Mecatrónica',
  },
  {
    'Administración de Empresas',
    'Contaduría',
    'Economía y Finanzas',
    'Negocios Internacionales',
    'Ingeniería Industrial',
  },
  {
    'Mercadeo',
    'Publicidad',
    'Comunicación Social',
    'Diseño Gráfico',
    'Diseño Industrial',
  },
  {'Psicología', 'Trabajo Social', 'Licenciatura y Docencia'},
  {'Ingeniería Química', 'Ingeniería Ambiental', 'Ingeniería de Petróleos'},
  {'Ingeniería Civil', 'Arquitectura'},
  {'Ingeniería Industrial', 'Tecnología en Logística'},
];

const studying = 'Estoy estudiando',
    finished = 'Terminé materias',
    graduated = 'Ya me gradué',
    postgraduate = 'Hago un posgrado';
const situations = [studying, finished, graduated, postgraduate];

/// Meses que representa cada opción de experiencia.
const experienceMonths = {
  'Sin experiencia': 0,
  'Menos de 1 año': 6,
  '1 a 2 años': 18,
  '3 años o más': 48,
};

const _nearby = {
  'bucaramanga': ['giron', 'floridablanca', 'piedecuesta'],
  'medellin': ['envigado', 'itagui', 'sabaneta', 'bello', 'la estrella'],
  'bogota': ['soacha', 'chia', 'cota', 'funza', 'mosquera', 'madrid', 'cajica'],
  'cali': ['yumbo', 'palmira', 'jamundi'],
  'barranquilla': ['soledad', 'malambo', 'galapa', 'puerto colombia'],
  'pereira': ['dosquebradas'],
};

class MatchProfile {
  MatchProfile({
    this.career = '',
    Set<String>? stages,
    this.experience = 'Sin experiencia',
    this.city = '',
    this.anywhere = true,
    this.practices = true,
    Set<String>? skills,
  }) : stages = stages ?? {},
       skills = skills ?? {};

  factory MatchProfile.of(Json? json) {
    if (json == null) return MatchProfile();
    final career = json['career'];
    final experience = json['experience'];
    final known = {for (final group in skillGroups.values) ...group};
    return MatchProfile(
      career: careerSkills.containsKey(career) ? career as String : '',
      stages: (json['stages'] as List? ?? [])
          .whereType<String>()
          .where(situations.contains)
          .toSet(),
      experience: experienceMonths.containsKey(experience)
          ? experience as String
          : 'Sin experiencia',
      city: json['city'] is String ? json['city'] as String : '',
      anywhere: json['anywhere'] != false,
      practices: json['practices'] != false,
      skills: (json['skills'] as List? ?? [])
          .whereType<String>()
          .where(known.contains)
          .toSet(),
    );
  }

  String career, experience, city;

  /// Se puede haber terminado materias y cursar un posgrado a la vez.
  final Set<String> stages;
  final Set<String> skills;
  bool anywhere, practices;

  Json toJson() => {
    'career': career,
    'stages': stages.toList(),
    'experience': experience,
    'city': city,
    'anywhere': anywhere,
    'practices': practices,
    'skills': skills.toList(),
  };

  bool get ready => career.isNotEmpty || skills.difference(_common).length >= 2;
  int get months => experienceMonths[experience]!;
  Iterable<String> get topSkills => skills.difference(_common);

  /// Consultas que amplían el catálogo local con ofertas de este perfil.
  List<(String, String)> get queries {
    final word = career
        .replaceFirst(RegExp(r'^(Ingeniería de|Ingeniería|Tecnología en) '), '')
        .split(' y ')
        .first;
    final main = skills.difference(_common).take(4);
    return [
      if (career.isNotEmpty) (word, ''),
      if (career.isNotEmpty && city.isNotEmpty) (word, city),
      for (final skill in main) (skill, anywhere ? '' : city),
    ];
  }
}

class Fit {
  Fit(
    this.job,
    this.score,
    this.reasons,
    this.cautions, {
    this.suitable = true,
  });

  /// Se puede avisar sin que la persona descubra después un requisito lejano.
  final bool suitable;
  final Job job;
  final int score;
  final List<String> reasons, cautions;
  String get label => score >= 70
      ? 'Muy afín'
      : score >= 50
      ? 'Afín'
      : 'Posible';
}

List<String> _list(Job job, String key) =>
    (job.data[key] as List? ?? const []).cast<String>();

int? _required(Job job) {
  final text = job.field('experience');
  final match = RegExp(r'^(\d+) (mes|año)').firstMatch(text);
  if (match != null) {
    return int.parse(match[1]!) * (match[2] == 'mes' ? 1 : 12);
  }
  return switch (text) {
    'Practicante' => 0,
    'Principiante' => 6,
    'Intermedio' => 30,
    'Intermedio a avanzado' => 60,
    'Directivo' => 96,
    _ => null,
  };
}

final _senior = RegExp(
  r'\b(senior|sr|ssr|lead|lider|jef[ea]|gerente|director\w*|coordinador\w*|manager|principal|head|especialista|architect|arquitecto de)\b',
);
// Solo para los avisos: mando de personal e idiomas poco habituales en Colombia.
final _notAlerted = RegExp(
  r'\b(supervisor[a]?|supervisores|finnish|swedish|danish|norwegian|dutch|german|polish|czech|hungarian|turkish|arabic|hebrew|hindi|japanese|korean|mandarin|chinese|vietnamese|thai|russian|ukrainian|greek|romanian|italian|french|aleman|frances|italiano|japones|coreano|holandes)\b',
);
final _inclusion = RegExp(r'discapacidad|\bpcd\b');
final _openInclusion = RegExp(r'con (o|y) sin');

String _join(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} y ${items.last}';

/// Compara una oferta con las preferencias. Devuelve null si no hay afinidad.
Fit? fit(Job job, MatchProfile me, DateTime today) {
  if (job.expired(today)) return null;
  final title = fold(job.title);
  // Estas plazas exigen certificado de discapacidad. Siguen en el buscador.
  if (_inclusion.hasMatch(title) && !_openInclusion.hasMatch(title)) {
    return null;
  }
  if (job.isPractice && !me.practices) return null;
  final studies =
      me.stages.contains(studying) || me.stages.contains(postgraduate);
  // Una práctica necesita un programa académico vigente.
  if (job.isPractice && me.stages.isNotEmpty && !studies) return null;

  final careers = _list(job, 'careers');
  final skills = _list(job, 'skills');
  final accepts = _list(job, 'accepts');
  final reasons = <String>[], cautions = <String>[];
  var score = 0;

  final requires = job.requires;
  final titled =
      me.stages.isEmpty ||
      me.stages.contains(graduated) ||
      me.stages.contains(postgraduate) &&
          !me.stages.contains(finished) &&
          !me.stages.contains(studying);
  // La tarjeta se tramita con el título. Antes del grado no hay cómo cumplir.
  if (requires.contains('Tarjeta profesional') && !titled) return null;
  for (final item in requires) {
    final (penalty, text) = switch (item) {
      'Tarjeta profesional' => (0, 'Exige tarjeta profesional'),
      'Matrícula CONTE o CONALTEL' => (16, 'Exige matrícula CONTE o CONALTEL'),
      'Vehículo o moto propia' => (6, 'Pide vehículo o moto propia'),
      'Curso de alturas' => (6, 'Pide curso de trabajo en alturas'),
      'Sin contrato de aprendizaje previo' => (
        0,
        'Solo si no has tenido contrato de aprendizaje',
      ),
      _ => (8, 'Bolsa de una universidad: puede ser solo para su comunidad'),
    };
    score -= penalty;
    cautions.add(text);
  }

  final direct = careers.contains(me.career);
  final related = [
    for (final family in _families)
      if (family.contains(me.career)) ...careers.where(family.contains),
  ];
  if (direct) {
    score += 38;
    reasons.add('Pide ${me.career}');
  } else if (related.isNotEmpty) {
    score += 24;
    reasons.add('Pide una carrera afín: ${related.first}');
  }

  final known = skills.where(me.skills.contains).toList();
  final specific = known.where((s) => !_common.contains(s)).toList();
  score += (specific.length * 11).clamp(0, 33);
  score += ((known.length - specific.length) * 4).clamp(0, 8);
  if (known.isNotEmpty) {
    reasons.add(
      'Menciona ${_join([...specific, ...known.where(_common.contains)].take(4).toList())}',
    );
  }
  if (!direct && related.isEmpty && specific.isEmpty) return null;
  if (specific.any((s) => title.contains(fold(s)))) score += 10;

  final open = accepts
      .where(
        (stage) => switch (stage) {
          'Recién graduados' =>
            me.stages.contains(finished) || me.stages.contains(graduated),
          'En proceso de grado' => me.stages.contains(finished),
          'Últimos semestres' =>
            me.stages.contains(studying) || me.stages.contains(finished),
          'Estudiantes de posgrado' => me.stages.contains(postgraduate),
          'Sin experiencia' => me.months < 12,
          _ => false,
        },
      )
      .toList();
  if (open.isNotEmpty) {
    score += 14;
    reasons.add('Acepta ${_join(open.map((s) => s.toLowerCase()).toList())}');
  }

  // Los portales oficiales cruzan el nivel de estudio con el de la hoja de vida.
  if (!titled &&
      !job.isPractice &&
      !open.any((e) => e != 'Recién graduados' && e != 'Sin experiencia') &&
      (open.contains('Recién graduados') ||
          job.field('education') == 'Universitario')) {
    cautions.add('Confirma si te reciben antes del grado');
  }

  final required = _required(job);
  if (required == null) {
    score += 4;
    cautions.add('No informa cuánta experiencia pide');
  } else if (required <= me.months) {
    final confirmed =
        required > 0 || job.isPractice || accepts.contains('Sin experiencia');
    score += confirmed ? 10 : 6;
    if (!confirmed) cautions.add('Confirma la experiencia que pide');
  } else {
    final gap = required - me.months;
    final penalty = gap <= 6
        ? 0
        : gap <= 12
        ? 8
        : gap <= 24
        ? 18
        : 42;
    score -= open.isEmpty ? penalty : penalty ~/ 2;
    if (job.experienceLabel.isNotEmpty &&
        job.field('experience') != 'Principiante') {
      cautions.add('Pide experiencia: ${job.experienceLabel.toLowerCase()}');
    }
  }
  if (me.months < 36 && _senior.hasMatch(title)) score -= 26;

  switch (job.field('education')) {
    case 'Primaria' || 'Básica Secundaria' || 'Media':
      score -= job.isPractice ? 22 : 16;
      cautions.add('Pide nivel de bachiller');
    case 'Técnico' || 'Tecnológico' when job.isPractice:
      score -= 12;
      cautions.add('Es para formación técnica o tecnológica');
    case 'Técnico':
      score -= 8;
      cautions.add('Pide nivel técnico');
    case 'Especialización' when !me.stages.contains(postgraduate):
      score -= 18;
      cautions.add('Pide especialización');
    case 'Maestría' || 'Doctorado':
      score -= 30;
      cautions.add('Pide ${job.field('education').toLowerCase()}');
  }

  if (job.isPractice &&
      me.stages.contains(postgraduate) &&
      !me.stages.contains(studying) &&
      !accepts.contains('Estudiantes de posgrado')) {
    cautions.add('Pregunta si aceptan estudiantes de posgrado');
  }

  final place = fold(job.city);
  final home = fold(me.city).split(',').first.trim();
  final local =
      home.isNotEmpty &&
      [home, ...?_nearby[home]].any((name) => place.startsWith(name));
  final remote = job.field('mode') == 'Remoto' || place.startsWith('remoto');
  if (local) {
    score += 14;
    reasons.add('En ${job.city}');
  } else if (remote) {
    score += 10;
    reasons.add('Remoto');
  } else if (home.isNotEmpty) {
    if (!me.anywhere) return null;
    score -= 6;
  }
  final published = job.published;
  if (published != null) {
    final days = today.difference(published).inDays;
    if (days <= 7) score += 4;
    if (days > 15) {
      score -= 5;
      cautions.add('Publicada hace $days días: puede haber cerrado');
    }
  }

  if (score < 35) return null;
  final beginner = me.months < 36;
  final suitable =
      (required == null
          ? score >= 70
          : required <= me.months + 6 || open.isNotEmpty && required <= 12) &&
      !(beginner && _senior.hasMatch(title)) &&
      !_notAlerted.hasMatch(title) &&
      !requires.any(
        (r) =>
            r == 'Matrícula CONTE o CONALTEL' ||
            r == 'Bolsa de empleo de una universidad',
      ) &&
      !const {'Maestría', 'Doctorado'}.contains(job.field('education'));
  return Fit(
    job,
    score.clamp(0, 99),
    reasons,
    cautions,
    suitable: suitable,
  );
}

List<Fit> rankFor(Iterable<Job> jobs, MatchProfile me, DateTime today) {
  final found = <(Fit, int)>[];
  // Varias agencias repiten la misma vacante con otro enlace.
  final seen = <String>{};
  for (final (index, job) in jobs.indexed) {
    final result = fit(job, me, today);
    if (result != null) found.add((result, index));
  }
  found.sort(
    (a, b) => a.$1.score == b.$1.score
        ? a.$2.compareTo(b.$2)
        : b.$1.score.compareTo(a.$1.score),
  );
  return [
    for (final (item, _) in found)
      if (seen.add(
        '${fold(item.job.title)}|${fold(item.job.city)}|${item.job.portal}',
      ))
        item,
  ];
}
