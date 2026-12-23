import 'package:flutter/material.dart';
import 'design.dart';
import 'details.dart';
import 'jobs.dart';

typedef OriginOption = ({String field, String name, int count});

/// Se cuentan las vacantes, no los enlaces. Una vacante puede tener varios portales.
List<OriginOption> originOptions(List<Job> jobs, Filters filters) {
  final counts = <(String, String), int>{};
  for (final field in ['company', 'publisher']) {
    for (final name in filters.selected[field] ?? const <String>{}) {
      counts[(field, name)] = 0;
    }
  }
  for (final job in jobs) {
    if (job.hasCompany &&
        !const {
          'confidencial',
          'empresa confidencial',
          'no informada',
        }.contains(fold(job.company))) {
      counts.update(('company', job.company), (n) => n + 1, ifAbsent: () => 1);
    }
    for (final portal in job.publishers) {
      if (portal != job.company ||
          filters.selected['publisher']?.contains(portal) == true) {
        counts.update(('publisher', portal), (n) => n + 1, ifAbsent: () => 1);
      }
    }
  }
  final result = [
    for (final entry in counts.entries)
      (field: entry.key.$1, name: entry.key.$2, count: entry.value),
  ];
  result.sort(
    (a, b) => a.count == b.count
        ? a.name.compareTo(b.name)
        : b.count.compareTo(a.count),
  );
  return result;
}

class OriginFilters extends StatelessWidget {
  const OriginFilters({
    super.key,
    required this.options,
    required this.filters,
    required this.onChanged,
  });
  final List<OriginOption> options;
  final Filters filters;
  final VoidCallback onChanged;
  bool active(OriginOption o) =>
      filters.selected[o.field]?.contains(o.name) ?? false;

  void clear() {
    filters.selected.remove('publisher');
    filters.selected.remove('company');
    onChanged();
  }

  Widget chip(OriginOption option, {VoidCallback? refresh}) {
    final tile = refresh != null;
    final chosen = active(option);
    final portal = option.field == 'publisher';
    final label = option.name == 'Servicio Público de Empleo'
        ? 'SPE'
        : option.name;
    final base = portalColor(option.name);
    const palette = [
      Color(0xff145990),
      Color(0xff6d438f),
      Color(0xff914626),
      Color(0xff106859),
      Color(0xff963563),
    ];
    final color = portal || base != portalColor('')
        ? base
        : palette[option.name.runes.fold<int>(0, (a, b) => a + b) %
              palette.length];
    return Tooltip(
      message: '${filterNames[option.field]} · ${option.name}',
      child: Semantics(
        button: true,
        selected: chosen,
        child: Material(
          color: chosen
              ? color
              : Color.alphaBlend(color.withValues(alpha: .095), white),
          shape: StadiumBorder(
            side: BorderSide(color: color.withValues(alpha: .26)),
          ),
          elevation: chosen ? 3 : 1,
          shadowColor: color.withValues(alpha: .25),
          child: InkWell(
            key: ValueKey('origin-${option.field}-${option.name}'),
            customBorder: const StadiumBorder(),
            onTap: () {
              filters.toggle(option.field, option.name);
              onChanged();
              refresh?.call();
            },
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tile ? 16 : 11,
                vertical: 8,
              ),
              child: Row(
                mainAxisSize: tile ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  Icon(
                    chosen
                        ? Icons.check_rounded
                        : portal
                        ? Icons.language_rounded
                        : Icons.business_rounded,
                    size: tile ? 21 : 15,
                    color: chosen ? white : color,
                  ),
                  SizedBox(width: tile ? 9 : 5),
                  Flexible(
                    fit: tile ? FlexFit.tight : FlexFit.loose,
                    child: Text(
                      label,
                      maxLines: tile ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: type(tile ? 14 : 12, bold, chosen ? white : color),
                    ),
                  ),
                  gap,
                  Text(
                    '${option.count}',
                    style: type(tile ? 14 : 11, heavy, chosen ? white : color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void showAll(BuildContext context) {
    var search = '';
    final names = {for (final o in options) o: fold(o.name.trim())};
    final sorted = [...options]..sort((a, b) => names[a]!.compareTo(names[b]!));
    panel(
      context,
      StatefulBuilder(
        builder: (context, update) {
          final visible = sorted
              .where((o) => search.isEmpty || names[o]!.contains(search))
              .toList();
          return Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                dialogTitle(context, 'Empresas y portales'),
                gap,
                Text(
                  'De A a Z · Elige una o varias opciones.',
                  style: type(13, medium, muted),
                ),
                space,
                TextField(
                  onChanged: (value) =>
                      update(() => search = fold(value.trim())),
                  decoration: const InputDecoration(
                    hintText: 'Buscar empresa o portal',
                    prefixIcon: Icon(Icons.search_rounded, color: teal),
                    filled: true,
                    fillColor: paper,
                    border: OutlineInputBorder(
                      borderRadius: corners,
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                gap,
                Flexible(
                  child: visible.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            'Sin coincidencias en estas ofertas.',
                            style: type(13, medium, muted),
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, box) {
                            final columns = box.maxWidth >= 730
                                ? 3
                                : box.maxWidth >= 464
                                ? 2
                                : 1;
                            return GridView.builder(
                              key: ValueKey(search),
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                vertical: 6,
                                horizontal: 3,
                              ),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    mainAxisExtent:
                                        28 +
                                        MediaQuery.textScalerOf(
                                          context,
                                        ).scale(36),
                                    mainAxisSpacing: 12,
                                    crossAxisSpacing: 12,
                                  ),
                              itemCount: visible.length,
                              itemBuilder: (_, i) => chip(
                                visible[i],
                                refresh: () => update(() {}),
                              ),
                            );
                          },
                        ),
                ),
                gap,
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: filters.hasOrigins
                          ? () {
                              clear();
                              update(() {});
                            }
                          : null,
                      child: const Text('Limpiar'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Listo'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
      width: 856,
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = options.where(active);
    final companies = options.where((o) => o.field == 'company').toList();
    final portals = options.where((o) => o.field == 'publisher').toList();
    final preferred = [
      for (final name in ['drummond', 'cerrejon', 'rappi', 'teleperformance'])
        ...companies.where((o) => fold(o.name).split(' ').first == name),
    ];
    final order = {
      ...selected,
      ...preferred.take(1),
      ...portals.where((o) => o.name == 'Magneto'),
      ...preferred.take(2),
      ...portals.take(4),
      ...companies,
      ...portals,
    };
    final width = MediaQuery.sizeOf(context).width;
    final limit = width < 620
        ? 3
        : width < 1000
        ? 4
        : filters.hasOrigins
        ? 6
        : 7;
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Wrap(
        spacing: 7,
        runSpacing: 7,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            key: const ValueKey('all-origins'),
            onPressed: () => showAll(context),
            style: TextButton.styleFrom(
              backgroundColor: mint,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            ),
            icon: const Icon(Icons.tune_rounded, size: 16),
            label: Text(
              filters.hasOrigins
                  ? 'Empresas y portales · ${selected.length}'
                  : 'Empresas y portales',
              style: type(12, bold, teal),
            ),
          ),
          if (filters.hasOrigins)
            IconButton(
              tooltip: 'Quitar empresas y portales',
              onPressed: clear,
              icon: const Icon(Icons.close_rounded, size: 17),
            ),
          for (final option in order.take(limit))
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 196),
              child: chip(option),
            ),
          if (options.length > limit)
            TextButton(
              onPressed: () => showAll(context),
              child: const Text('Ver todas'),
            ),
        ],
      ),
    );
  }
}
