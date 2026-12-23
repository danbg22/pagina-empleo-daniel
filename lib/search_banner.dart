import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'design.dart';
import 'jobs.dart';

const _cities = [
  'Bogotá',
  'Medellín',
  'Cali',
  'Barranquilla',
  'Cartagena',
  'Bucaramanga',
  'Pereira',
  'Santa Marta',
  'Valledupar',
  'Cúcuta',
  'Ibagué',
  'Villavicencio',
];
const _ideas = [
  'Auxiliar contable',
  'Ventas',
  'Logística',
  'Enfermería',
  'Desarrollador',
  'Ingeniero',
  'Diseño',
];

/// Cargo y ciudad en una sola barra.
class Criteria extends StatelessWidget {
  const Criteria({
    super.key,
    required this.term,
    required this.city,
    required this.results,
    required this.onSearch,
  });
  final TextEditingController term, city;
  final SearchResults results;
  final VoidCallback onSearch;

  void pick(TextEditingController control, String value) {
    control.text = value;
    onSearch();
  }

  Widget field({
    required String id,
    required TextEditingController control,
    required IconData icon,
    required String hint,
    required int limit,
    Widget? suffix,
  }) => TextField(
    key: ValueKey(id),
    controller: control,
    maxLength: limit,
    textInputAction: TextInputAction.search,
    onSubmitted: (_) => onSearch(),
    style: type(15, medium),
    decoration: InputDecoration(
      counterText: '',
      border: InputBorder.none,
      hintText: hint,
      hintStyle: type(15, FontWeight.w500, muted),
      prefixIcon: Icon(icon, color: teal),
      suffixIcon: suffix,
      contentPadding: const EdgeInsets.symmetric(vertical: 17),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, b) {
      final small = b.maxWidth < 670;
      final career = field(
        id: 'career',
        control: term,
        icon: Icons.search_rounded,
        hint: small ? 'Cargo o función' : 'Describe el trabajo que buscas',
        limit: 200,
      );
      final place = field(
        id: 'city',
        control: city,
        icon: Icons.location_on_outlined,
        hint: 'Toda Colombia',
        limit: 60,
        suffix: PopupMenuButton<String>(
          tooltip: 'Elegir ciudad',
          color: white,
          icon: const Icon(Icons.expand_more_rounded, color: muted),
          onSelected: (value) => pick(city, value),
          itemBuilder: (_) => [
            menuTitle('Ubicación'),
            menuAction(
              '',
              Icons.public_rounded,
              'Toda Colombia',
              selected: city.text.isEmpty,
            ),
            for (final c in _cities)
              menuAction(
                c,
                Icons.location_on_outlined,
                c,
                selected: city.text == c,
              ),
          ],
        ),
      );
      final search = FilledButton(
        onPressed: onSearch,
        style: FilledButton.styleFrom(
          backgroundColor: lime,
          foregroundColor: night,
          textStyle: type(15, heavy),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 19),
        ),
        child: const Text('Buscar'),
      );
      final bar = Material(
        color: white,
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: small
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [career, line, place, gap, search],
                )
              : Row(
                  children: [
                    Expanded(flex: 6, child: career),
                    const SizedBox(
                      height: 32,
                      child: VerticalDivider(width: 12, color: border),
                    ),
                    Expanded(flex: 4, child: place),
                    gap,
                    search,
                  ],
                ),
        ),
      );
      return Container(
        padding: EdgeInsets.all(small ? 18 : 30),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(24),
            bottom: Radius.circular(12),
          ),
          gradient: const LinearGradient(colors: [night, Color(0xff0d373d)]),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '¿Qué empleo buscas?',
                    style: type(small ? 23 : 30, heavy, white),
                  ),
                  space,
                  bar,
                  gap,
                  Row(
                    children: [
                      const Icon(
                        Icons.lightbulb_outline_rounded,
                        color: aqua,
                        size: 16,
                      ),
                      gap,
                      Expanded(
                        child: Text(
                          'Prueba con «seguridad y salud para el trabajo» o «ventas sin experiencia en Cali».',
                          style: type(12.5, medium, dim),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final idea in _ideas)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              label: Text(idea),
                              labelStyle: type(12.5, bold, dim),
                              backgroundColor: const Color(0xff1a4246),
                              side: BorderSide.none,
                              shape: const StadiumBorder(),
                              onPressed: () => pick(term, idea),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (b.maxWidth > 985) ...[
              const SizedBox(width: 34),
              _Week(results),
            ],
          ],
        ),
      );
    },
  );
}

/// Ofertas publicadas en cada uno de los últimos siete días.
class _Week extends StatelessWidget {
  const _Week(this.results);
  final SearchResults results;

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(7, 0);
    for (final job in results.jobs) {
      if (job.published == null) continue;
      final days = results.today.difference(job.published!).inDays;
      if (days >= 0 && days < 7) counts[6 - days]++;
    }
    final top = math.max(1, counts.reduce(math.max));
    return SizedBox(
      width: 212,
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
                      height: 2 + 62 * counts[i] / top,
                      width: 19,
                      decoration: BoxDecoration(
                        color: i == 6 ? lime : aqua.withValues(alpha: .63),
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
    );
  }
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
              viewed: seen,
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
                      PortalBadge(j.portal),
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
                          Fact(
                            switch (key) {
                              'mode' => Icons.domain_outlined,
                              'experience' => Icons.work_outline_rounded,
                              'education' => Icons.school_outlined,
                              _ => Icons.description_outlined,
                            },
                            key == 'experience'
                                ? j.experienceLabel
                                : j.field(key),
                          ),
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
