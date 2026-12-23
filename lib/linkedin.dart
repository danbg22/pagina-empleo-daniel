import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'design.dart';
import 'details.dart';
import 'jobs.dart';
import 'match.dart';

/// LinkedIn no permite que otras aplicaciones consulten sus ofertas. Camello
/// abre la búsqueda ya hecha y guarda las fichas que la persona trae de allá.
Uri linkedInSearch(String query, MatchProfile me, {bool remote = false}) =>
    Uri.https('www.linkedin.com', '/jobs/search/', {
      if (query.isNotEmpty) 'keywords': query,
      'location': remote || me.city.isEmpty
          ? 'Colombia'
          : '${me.city.split(',').first.trim()}, Colombia',
      if (remote) 'f_WT': '2',
      // Prácticas, nivel inicial y asociado. Con más trayectoria no se filtra.
      if (me.months < 24) 'f_E': me.practices ? '1,2,3' : '2,3',
      // Última semana, de la más reciente a la más antigua.
      'f_TPR': 'r604800',
      'sortBy': 'DD',
    });

/// Búsquedas que salen de las preferencias, de la más amplia a la más puntual.
List<(String, Uri)> linkedInSearches(MatchProfile me) {
  final local = me.city.split(',').first.trim();
  final role = me.career
      .replaceFirst('Ingeniería de ', 'Ingeniero de ')
      .replaceFirst('Ingeniería ', 'Ingeniero ');
  return [
    if (me.career.isNotEmpty)
      (
        local.isEmpty ? me.career : '${me.career} en $local',
        linkedInSearch(me.career, me),
      ),
    if (me.practices && me.career.isNotEmpty)
      ('Prácticas', linkedInSearch('practicante ${me.career}', me)),
    if (role.isNotEmpty)
      ('Remoto en Colombia', linkedInSearch(role, me, remote: true)),
    for (final skill in me.topSkills.take(3))
      (skill, linkedInSearch(skill, me)),
  ];
}

final _view = RegExp(r'^/jobs/view/(?:([^/]*?)-)?(\d{6,20})/?$');

/// Reconoce el enlace de una oferta. Devuelve su número y lo que diga la ruta.
({String number, String title, String company})? linkedInOffer(String text) {
  final raw = RegExp(r'https?://\S+').firstMatch(text.trim())?[0];
  final uri = raw == null ? null : Uri.tryParse(raw);
  if (uri == null ||
      !(uri.host == 'linkedin.com' || uri.host.endsWith('.linkedin.com'))) {
    return null;
  }
  final match = _view.firstMatch(uri.path);
  // Al buscar en un computador, LinkedIn deja el número en este parámetro.
  final number = match?[2] ?? uri.queryParameters['currentJobId'];
  if (number == null || !RegExp(r'^\d{6,20}$').hasMatch(number)) return null;
  String words(String slug) {
    final clean = slug.replaceAll('-', ' ').trim();
    return clean.isEmpty ? '' : clean[0].toUpperCase() + clean.substring(1);
  }

  String slug = '';
  try {
    slug = Uri.decodeComponent(match?[1] ?? '');
  } on ArgumentError {
    slug = '';
  }
  final cut = slug.lastIndexOf('-at-');
  return (
    number: number,
    title: words(cut < 0 ? slug : slug.substring(0, cut)),
    company: words(cut < 0 ? '' : slug.substring(cut + 4)),
  );
}

/// Ficha creada por la persona. El identificador sale del número de LinkedIn.
Job linkedInJob(
  String number, {
  required String title,
  required String company,
  required String city,
  required DateTime today,
}) => Job({
  'id': number.padLeft(24, '0'),
  'title': title.trim(),
  'company': company.trim().isEmpty ? 'Empresa no informada' : company.trim(),
  'location': city.trim().isEmpty ? 'Colombia' : city.trim(),
  'publisher': 'LinkedIn',
  'source': 'LinkedIn',
  'added': true,
  'description':
      'Oferta que agregaste desde LinkedIn. Consulta las funciones y los requisitos en la publicación.',
  'evidence': 'La agregaste el ${dateLabel(today)}.',
  'links': [
    {
      'url': 'https://www.linkedin.com/jobs/view/$number',
      'publisher': 'LinkedIn',
      'source': 'LinkedIn',
    },
  ],
});

