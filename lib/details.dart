import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'design.dart';
import 'jobs.dart';
import 'portals.dart';

void notice(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
}

Future<void> openLink(BuildContext context, Uri uri) async {
  try {
    if (uri.scheme == 'https' &&
        await launchUrl(uri, webOnlyWindowName: '_blank')) {
      return;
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
    required this.today,
  });
  final Job job;
  final Notebook book;
  final JobApi api;
  final VoidCallback onChange;
  final DateTime today;
  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  Job get j => widget.job;
  Notebook get book => widget.book;
  late final Future<Json>? info =
      j.field('source') == 'SmartRecruiters' && !j.expired(widget.today)
      ? loadDetails()
      : null;
  Future<Json> loadDetails() async {
    final info = await widget.api.get('/api/detail/${j.id}');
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
  void change(VoidCallback update) {
    setState(update);
    widget.onChange();
  }

  void apply(Json link) {
    final url = link['url'] as String;
    if (allowedJobUrl(url)) openLink(context, Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    final expired = j.expired(widget.today);
    final links = j.links;
    final current = book.steps[j.id];
    final fields = {
      'Ubicación': j.city,
      'Salario mensual': j.salary,
      'Modalidad': j.field('mode'),
      'Contrato o jornada': j.field('contract'),
      'Experiencia': j.field('experience'),
      'Estudios': j.field('education'),
      'Área': j.field('category'),
      'Publicación': j.published == null ? '' : dateLabel(j.published!),
      'Fecha de cierre': j.expires == null ? '' : dateLabel(j.expires!),
    };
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
                  JobSummary(
                    j,
                    saved: book.saved.containsKey(j.id),
                    toggle: () => change(() => book.saveJob(j)),
                    expanded: true,
                  ),
                  space,
                  Text(
                    j.portal == j.field('source')
                        ? 'Fuente · ${j.portal}'
                        : '${j.portal}  ·  Vía ${j.field("source")}',
                    style: type(13, bold, teal),
                  ),
                  space,
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: const BoxDecoration(
                      color: paper,
                      borderRadius: smallCorners,
                    ),
                    child: Column(
                      children: [
                        for (final e in fields.entries)
                          if (e.value.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: Text(
                                      e.key,
                                      style: type(13, medium, muted),
                                    ),
                                  ),
                                  gap,
                                  Expanded(
                                    flex: 6,
                                    child: Text(
                                      e.value,
                                      style: type(13, bold),
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                  space,
                  if (j.field('evidence').isNotEmpty) ...[
                    Text('Comprobaciones', style: type(16, bold)),
                    gap,
                    Text(j.field('evidence'), style: type(13, medium, teal)),
                    gap,
                    Text(
                      'La fuente no confirma el número de aspirantes ni la respuesta del empleador.',
                      style: type(13, medium, muted),
                    ),
                    space,
                  ],
                  Text('Sobre el empleo', style: type(16, bold)),
                  gap,
                  FutureBuilder<Json>(
                    future: info,
                    builder: (context, snapshot) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (snapshot.connectionState == ConnectionState.waiting)
                          const LinearProgressIndicator(),
                        SelectableText(
                          snapshot.data?['description'] as String? ??
                              j.field('description'),
                          style: type(
                            14,
                            FontWeight.w500,
                          ).copyWith(height: 1.65),
                        ),
                        if (snapshot.hasError)
                          Text(
                            'No pudimos ampliar esta ficha. Verifica los requisitos en el portal.',
                            style: type(13, medium, muted),
                          ),
                      ],
                    ),
                  ),
                  space,
                  line,
                  space,
                  Text('Mi postulación', style: type(16, bold)),
                  gap,
                  Text(
                    'Registra tu avance después de postularte en el portal. Solo se guarda en este navegador.',
                    style: type(13, medium, muted),
                  ),
                  gap,
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final step in applicationSteps)
                        ChoiceChip(
                          label: Text(step),
                          selected: current == step,
                          selectedColor: mint,
                          backgroundColor: white,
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
                  for (final link in links.skip(1))
                    TextButton.icon(
                      onPressed: expired ? null : () => apply(link),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text('También en ${link["publisher"]}'),
                    ),
                  Text(
                    'Comprueba la vigencia en la fuente. Nunca pagues para participar en una selección.',
                    style: type(12.5, medium, muted),
                  ),
                ],
              ),
            ),
          ),
          space,
          Row(
            children: [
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
                    expired ? 'Oferta vencida' : 'Ver en ${j.portal}',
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

class Coverage extends StatelessWidget {
  const Coverage(this.results, {super.key});
  final SearchResults results;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: results,
    builder: (context, _) {
      final links = portalLinks(results.query, results.city);
      const status = {
        'error': 'Sin conexión',
        'partial': 'Cobertura parcial',
        'ok': 'Disponible',
        'loading': 'Consultando…',
        'stale': 'Usando copia anterior',
      };
      return Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            dialogTitle(context, 'Fuentes de empleo'),
            gap,
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mostramos publicaciones de las últimas siete fechas en Colombia. El catálogo inicial combina una muestra del Servicio Público de Empleo con carteleras de empresas seleccionadas. No cubre todas las vacantes del país.',
                      style: type(14, medium, muted),
                    ),
                    space,
                    for (final s in results.sources) ...[
                      Text(s['name'] as String, style: type(14, bold)),
                      Text(
                        '${status[s["status"]]} · ${s["count"]} ofertas en el catálogo inicial',
                        style: type(13, medium, muted),
                      ),
                      if (s['updated'] != null)
                        Text(
                          'Última consulta · ${timestamp(s["updated"] as int)}',
                          style: type(12, medium, muted),
                        ),
                      space,
                    ],
                    Text(
                      'El buscador público permite encontrar ofertas de Computrabajo, Magneto y elempleo.com. Al buscar se consulta también su primera página por cargo, descripción o municipio. Puedes pedir más al final de la lista.',
                      style: type(13, medium, muted),
                    ),
                    space,
                    line,
                    space,
                    Text('Ampliar la búsqueda', style: type(17, bold)),
                    gap,
                    Text(
                      'Abre otra pestaña con el cargo y la ciudad de tu última búsqueda cuando el portal lo permite. El acceso de personas del servicio público se abre sin filtros.',
                      style: type(13, medium, muted),
                    ),
                    space,
                    Wrap(
                      spacing: 8,
                      runSpacing: 9,
                      children: [
                        for (final e in links.entries)
                          OutlinedButton.icon(
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 16,
                            ),
                            label: Text(e.key),
                            onPressed: () => openLink(context, e.value),
                          ),
                      ],
                    ),
                    space,
                    Text('Privacidad', style: type(16, bold)),
                    gap,
                    Text(
                      'Las consultas de cargo y ciudad se envían al buscador público. Los guardados, búsquedas favoritas y estados quedan en este navegador. Los portales externos gestionan las postulaciones.',
                      style: type(13, medium, muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  String timestamp(int seconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(
      seconds * 1000,
      isUtc: true,
    ).subtract(const Duration(hours: 5));
    return '${dateLabel(date)} · ${date.hour.toString().padLeft(2, "0")}:${date.minute.toString().padLeft(2, "0")} (Colombia)';
  }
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
      'Salario COP': (j) => j.salary,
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
                      for (final entry in rows.entries)
                        TableRow(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Text(
                                entry.key,
                                style: type(13, bold, muted),
                              ),
                            ),
                            for (final j in jobs)
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(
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
                            TextButton(
                              onPressed: () {
                                Navigator.pop(context);
                                onOpen(j);
                              },
                              child: const Text('Ver oferta'),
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
