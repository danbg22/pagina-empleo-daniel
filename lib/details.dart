import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'design.dart';
import 'jobs.dart';
import 'portals.dart';

void notice(BuildContext context, String text, {SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        width: MediaQuery.sizeOf(context).width.clamp(0, 396).toDouble() - 28,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        shape: const RoundedRectangleBorder(borderRadius: corners),
        backgroundColor: night,
        content: Row(
          children: [
            const Icon(Icons.info_outline_rounded, color: aqua, size: 19),
            gap,
            Expanded(child: Text(text, style: type(13, medium, white))),
          ],
        ),
        action: action,
        persist: false,
        duration: Duration(seconds: action == null ? 3 : 7),
      ),
    );
}

Future<bool> _openLink(BuildContext context, Json link) async {
  final uri = jobDestination(
    link['url'],
    publisher: link['publisher'] as String,
  );
  try {
    if (uri != null && await launchUrl(uri, webOnlyWindowName: '_blank')) {
      return true;
    }
  } catch (_) {
    /* Dar una opción si el navegador bloquea ventanas. */
  }
  if (context.mounted) {
    notice(
      context,
      'No se pudo abrir el enlace. Revisa los permisos del navegador.',
    );
  }
  return false;
}

Widget dialogTitle(BuildContext context, String title) => Row(
  children: [
    Expanded(child: Text(title, style: type(20, heavy))),
    IconButton(
      onPressed: () => Navigator.pop(context),
      tooltip: 'Cerrar',
      icon: const Icon(Icons.close_rounded),
    ),
  ],
);

Future<void> panel(BuildContext context, Widget child, {double width = 600}) =>
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: white,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.all(
          MediaQuery.sizeOf(context).width < 600 ? 10 : 34,
        ),
        shape: const RoundedRectangleBorder(borderRadius: corners),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: child,
        ),
      ),
    );

class Details extends StatefulWidget {
  const Details({
    super.key,
    required this.job,
    required this.book,
    required this.api,
    required this.onChange,
    required this.toggle,
    required this.today,
    this.hide,
  });

  /// Retira la oferta de los listados. Recibe el mensaje de confirmación.
  final ValueChanged<String>? hide;
  final Job job;
  final Notebook book;
  final JobApi api;
  final VoidCallback onChange;
  final Future<String> Function(Job) toggle;
  final DateTime today;
  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  Job get j => widget.job;
  Notebook get book => widget.book;
  late final Future<Json>? info =
      (j.field('source') == 'SmartRecruiters' ||
              j.field('description').isEmpty) &&
          !j.expired(widget.today)
      ? loadDetails()
      : null;
  Future<Json> loadDetails() async {
    final info = await widget.api.get('/api/detail/${j.id}');
    if (j.field('source') != 'SmartRecruiters' && mounted) {
      // La lista viaja sin estos textos. Conservarlos por si se guarda la oferta.
      setState(() {
        for (final k in ['description', 'evidence']) {
          if (info[k] is String) j.data[k] = info[k];
        }
      });
    }
    if (info.containsKey('salaryMin') && mounted) {
      change(() {
        for (final job in [j, book.saved[j.id], book.applied[j.id]]) {
          if (job == null) continue;
          for (final k in ['salaryMin', 'salaryMax', 'currency']) {
            job.data[k] = info[k];
          }
        }
      });
    }
    return info;
  }

  bool copied = false;
  String feedback = '';
  Future<void> toggle() async {
    if (book.uid.isEmpty) Navigator.of(context).pop();
    final message = await widget.toggle(j);
    if (mounted) setState(() => feedback = message);
  }

  void change(VoidCallback update) {
    setState(update);
    widget.onChange();
  }

  Future<void> apply(Json link) async {
    if (await _openLink(context, link) && mounted) {
      setState(() => visited = true);
    }
  }

  bool visited = false;

  void discard(String message) {
    Navigator.of(context).pop();
    widget.hide!(message);
  }