/// Búsquedas listas y formulario para traer una oferta.
class LinkedInPanel extends StatefulWidget {
  const LinkedInPanel({
    super.key,
    required this.profile,
    required this.today,
    required this.save,
  });
  final MatchProfile profile;
  final DateTime today;

  /// El segundo valor indica si la persona ya se postuló.
  final void Function(Job job, bool applied) save;

  @override
  State<LinkedInPanel> createState() => _LinkedInPanelState();
}

class _LinkedInPanelState extends State<LinkedInPanel> {
  final link = TextEditingController(),
      title = TextEditingController(),
      company = TextEditingController(),
      city = TextEditingController();
  String? number, error;

  @override
  void dispose() {
    for (final c in [link, title, company, city]) {
      c.dispose();
    }
    super.dispose();
  }

  void read(String text) {
    final offer = linkedInOffer(text);
    setState(() {
      number = offer?.number;
      error = offer != null || text.trim().isEmpty
          ? null
          : text.contains('lnkd.in')
          ? 'Ese enlace es corto. Ábrelo y copia la dirección completa de la oferta.'
          : 'Copia el enlace de una oferta de LinkedIn, por ejemplo con Compartir → Copiar enlace.';
      if (offer == null) return;
      if (title.text.trim().isEmpty) title.text = offer.title;
      if (company.text.trim().isEmpty) company.text = offer.company;
    });
  }

  void submit(bool applied) {
    if (number == null) {
      setState(() => error ??= 'Pega primero el enlace de la oferta.');
      return;
    }
    if (title.text.trim().length < 3) {
      setState(() => error = 'Escribe el cargo para reconocer la oferta.');
      return;
    }
    final job = linkedInJob(
      number!,
      title: title.text,
      company: company.text,
      city: city.text,
      today: widget.today,
    );
    Navigator.pop(context);
    widget.save(job, applied);
  }

  Widget input(
    String key,
    String label,
    TextEditingController controller, [
    ValueChanged<String>? onChanged,
  ]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      key: ValueKey(key),
      controller: controller,
      maxLength: controller == link ? 2000 : 150,
      onChanged: onChanged ?? (_) => setState(() => error = null),
      style: type(14, medium),
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        border: const OutlineInputBorder(borderRadius: smallCorners),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final searches = widget.profile.ready
        ? linkedInSearches(widget.profile)
        : [('Empleos en Colombia', linkedInSearch('', widget.profile))];
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle(context, 'LinkedIn'),
          gap,
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Busca con tu perfil', style: type(15, heavy)),
                  gap,
                  Text(
                    'Se abre LinkedIn con tu cargo, ciudad y nivel, y solo lo publicado en la última semana.',
                    style: type(13, medium, muted),
                  ),
                  space,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (label, uri) in searches)
                        ActionChip(
                          avatar: const Icon(
                            Icons.open_in_new_rounded,
                            size: 16,
                            color: teal,
                          ),
                          label: Text(label),
                          labelStyle: type(13, bold),
                          backgroundColor: mint,
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                          onPressed: () =>
                              launchUrl(uri, webOnlyWindowName: '_blank'),
                        ),
                    ],
                  ),
                  space,
                  line,
                  space,
                  Text('Trae una oferta a Camello', style: type(15, heavy)),
                  gap,
                  Text(
                    'Pega el enlace para guardarla y seguir tu postulación junto con las demás.',
                    style: type(13, medium, muted),
                  ),
                  space,
                  input('li-link', 'Enlace de la oferta', link, read),
                  input('li-title', 'Cargo', title),
                  input('li-company', 'Empresa', company),
                  input('li-city', 'Ciudad', city),
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: type(13, bold, const Color(0xff9a3b13)),
                      ),
                    ),
                  gap,
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton(
                        onPressed: () => submit(false),
                        child: const Text('Guardar oferta'),
                      ),
                      OutlinedButton(
                        onPressed: () => submit(true),
                        child: const Text('Ya me postulé'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
