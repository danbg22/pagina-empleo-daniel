import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'design.dart';
import 'details.dart';
import 'entry.dart';
import 'jobs.dart';

/// Edita una frase de búsqueda sin perder la vista del catálogo.
class Criteria extends StatelessWidget {
  const Criteria({
    super.key,
    required this.name,
    required this.term,
    required this.city,
    required this.results,
    required this.onSearch,
  });
  final String name;
  final TextEditingController term, city;
  final SearchResults results;
  final VoidCallback onSearch;
  Future<void> edit(BuildContext context, bool place) async {
    final control = place ? city : term;
    final options = <String>{
      if (place) ...[
        'Bogotá',
        'Medellín',
        'Cali',
        'Barranquilla',
        'Cartagena',
        'Bucaramanga',
        'Pereira',
      ],
      if (!place) ...[
        'Abogado',
        'Enfermería',
        'Desarrollador',
        'Ingeniero civil',
        'Auxiliar contable',
        'Ventas',
        'Logística',
        'Docente',
        'Diseño',
      ],
    };
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        var draft = control.text;
        void done() => Navigator.pop(context, draft.trim());
        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          backgroundColor: white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  dialogTitle(
                    context,
                    place ? '¿En qué ciudad?' : '¿Qué te gustaría hacer?',
                  ),
                  space,
                  TextFormField(
                    autofocus: true,
                    initialValue: control.text,
                    onChanged: (v) => draft = v,
                    maxLength: place ? 60 : 90,
                    textInputAction: TextInputAction.search,
                    onFieldSubmitted: (_) => done(),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(
                        borderRadius: smallCorners,
                      ),
                      counterText: '',
                      labelText: place
                          ? 'Ciudad o municipio'
                          : 'Profesión, cargo o empresa',
                      prefixIcon: Icon(
                        place
                            ? Icons.place_outlined
                            : Icons.work_outline_rounded,
                      ),
                    ),
                  ),
                  space,
                  Text('Accesos rápidos', style: type(13, bold, muted)),
                  gap,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final v in options)
                        ActionChip(
                          label: Text(v),
                          side: BorderSide.none,
                          backgroundColor: mint,
                          labelStyle: type(13, bold, teal),
                          onPressed: () => Navigator.pop(context, v),
                        ),
                    ],
                  ),
                  space,
                  FilledButton(
                    onPressed: done,
                    child: const Text('Explorar ofertas'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, ''),
                    child: Text(
                      place ? 'Toda Colombia' : 'Cualquier profesión',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (result != null && context.mounted) {
      control.text = result;
      onSearch();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, b) {
      final small = b.maxWidth < 670;
      final size = small ? 21.0 : 31.0;
      Widget choice(bool place, String label) => TextButton(
        key: ValueKey(place ? 'city' : 'career'),
        onPressed: () => edit(context, place),
        style: TextButton.styleFrom(
          backgroundColor: const Color(0xff1a4246),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xff36645e)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type(size, bold, lime),
              ),
            ),
            gap,
            Icon(Icons.keyboard_arrow_down_rounded, size: size, color: lime),
          ],
        ),
      );
      final counts = List.generate(
        7,
        (index) => results.jobs
            .where(
              (j) =>
                  j.published != null &&
                  results.today.difference(j.published!).inDays == 6 - index,
            )
            .length,
      );
      return Container(
        padding: EdgeInsets.all(small ? 18 : 30),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(colors: [night, Color(0xff0d373d)]),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hola, $name. Personaliza tu búsqueda',
                    style: type(14, medium, dim),
                  ),
                  space,
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 9,
                    children: [
                      Text('Busco', style: type(size, bold, white)),
                      choice(
                        false,
                        results.query.isEmpty
                            ? 'cualquier empleo'
                            : results.query,
                      ),
                      Text('en', style: type(size, bold, white)),
                      choice(
                        true,
                        results.city.isEmpty ? 'Colombia' : results.city,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (b.maxWidth > 985) ...[
              space,
              const SizedBox(
                height: 104,
                child: VerticalDivider(width: 36, color: Color(0xff365155)),
              ),
              space,
              SizedBox(
                width: 204,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PUBLICADAS POR DÍA',
                      style: type(10, bold, dim).copyWith(letterSpacing: 1.3),
                    ),
                    gap,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < 7; i++)
                          Column(
                            children: [
                              Text(
                                '${counts[i]}',
                                style: type(11, bold, i == 6 ? lime : dim),
                              ),
                              const SizedBox(height: 4),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 370),
                                height:
                                    2 +
                                    39 *
                                        counts[i] /
                                        math.max(1, counts.reduce(math.max)),
                                width: 19,
                                decoration: BoxDecoration(
                                  color: i == 6
                                      ? lime
                                      : aqua.withValues(alpha: .63),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                i == 6
                                    ? 'Hoy'
                                    : '${results.today.subtract(Duration(days: 6 - i)).day}',
                                style: type(10, bold, dim),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class Spotlight extends StatefulWidget {
  const Spotlight({
    super.key,
    required this.jobs,
    required this.open,
    required this.save,
    required this.compare,
    required this.selected,
    required this.seen,
    required this.book,
    required this.today,
  });
  final List<Job> jobs;
  final ValueChanged<Job> open, save, compare;
  final Set<String> selected, seen;
  final Notebook book;
  final DateTime today;
  @override
  State<Spotlight> createState() => _SpotlightState();
}

class _SpotlightState extends State<Spotlight> {
  int index = 0, direction = 1;
  void move(int by) {
    if ((index + by) < 0 || index + by >= widget.jobs.length) return;
    setState(() {
      direction = by;
      index += by;
    });
  }

  @override
  void didUpdateWidget(Spotlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.jobs.first.id != widget.jobs.first.id) index = 0;
    index = math.min(index, widget.jobs.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.jobs[index];
    final seen = widget.seen.contains(j.id);
    final saved = widget.book.saved.containsKey(j.id);
    final compared = widget.selected.contains(j.id);
    final small = MediaQuery.sizeOf(context).width < 650;
    return Column(
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                'Oferta ${index + 1} de ${widget.jobs.length}',
                style: type(14, bold, muted),
              ),
            ),
            space,
            Expanded(
              child: ClipRRect(
                borderRadius: corners,
                child: LinearProgressIndicator(
                  value: (index + 1) / widget.jobs.length,
                  color: teal,
                  backgroundColor: border,
                  minHeight: 5,
                ),
              ),
            ),
            gap,
            IconButton.filledTonal(
              tooltip: 'Oferta anterior',
              onPressed: index == 0 ? null : () => move(-1),
              icon: const Icon(Icons.west_rounded, size: 19),
            ),
            gap,
            IconButton.filledTonal(
              tooltip: 'Siguiente oferta',
              onPressed: index == widget.jobs.length - 1 ? null : () => move(1),
              icon: const Icon(Icons.east_rounded, size: 19),
            ),
          ],
        ),
        gap,
        GestureDetector(
          onHorizontalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0).abs() > 120) {
              move(d.primaryVelocity! < 0 ? 1 : -1);
            }
          },
          child: AnimatedSwitcher(
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 300,
            ),
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position:
                    Tween(
                      begin: Offset(.055 * direction, 0),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
                    ),
                child: child,
              ),
            ),
            child: Surface(
              key: ValueKey(j.id),
              padding: small ? 18 : 30,
              onTap: () => widget.open(j),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Fact(
                        seen
                            ? Icons.visibility_outlined
                            : Icons.schedule_rounded,
                        seen ? 'Vista' : 'Sin abrir',
                        highlight: !seen,
                      ),
                      Text(j.portal, style: type(13, bold, teal)),
                      Text(
                        '·  ${j.age(widget.today)}',
                        style: type(13, medium, muted),
                      ),
                      if (j.expires != null)
                        Text(
                          '·  Cierre ${dateLabel(j.expires!)}',
                          style: type(13, medium, muted),
                        ),
                    ],
                  ),
                  space,
                  JobSummary(
                    j,
                    saved: saved,
                    toggle: () => widget.save(j),
                    expanded: true,
                  ),
                  space,
                  Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: [
                      Fact(
                        Icons.payments_outlined,
                        j.salary,
                        highlight: j.salaryMin != null,
                      ),
                      for (final key in [
                        'mode',
                        'contract',
                        'experience',
                        'education',
                      ])
                        if (j.field(key).isNotEmpty)
                          Fact(switch (key) {
                            'mode' => Icons.domain_outlined,
                            'experience' => Icons.timeline_rounded,
                            'education' => Icons.school_outlined,
                            _ => Icons.work_outline_rounded,
                          }, j.field(key)),
                    ],
                  ),
                  if (j.field('description').isNotEmpty) ...[
                    space,
                    Text(
                      j.field('description'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: type(14, FontWeight.w500, muted),
                    ),
                  ],
                  space,
                  line,
                  space,
                  if (j.field('evidence').isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.fact_check_outlined,
                          size: 20,
                          color: teal,
                        ),
                        gap,
                        Expanded(
                          child: Text(
                            j.field('evidence'),
                            style: type(13, medium, muted),
                          ),
                        ),
                      ],
                    ),
                    space,
                  ],
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => widget.compare(j),
                        icon: Icon(
                          compared ? Icons.check : Icons.compare_arrows_rounded,
                        ),
                        label: Text(compared ? 'En comparación' : 'Comparar'),
                      ),
                      FilledButton.icon(
                        onPressed: () => widget.open(j),
                        icon: const Icon(Icons.north_east_rounded, size: 18),
                        label: const Text('Ver oferta'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