  /// Al volver del portal se pregunta por lo que solo la persona pudo ver.
  Widget followUp() => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(14),
    decoration: const BoxDecoration(color: mint, borderRadius: smallCorners),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('¿Cómo te fue con esta oferta?', style: type(14.5, heavy)),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: () => change(() {
                book.track(j, applicationSteps.first);
                visited = false;
              }),
              child: const Text('Me postulé'),
            ),
            OutlinedButton(
              onPressed: () => discard('Oferta cerrada, ya no la verás.'),
              child: const Text('Ya no está disponible'),
            ),
            OutlinedButton(
              onPressed: () => discard('Oferta ocultada.'),
              child: const Text('No cumplo o no me interesa'),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final expired = j.expired(widget.today);
    final links = j.links;
    final current = book.steps[j.id];
    return Padding(
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 17 : 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle(context, 'Detalle de la oferta'),
          space,
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _OfferHeader(
                    j,
                    widget.today,
                    book.saved.containsKey(j.id),
                    toggle,
                  ),
                  space,
                  if (j.isPractice) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Tag(Icons.school_rounded, j.field('practice')),
                    ),
                    space,
                  ],
                  if (feedback.isNotEmpty) ...[
                    Semantics(
                      liveRegion: true,
                      child: Fact(
                        Icons.bookmark_outline_rounded,
                        feedback,
                        highlight: true,
                      ),
                    ),
                    gap,
                  ],
                  _Conditions(j),
                  if (j.requires.isNotEmpty) ...[
                    Text('Revisa antes de postularte', style: type(15, heavy)),
                    gap,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in j.requires)
                          Fact(Icons.rule_rounded, item, highlight: true),
                      ],
                    ),
                    space,
                  ],
                  line,
                  space,
                  Text('Sobre el empleo', style: type(17, heavy)),
                  gap,
                  FutureBuilder<Json>(
                    future: info,
                    builder: (context, snapshot) {
                      final detailed =
                          (snapshot.data?['description'] as String?)?.trim() ??
                          '';
                      final description = detailed.isEmpty
                          ? j.field('description').trim()
                          : detailed;
                      final waiting =
                          snapshot.connectionState == ConnectionState.waiting;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (waiting) const LinearProgressIndicator(),
                          if (description.isNotEmpty)
                            SelectableText(
                              description,
                              style: type(
                                14.5,
                                FontWeight.w500,
                              ).copyWith(height: 1.65),
                            )
                          else if (!waiting)
                            Text(
                              snapshot.hasError
                                  ? 'No pudimos cargar la descripción. Consulta los requisitos en la publicación original.'
                                  : 'La oferta no incluye una descripción adicional.',
                              style: type(14, medium, muted),
                            ),
                        ],
                      );
                    },
                  ),
                  space,
                  if (j.field('evidence').isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: const BoxDecoration(
                        color: paper,
                        borderRadius: smallCorners,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.fact_check_outlined,
                            color: teal,
                            size: 19,
                          ),
                          gap,
                          Expanded(
                            child: Text(
                              j.field('evidence'),
                              style: type(12, medium, muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                    space,
                  ],
                  line,
                  space,
                  Text('Mi postulación', style: type(16, bold)),
                  gap,
                  Text(
                    'Postúlate en el portal original y marca aquí en qué etapa vas.',
                    style: type(13, medium, muted),
                  ),
                  gap,
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (i, step) in applicationSteps.indexed)
                        ChoiceChip(
                          showCheckmark: false,
                          avatar: Icon(
                            [
                              Icons.send_outlined,
                              Icons.forum_outlined,
                              Icons.description_outlined,
                              Icons.handshake_outlined,
                              Icons.task_alt_rounded,
                            ][i],
                            size: 16,
                            color: teal,
                          ),
                          label: Text(step),
                          selected: current == step,
                          selectedColor: mint,
                          backgroundColor: paper,
                          labelStyle: type(
                            12.5,
                            bold,
                            current == step ? teal : ink,
                          ),
                          side: BorderSide(
                            color: current == step ? teal : border,
                          ),
                          onSelected: (active) =>
                              change(() => book.track(j, active ? step : '')),
                        ),
                    ],
                  ),
                  if (current != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => change(() => book.track(j, '')),
                        child: const Text('Quitar del seguimiento'),
                      ),
                    ),
                  space,
                  if (j.portal != j.field('source') &&
                      j.field('source').isNotEmpty)
                    Text(
                      'Recopilada vía ${j.field("source")}',
                      style: type(12, medium, muted),
                    ),
                  for (final link in links.skip(1))
                    TextButton.icon(
                      onPressed: expired ? null : () => apply(link),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text('También en ${link["publisher"]}'),
                    ),
                  Text(
                    'Nunca pagues por participar en un proceso de selección.',
                    style: type(12.5, medium, muted),
                  ),
                ],
              ),
            ),
          ),
          space,
          if (visited && current == null && widget.hide != null) followUp(),
          Row(
            children: [
              if (widget.hide != null) ...[
                OutlinedButton(
                  key: const ValueKey('hide'),
                  onPressed: () => discard('Oferta ocultada.'),
                  child: const Tooltip(
                    message: 'Ocultar esta oferta',
                    child: Icon(Icons.visibility_off_outlined),
                  ),
                ),
                gap,
              ],
              OutlinedButton(
                onPressed: links.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(
                          ClipboardData(text: links.first['url'] as String),
                        );
                        if (mounted) setState(() => copied = true);
                      },
                child: Tooltip(
                  message: copied ? 'Copiado' : 'Copiar enlace',
                  child: Icon(copied ? Icons.check : Icons.link_rounded),
                ),
              ),
              gap,
              Expanded(
                child: FilledButton.icon(
                  onPressed: expired || links.isEmpty
                      ? null
                      : () => apply(links.first),
                  label: Text(
                    expired
                        ? 'Oferta vencida'
                        : links.isEmpty
                        ? 'Enlace no disponible'
                        : 'Ver en ${links.first["publisher"]}',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OfferHeader extends StatelessWidget {
  const _OfferHeader(this.job, this.today, this.saved, this.toggle);
  final Job job;
  final DateTime today;
  final bool saved;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final expired = job.expired(today);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [night, Color(0xff103e42), Color(0xff006559)],
        ),
        borderRadius: corners,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  runSpacing: 8,
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PortalBadge(job.portal),
                    Text(
                      expired ? 'Vencida' : job.age(today),
                      style: type(
                        12,
                        bold,
                        expired ? const Color(0xffffcbab) : aqua,
                      ),
                    ),
                  ],
                ),
              ),
              gap,
              IconButton.filled(
                tooltip: saved ? 'Quitar de guardados' : 'Guardar empleo',
                style: IconButton.styleFrom(
                  backgroundColor: saved ? lime : Colors.white12,
                  foregroundColor: saved ? night : white,
                ),
                onPressed: toggle,
                icon: Icon(
                  saved
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                ),
              ),
            ],
          ),
          gap,
          Text(job.title, style: type(23, heavy, white).copyWith(height: 1.25)),
          gap,
          Row(
            children: [
              const Icon(Icons.business_rounded, size: 17, color: aqua),
              gap,
              Expanded(
                child: Text(
                  job.hasCompany ? job.company : 'Empresa no informada',
                  style: type(15, bold, white),
                ),
              ),
            ],
          ),
          if (job.city.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 16, color: dim),
                const SizedBox(width: 4),
                Expanded(child: Text(job.city, style: type(14, medium, dim))),
              ],
            ),
          ],
          const Divider(height: 30, color: Colors.white24),
          Row(
            children: [
              const Icon(Icons.payments_outlined, color: aqua, size: 21),
              gap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (job.salaryMin != null ||
                        job.field('salaryLabel').isNotEmpty) ...[
                      Text(
                        job.salaryMin == null
                            ? 'Remuneración'
                            : 'Salario mensual · COP',
                        style: type(12, medium, dim),
                      ),
                      Text(job.salary, style: type(19, heavy, lime)),
                    ] else
                      Text(job.salary, style: type(14, medium, dim)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Conditions extends StatelessWidget {
  const _Conditions(this.job);
  final Job job;

  @override
  Widget build(BuildContext context) {
    final fields = [
      (Icons.laptop_mac_rounded, 'Modalidad', job.field('mode')),
      (Icons.description_outlined, 'Contrato o jornada', job.field('contract')),
      (Icons.work_outline_rounded, 'Experiencia', job.experienceLabel),
      (Icons.school_outlined, 'Estudios', job.field('education')),
      (Icons.category_outlined, 'Área', job.field('category')),
      (Icons.public_rounded, 'Origen de la empresa', job.field('origin')),
      if (job.published != null)
        (Icons.today_rounded, 'Publicación', dateLabel(job.published!)),
      if (job.expires != null)
        (
          Icons.event_available_rounded,
          'Fecha de cierre',
          dateLabel(job.expires!),
        ),
    ].where((f) => f.$3.trim().isNotEmpty);
    if (fields.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final twoColumns = width >= MediaQuery.textScalerOf(context).scale(390);
        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (icon, label, value) in fields)
                SizedBox(
                  width: twoColumns ? (width - 14) / 2 : width,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      roundGlyph(icon),
                      gap,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: type(12, medium, muted)),
                            Text(value, style: type(14, bold)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class Coverage extends StatelessWidget {
  const Coverage(this.results, {super.key});
  final SearchResults results;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(22),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          dialogTitle(context, 'Cómo reunimos las vacantes'),
          space,
          Text(
            'Camello recopila ofertas para trabajar en Colombia, incluidas vacantes remotas de empresas extranjeras. Aquí puedes buscarlas, compararlas y guardarlas. Para postularte, abre la publicación original.',
            style: type(15, FontWeight.w500).copyWith(height: 1.6),
          ),
          space,
          Text(
            'El catálogo busca novedades cada ${results.refreshSeconds ~/ 60} minutos. Algunos portales se consultan con menos frecuencia. La cobertura depende de los datos disponibles y puede haber ofertas que aún no aparezcan aquí.',
            style: type(14, medium, muted).copyWith(height: 1.6),
          ),
          space,
          line,
          space,
          Text(
            'Camello es un centro de información. No interviene en la contratación ni establece una relación laboral. Cada anunciante responde por el contenido y las condiciones de su oferta.',
            style: type(12, medium, muted),
          ),
        ],
      ),
    ),
  );
}

class Comparison extends StatelessWidget {
  const Comparison(this.jobs, this.onOpen, {super.key});
  final List<Job> jobs;
  final void Function(Job) onOpen;

  @override
  Widget build(BuildContext context) {
    final rows = <String, String Function(Job)>{
      'Empleo': (j) => j.title,
      'Empresa': (j) => j.company,
      'Ubicación': (j) => j.city,
      'Salario': (j) => j.salary,
      'Modalidad': (j) => j.field('mode'),
      'Contrato o jornada': (j) => j.field('contract'),
      'Experiencia': (j) => j.field('experience'),
      'Estudios': (j) => j.field('education'),
      'Cierre': (j) => j.expires == null ? '' : dateLabel(j.expires!),
      'Portal': (j) => j.portal,
    };
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          dialogTitle(context, 'Comparar ofertas'),
          gap,
          Flexible(
            child: SingleChildScrollView(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 140 + jobs.length * 216,
                  child: Table(
                    columnWidths: const {0: FixedColumnWidth(140)},
                    border: const TableBorder(
                      horizontalInside: BorderSide(color: border),
                    ),
                    children: [
                      for (final (index, entry) in rows.entries.indexed)
                        TableRow(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  Icon(
                                    [
                                      Icons.badge_outlined,
                                      Icons.business_rounded,
                                      Icons.location_on_outlined,
                                      Icons.payments_outlined,
                                      Icons.laptop_mac_rounded,
                                      Icons.description_outlined,
                                      Icons.work_outline_rounded,
                                      Icons.school_outlined,
                                      Icons.event_available_rounded,
                                      Icons.language_rounded,
                                    ][index],
                                    size: 17,
                                    color: teal,
                                  ),
                                  gap,
                                  Expanded(
                                    child: Text(
                                      entry.key,
                                      style: type(13, bold, muted),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final j in jobs)
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: entry.key == 'Portal'
                                    ? PortalBadge(j.portal)
                                    : Text(
                                        entry.value(j).isEmpty
                                            ? 'Sin informar'
                                            : entry.value(j),
                                        style: type(
                                          14,
                                          entry.key == 'Empleo' ? bold : medium,
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      TableRow(
                        children: [
                          const SizedBox.shrink(),
                          for (final j in jobs)
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: FilledButton.icon(
                                icon: const Icon(
                                  Icons.north_east_rounded,
                                  size: 16,
                                ),
                                onPressed: () {
                                  Navigator.pop(context);
                                  onOpen(j);
                                },
                                label: const Text('Ver oferta'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
