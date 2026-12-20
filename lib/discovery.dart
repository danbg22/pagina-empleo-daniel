import 'package:flutter/material.dart';

import 'design.dart';
import 'jobs.dart';

const _icons = {
  'mode': Icons.home_work_outlined,
  'salary': Icons.payments_outlined,
  'published': Icons.calendar_today_outlined,
  'contract': Icons.assignment_outlined,
  'publisher': Icons.language_rounded,
  'experience': Icons.work_outline_rounded,
  'education': Icons.school_outlined,
  'category': Icons.grid_view_rounded,
};

String _shortName(String key) => switch (key) {
  'salary' => 'Salario',
  'published' => 'Publicación',
  'contract' => 'Contrato',
  'education' => 'Estudios',
  'category' => 'Área',
  _ => filterNames[key]!,
};

class DiscoveryFilters extends StatelessWidget {
  const DiscoveryFilters({
    super.key,
    required this.filters,
    required this.jobs,
    required this.onChanged,
  });

  final Filters filters;
  final List<Job> jobs;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final cell = width >= 560
          ? null
          : width < 280 || MediaQuery.textScalerOf(context).scale(13) > 17
          ? width
          : (width - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final field in filterNames.keys)
            SizedBox(
              width: cell,
              child: _chip(context, field, stretch: cell != null),
            ),
          if (filters.count > 1)
            TextButton.icon(
              onPressed: () {
                filters.selected.clear();
                onChanged();
              },
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Limpiar filtros'),
            ),
        ],
      );
    },
  );

  Widget _chip(BuildContext context, String field, {required bool stretch}) {
    final values = filters.selected[field] ?? const <String>{};
    final selected = values.isNotEmpty;
    final title = _shortName(field);
    final label = switch (values.length) {
      0 => title,
      1
          when stretch &&
              field == 'salary' &&
              (salaryOptions[values.single] ?? 0) > 0 =>
        'Desde \$${salaryOptions[values.single]} M',
      1
          when stretch &&
              field == 'published' &&
              (recency[values.single] ?? 0) > 1 =>
        '${recency[values.single]} días',
      1 => values.single,
      _ => '$title · ${values.length}',
    };
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return MenuAnchor(
      animated: !reduced,
      alignmentOffset: const Offset(0, 6),
      crossAxisUnconstrained: false,
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(white),
        shadowColor: WidgetStatePropertyAll(Color(0x44132A44)),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        elevation: WidgetStatePropertyAll(12),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: corners),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: border)),
        maximumSize: WidgetStatePropertyAll(Size(320, 390)),
        minimumSize: WidgetStatePropertyAll(Size(278, 0)),
        padding: WidgetStatePropertyAll(EdgeInsets.all(6)),
      ),
      // Calcular los valores de esta categoría solo al desplegarla.
      menuChildren: [
        Builder(builder: (context) => _choices(context, field, values)),
      ],
      builder: (context, controller, _) {
        final active = selected || controller.isOpen;
        return AnimatedSize(
          duration: duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerLeft,
          child: AnimatedContainer(
            duration: duration,
            constraints: const BoxConstraints(maxWidth: 246),
            decoration: ShapeDecoration(
              color: active ? mint : white,
              shape: StadiumBorder(
                side: BorderSide(color: active ? teal : border),
              ),
            ),
            child: Material(
              color: Colors.transparent,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    fit: stretch ? FlexFit.tight : FlexFit.loose,
                    child: Semantics(
                      label: selected
                          ? '${filterNames[field]}, ${values.join(', ')}'
                          : null,
                      selected: selected,
                      expanded: controller.isOpen,
                      child: TextButton(
                        key: ValueKey('filter-$field'),
                        onPressed: () => controller.isOpen
                            ? controller.close()
                            : controller.open(),
                        style: TextButton.styleFrom(
                          alignment: Alignment.centerLeft,
                          minimumSize: const Size(0, 42),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.standard,
                          padding: EdgeInsets.fromLTRB(
                            stretch ? 10 : 12,
                            8,
                            selected
                                ? 0
                                : stretch
                                ? 6
                                : 9,
                            8,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _icons[field],
                              size: 17,
                              color: active ? teal : muted,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              fit: stretch ? FlexFit.tight : FlexFit.loose,
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                                style: type(13, bold, active ? teal : ink),
                              ),
                            ),
                            if (!selected) ...[
                              const SizedBox(width: 4),
                              AnimatedRotation(
                                duration: duration,
                                turns: controller.isOpen ? .5 : 0,
                                child: const Icon(
                                  Icons.expand_more_rounded,
                                  size: 17,
                                  color: muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (selected)
                    IconButton(
                      tooltip: 'Quitar ${filterNames[field]}',
                      onPressed: () {
                        controller.close();
                        filters.selected.remove(field);
                        onChanged();
                      },
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: teal,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Map<String, int> _options(String field) {
    if (field == 'salary') return salaryOptions;
    if (field == 'published') {
      return Map.fromEntries(recency.entries.where((e) => e.value <= 7));
    }
    final counts = <String, int>{
      for (final value in filters.selected[field] ?? const <String>{}) value: 0,
    };
    for (final job in jobs) {
      final values = field == 'publisher' && job.data['links'] is List
          ? job.links
                .map((link) => link['publisher'])
                .whereType<String>()
                .toSet()
          : [job.field(field)];
      for (final value in values) {
        if (value.isNotEmpty) counts[value] = (counts[value] ?? 0) + 1;
      }
    }
    final labels = counts.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final label in labels) label: counts[label]!};
  }

  Widget _choices(BuildContext context, String field, Set<String> selected) {
    final single = field == 'salary' || field == 'published';
    final options = _options(field);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(filterNames[field]!, style: type(14, heavy)),
        ),
        if (options.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Sin datos en estas ofertas',
              style: type(13, medium, muted),
            ),
          ),
        for (final entry in options.entries)
          _option(
            context,
            field,
            entry.key,
            single ? null : entry.value,
            selected.contains(entry.key),
            autofocus: entry.key == options.keys.first,
          ),
        if (!single) ...[
          line,
          MenuItemButton(
            autofocus: options.isEmpty,
            // MenuItemButton cierra el menú al activarse.
            onPressed: () {},
            trailingIcon: const Icon(Icons.done_rounded, color: teal, size: 18),
            child: Text('Listo', style: type(13, bold, teal)),
          ),
        ],
      ],
    );
  }

  Widget _option(
    BuildContext context,
    String field,
    String value,
    int? count,
    bool checked, {
    required bool autofocus,
  }) {
    final single = count == null;
    return MenuItemButton(
      key: ValueKey('option-$field-$value'),
      autofocus: autofocus,
      closeOnActivate: single,
      overflowAxis: Axis.vertical,
      onPressed: () {
        filters.toggle(field, value);
        onChanged();
      },
      style: MenuItemButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: const RoundedRectangleBorder(borderRadius: smallCorners),
        backgroundColor: checked ? mint : white,
      ),
      leadingIcon: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        switchInCurve: Curves.easeOutBack,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: Icon(
          switch ((single, checked)) {
            (true, true) => Icons.radio_button_checked,
            (true, false) => Icons.radio_button_off,
            (false, true) => Icons.check_box_rounded,
            (false, false) => Icons.check_box_outline_blank_rounded,
          },
          key: ValueKey(checked),
          color: checked ? teal : muted,
          size: 19,
        ),
      ),
      trailingIcon: single
          ? null
          : Text('$count', style: type(12.5, medium, muted)),
      child: Semantics(
        checked: checked,
        inMutuallyExclusiveGroup: single,
        child: Text(
          value,
          style: type(13.5, checked ? bold : medium, checked ? teal : ink),
        ),
      ),
    );
  }
}
