import 'package:flutter/material.dart';

import 'design.dart';
import 'details.dart';
import 'jobs.dart';

String _shortName(String key, String value) => switch (key) {
  'salary' when (salaryOptions[value] ?? 0) > 0 =>
    'Desde \$${salaryOptions[value]} M',
  _ => value,
};

/// Botón redondeado de los filtros rápidos.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.active,
    this.menu = false,
  });
  final IconData icon;
  final String label;
  final bool active, menu;

  @override
  Widget build(BuildContext context) {
    final accent = switch (icon) {
      Icons.school_outlined ||
      Icons.calendar_today_outlined => const Color(0xff614aa0),
      Icons.home_work_outlined ||
      Icons.public_rounded => const Color(0xff20629b),
      Icons.emoji_people_rounded => const Color(0xff995019),
      _ => teal,
    };
    final color = active ? white : ink;
    return AnimatedContainer(
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: active
              ? [teal, const Color(0xff084138)]
              : [
                  white,
                  Color.alphaBlend(accent.withValues(alpha: .105), white),
                ],
        ),
        shadows: [
          BoxShadow(
            color: accent.withValues(alpha: active ? .18 : .10),
            offset: const Offset(0, 3),
            blurRadius: 8,
          ),
        ],
        shape: StadiumBorder(
          side: BorderSide(
            color: active ? teal : accent.withValues(alpha: .22),
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: active ? lime : accent),
          gap,
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: type(13.5, bold, color),
            ),
          ),
          if (menu) ...[
            const SizedBox(width: 4),
            Icon(Icons.expand_more_rounded, size: 18, color: color),
          ],
        ],
      ),
    );
  }
}

/// Cinco filtros a la vista. Los demás se abren en un solo panel.
class DiscoveryFilters extends StatelessWidget {
  const DiscoveryFilters({
    super.key,
    required this.filters,
    required this.jobs,
    required this.onChanged,
    required this.count,
  });

  final Filters filters;
  final List<Job> jobs;
  final VoidCallback onChanged;

  /// Ofertas que cumplen la selección actual.
  final int Function() count;

  static const _quick = {'practice', 'abroad', 'salary', 'published'};

  @override
  Widget build(BuildContext context) {
    final others = [
      for (final e in filters.selected.entries)
        if (!_quick.contains(e.key))
          for (final value in e.value)
            if (value != noExperience && value != 'Remoto') (e.key, value),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _toggle('practice', practiceFilter, Icons.school_outlined),
            _toggle('experience', noExperience, Icons.emoji_people_rounded),
            _toggle('mode', 'Remoto', Icons.home_work_outlined),
            _toggle('abroad', abroadFilter, Icons.public_rounded),
            _menu(
              'salary',
              'Salario',
              Icons.payments_outlined,
              salaryOptions.keys,
            ),
            _menu(
              'published',
              'Fecha',
              Icons.calendar_today_outlined,
              recency.keys,
            ),
            InkWell(
              key: const ValueKey('filter-more'),
              customBorder: const StadiumBorder(),
              onTap: () => panel(
                context,
                MoreFilters(
                  filters: filters,
                  jobs: jobs,
                  onChanged: onChanged,
                  count: count,
                ),
                width: 680,
              ),
              child: _Pill(
                icon: Icons.tune_rounded,
                label: others.isEmpty
                    ? 'Más filtros'
                    : 'Más filtros · ${others.length}',
                active: others.isNotEmpty,
              ),
            ),
            if (filters.count > 0)
              TextButton(
                onPressed: () {
                  filters.selected.clear();
                  onChanged();
                },
                child: const Text('Limpiar filtros'),
              ),
          ],
        ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (key, value) in others)
                InputChip(
                  label: Text(
                    value == unspecified
                        ? '${filterNames[key]} sin especificar'
                        : value,
                  ),
                  labelStyle: type(12.5, bold, teal),
                  backgroundColor: mint,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  deleteIconColor: teal,
                  deleteButtonTooltipMessage: 'Quitar $value',
                  onDeleted: () {
                    filters.toggle(key, value);
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _toggle(String key, String value, IconData icon) {
    final active = filters.selected[key]?.contains(value) ?? false;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        key: ValueKey('filter-$key'),
        customBorder: const StadiumBorder(),
        onTap: () {
          filters.toggle(key, value);
          onChanged();
        },
        child: _Pill(icon: icon, label: value, active: active),
      ),
    );
  }

  Widget _menu(
    String key,
    String title,
    IconData icon,
    Iterable<String> options,
  ) {
    final value = filters.selected[key]?.first;
    return PopupMenuButton<String>(
      key: ValueKey('filter-$key'),
      tooltip: filterNames[key],
      initialValue: value,
      color: white,
      position: PopupMenuPosition.under,
      shape: const RoundedRectangleBorder(borderRadius: corners),
      onSelected: (choice) {
        if (choice.isEmpty) {
          filters.selected.remove(key);
        } else if (choice != value) {
          filters.toggle(key, choice);
        }
        onChanged();
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: '',
          child: Text('Cualquiera', style: type(14)),
        ),
        for (final option in options)
          PopupMenuItem(
            key: ValueKey('option-$key-$option'),
            value: option,
            child: Text(
              option,
              style: type(
                14,
                option == value ? bold : FontWeight.w500,
                option == value ? teal : ink,
              ),
            ),
          ),
      ],
      child: _Pill(
        icon: icon,
        label: value == null ? title : _shortName(key, value),
        active: value != null,
        menu: true,
      ),
    );
  }
}

class MoreFilters extends StatefulWidget {
  const MoreFilters({
    super.key,
    required this.filters,
    required this.jobs,
    required this.onChanged,
    required this.count,
  });
  final Filters filters;
  final List<Job> jobs;
  final VoidCallback onChanged;
  final int Function() count;

  @override
  State<MoreFilters> createState() => _MoreFiltersState();
}

class _MoreFiltersState extends State<MoreFilters> {
  static const _sections = [
    'category',
    'experience',
    'contract',
    'mode',
    'education',
    'origin',
    'publisher',
  ];

  void change(VoidCallback update) {
    setState(update);
    widget.onChanged();
  }

  Map<String, int> options(String key) {
    final counts = <String, int>{
      for (final value in widget.filters.selected[key] ?? const <String>{})
        value: 0,
    };
    for (final job in widget.jobs) {
      final values = key == 'publisher'
          ? job.links.map((l) => l['publisher']).whereType<String>().toSet()
          : {job.filterValue(key)};
      for (final value in values) {
        counts[value] = (counts[value] ?? 0) + 1;
      }
    }
    // De más a menos ofertas. Lo que no está informado va al final.
    int last(String value) =>
        value == unspecified || value == otherArea ? 1 : 0;
    final labels = counts.keys.toList()
      ..sort((a, b) {
        if (last(a) != last(b)) return last(a) - last(b);
        if (key == 'experience') {
          return experienceGroups.indexOf(a) - experienceGroups.indexOf(b);
        }
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return {for (final label in labels) label: counts[label]!};
  }

  @override
  Widget build(BuildContext context) {
    final found = widget.count();
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle(context, 'Más filtros'),
          gap,
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final key in _sections) _section(key)],
              ),
            ),
          ),
          space,
          Row(
            children: [
              TextButton(
                onPressed: widget.filters.count == 0
                    ? null
                    : () => change(widget.filters.selected.clear),
                child: const Text('Limpiar'),
              ),
              space,
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    found == 0
                        ? 'Sin coincidencias'
                        : 'Ver $found ${found == 1 ? 'oferta' : 'ofertas'}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _section(String key) {
    final values = options(key);
    final selected = widget.filters.selected[key] ?? const <String>{};
    if (values.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(filterNames[key]!, style: type(14.5, heavy)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in values.entries)
                FilterChip(
                  key: ValueKey('option-$key-${e.key}'),
                  label: Text('${e.key}  ${e.value}'),
                  selected: selected.contains(e.key),
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  backgroundColor: const Color(0xfff0f8f6),
                  elevation: 1,
                  shadowColor: const Color(0x33007869),
                  selectedColor: night,
                  labelStyle: type(
                    13,
                    bold,
                    selected.contains(e.key) ? lime : ink,
                  ),
                  side: BorderSide(
                    color: selected.contains(e.key) ? night : border,
                  ),
                  onSelected: (_) =>
                      change(() => widget.filters.toggle(key, e.key)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
