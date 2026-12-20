import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'design.dart';
import 'details.dart';
import 'discovery.dart';
import 'entry.dart';
import 'jobs.dart';
import 'portals.dart';
import 'search_banner.dart';

void main() => runApp(Camello(api: JobApi()));

class Camello extends StatelessWidget {
  const Camello({super.key, required this.api});
  final JobApi api;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Camello · Empleo en Colombia',
    debugShowCheckedModeBanner: false,
    locale: const Locale('es', 'CO'),
    supportedLocales: const [Locale('es', 'CO')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: camelloTheme(),
    home: Entrance(
      api: api,
      builder: (account, logout) =>
          Home(api: api, account: account, logout: logout),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.api,
    required this.account,
    required this.logout,
  });
  final Account account;
  final Future<void> Function() logout;
  final JobApi api;
  @override
  State<Home> createState() => _HomeState();
}

String countLabel(int n) =>
    '${NumberFormat.decimalPattern('es_CO').format(n)} ${n == 1 ? "oferta" : "ofertas"}';

const pages = ['Buscar empleo', 'Guardados', 'Postulaciones', 'Mis búsquedas'];
const icons = [
  Icons.search_rounded,
  Icons.bookmark_border_rounded,
  Icons.work_outline_rounded,
  Icons.manage_search_rounded,
];
const sorts = [
  'Relevancia',
  'Más recientes',
  'Mayor salario',
  'Próximas a vencer',
];

class _HomeState extends State<Home> {
  final term = TextEditingController(), city = TextEditingController();
  final scroll = ScrollController();
  late final book = Notebook(widget.account.user!['uid']);
  late final name = widget.account.user!['name'].toString().split(' ').first;
  bool stack = false;
  String viewed = 'Todas';
  late final results = SearchResults(widget.api);
  final comparison = <String, Job>{};
  Filters filters = Filters();
  int tab = 0, limit = 12;
  String sort = sorts[1];
  Timer? poll;

  @override
  void initState() {
    super.initState();
    results.addListener(changed);
    results.search('', '');
    book.restore().then((ok) {
      if (!mounted) return;
      setState(() {});
      if (!ok) {
        notice(
          context,
          'No pudimos recuperar los datos guardados en este navegador.',
        );
      }
    });
  }

  void changed() {
    poll?.cancel();
    if (!results.busy && results.page == 1 && results.error == null) {
      poll = Timer(
        Duration(seconds: results.loading ? 3 : 30),
        () => results.search(results.query, results.city, poll: true),
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    poll?.cancel();
    results.dispose();
    term.dispose();
    city.dispose();
    scroll.dispose();
    super.dispose();
  }

  void go(int page) {
    setState(() {
      tab = page;
      limit = 12;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void submit() {
    FocusScope.of(context).unfocus();
    go(0);
    results.search(term.text, city.text);
  }

  void reset() {
    term.clear();
    city.clear();
    viewed = "Todas";
    filters = Filters();
    sort = sorts[1];
    submit();
  }

  Future<void> persist() async {
    setState(() {});
    if (!await book.store() && mounted) {
      notice(context, 'No se pudo guardar en este navegador.');
    }
  }

  void saveSearch() {
    final item = <String, dynamic>{
      'query': results.query,
      'city': results.city,
      'filters': filters.toJson(),
      'sort': sort,
    };
    if (book.searches.any((e) => jsonEncode(e) == jsonEncode(item))) {
      notice(context, 'Esta búsqueda ya está en Mis búsquedas.');
      return;
    }
    book.searches.insert(0, item);
    persist();
    notice(context, 'Búsqueda guardada. Puedes repetirla desde Mis búsquedas.');
  }

  Future<void> mark(Job job) async {
    final fresh = widget.account.views.add(job.id);
    setState(() {});
    try {
      await widget.account.post('view', {'id': job.id});
    } catch (e) {
      if (!mounted) return;
      if (fresh) setState(() => widget.account.views.remove(job.id));
      notice(
        context,
        e is StateError ? e.message : 'No se pudo guardar la vista.',
      );
    }
  }

  void showDetails(Job job) {
    mark(job);
    panel(
      context,
      Details(
        job: job,
        book: book,
        api: widget.api,
        onChange: () {
          for (final item in [
            comparison[job.id],
            ...results.jobs.where((e) => e.id == job.id),
          ]) {
            if (item != null && job.salaryMin != null) {
              for (final k in ['salaryMin', 'salaryMax', 'currency']) {
                item.data[k] = job.data[k];
              }
            }
          }
          persist();
        },
        today: results.today,
      ),
      width: 670,
    );
  }

  void sources() => panel(context, Coverage(results));
  void compare(Job j) {
    if (comparison.length == 3 && !comparison.containsKey(j.id)) {
      notice(
        context,
        'Puedes comparar hasta tres ofertas. Quita una para añadir otra.',
      );
      return;
    }
    setState(() {
      if (comparison.remove(j.id) == null) comparison[j.id] = j;
    });
  }

  List<Job> get filtered {
    if (tab != 0) {
      return (tab == 1 ? book.saved : book.applied).values
          .toList()
          .reversed
          .toList();
    }
    final items = results.jobs
        .where(
          (job) =>
              filters.matches(job, results.today) &&
              (viewed == 'Todas' ||
                  (viewed == 'Vistas') ==
                      widget.account.views.contains(job.id)),
        )
        .toList();
    switch (sort) {
      case 'Mayor salario':
        items.sort((a, b) => (b.salaryMin ?? 0).compareTo(a.salaryMin ?? 0));
      case 'Más recientes':
        items.sort((a, b) {
          final date = b.field('published').compareTo(a.field('published'));
          if (date != 0) return date;
          return (b.publishedAt ?? 0).compareTo(a.publishedAt ?? 0);
        });
      case 'Próximas a vencer':
        items.sort(
          (a, b) => (a.expires ?? DateTime(3000)).compareTo(
            b.expires ?? DateTime(3000),
          ),
        );
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < 990;
    final pad = width < 620 ? 14.0 : 32.0;
    final listings = filtered;
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(mobile ? 62 : 76),
        child: header(mobile, pad),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (comparison.isNotEmpty)
            Material(
              color: ink,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        comparison.length == 1
                            ? 'Elige otra oferta'
                            : '${comparison.length} seleccionadas',
                        style: type(13, medium, white),
                      ),
                    ),
                    space,
                    FilledButton(
                      onPressed: comparison.length < 2
                          ? null
                          : () => panel(
                              context,
                              Comparison(
                                comparison.values.toList(),
                                showDetails,
                              ),
                              width: 860,
                            ),
                      style: FilledButton.styleFrom(
                        backgroundColor: mint,
                        foregroundColor: teal,
                        disabledForegroundColor: border,
                      ),
                      child: const Text('Comparar'),
                    ),
                    IconButton(
                      onPressed: () => setState(comparison.clear),
                      tooltip: 'Vaciar comparación',
                      icon: const Icon(Icons.close_rounded, color: white),
                    ),
                  ],
                ),
              ),
            ),
          if (mobile)
            NavigationBar(
              height: 70,
              selectedIndex: tab,
              onDestinationSelected: go,
              indicatorColor: mint,
              backgroundColor: white,
              surfaceTintColor: Colors.transparent,
              labelTextStyle: WidgetStatePropertyAll(type(11, medium)),
              destinations: [
                for (var i = 0; i < pages.length; i++)
                  NavigationDestination(
                    icon: Icon(icons[i], color: tab == i ? teal : muted),
                    label: ['Buscar', 'Guardados', 'Procesos', 'Búsquedas'][i],
                  ),
              ],
            ),
        ],
      ),
      body: SingleChildScrollView(
        controller: scroll,
        child: Center(
          child: Container(
            constraints: BoxConstraints(
              maxWidth: tab == 0 ? 1220 + 2 * pad : 900,
            ),
            padding: EdgeInsets.fromLTRB(pad, width < 620 ? 14 : 24, pad, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tab == 0) ...[
                  Criteria(
                    name: name,
                    term: term,
                    city: city,
                    results: results,
                    onSearch: submit,
                  ),
                  const SizedBox(height: 18),
                  if (width < 720)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      leading: const Icon(Icons.tune_rounded, color: teal),
                      title: Text(
                        filters.count == 0
                            ? 'Ajustar condiciones'
                            : 'Condiciones (${filters.count})',
                        style: type(15, bold),
                      ),
                      children: [conditions(), space],
                    )
                  else
                    conditions(),
                  if (results.jobs.isNotEmpty) ...[gap, portalFilters()],
                  const SizedBox(height: 18),
                  toolbar(listings.length, width < 750),
                  if (results.error != null) alert(results.error!, retry: true),
                  if (results.warning != null)
                    alert(results.warning!, retry: true)
                  else if (results.incomplete)
                    alert(
                      'Cobertura parcial. Revisa el estado de las fuentes.',
                    ),
                  if (results.loading || results.busy) ...[
                    const LinearProgressIndicator(minHeight: 2),
                    gap,
                    Text(
                      results.busy
                          ? 'Buscando ofertas…'
                          : 'Consultando las demás fuentes…',
                      style: type(13, medium, muted),
                    ),
                    space,
                  ],
                  if (listings.isNotEmpty ||
                      !(results.busy ||
                          results.loading ||
                          results.error != null))
                    offers(listings),
                  portals(mobile),
                ] else ...[
                  Text(pages[tab], style: type(28, heavy)),
                  gap,
                  Text(
                    [
                      '',
                      'Revisa tus ofertas favoritas y compáralas antes de postularte.',
                      'Abre una oferta para actualizar su estado. El seguimiento es manual.',
                      'Repite una consulta con sus filtros para ver las ofertas disponibles.',
                    ][tab],
                    style: type(14, medium, muted),
                  ),
                  gap,
                  Text(
                    'Guardado solo en este navegador.',
                    style: type(12.5, medium, muted),
                  ),
                  space,
                  if (tab == 3) savedSearches() else offers(listings),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget header(bool mobile, double pad) => Material(
    color: white,
    child: SafeArea(
      bottom: false,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: border)),
        ),
        child: Center(
          child: Container(
            constraints: BoxConstraints(maxWidth: 1220 + 2 * pad),
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                InkWell(
                  onTap: reset,
                  borderRadius: smallCorners,
                  child: const Brand(),
                ),
                if (!mobile) ...[
                  const Spacer(),
                  for (var i = 0; i < pages.length; i++)
                    InkWell(
                      onTap: () => go(i),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: MediaQuery.sizeOf(context).width > 1100
                              ? 17
                              : 9,
                        ),
                        height: 76,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 3,
                              color: tab == i ? teal : Colors.transparent,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              icons[i],
                              size: 20,
                              color: tab == i ? teal : muted,
                            ),
                            gap,
                            Text(
                              pages[i],
                              style: type(
                                13.5,
                                tab == i ? bold : medium,
                                tab == i ? teal : muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                const Spacer(),
                TextButton.icon(
                  onPressed: sources,
                  icon: Icon(
                    Icons.layers_outlined,
                    size: 20,
                    color: results.incomplete ? Colors.orange.shade800 : muted,
                  ),
                  label: Text('Fuentes', style: type(13, medium, muted)),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Mi perfil',
                  onSelected: (_) => widget.logout(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      enabled: false,
                      child: Text(name, style: type(14, bold)),
                    ),
                    const PopupMenuItem(
                      value: 'logout',
                      child: Text('Cerrar sesión'),
                    ),
                  ],
                  child: CircleAvatar(
                    backgroundColor: mint,
                    radius: 18,
                    child: Text(
                      name[0].toUpperCase(),
                      style: type(15, heavy, teal),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget portals(bool mobile) {
    if (MediaQuery.sizeOf(context).width < 750) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: TextButton.icon(
          icon: const Icon(Icons.open_in_new_rounded, size: 17),
          onPressed: sources,
          label: const Text('Buscar también en otros portales'),
        ),
      );
    }
    final links = portalLinks(results.query, results.city);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: mobile ? 10 : 14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Text('Buscar también en', style: type(13, medium, muted)),
            gap,
            for (final e in links.entries.take(5))
              TextButton(
                onPressed: () => openLink(context, e.value),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Row(
                  children: [
                    Text(e.key, style: type(13, bold, const Color(0xff385467))),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.north_east_rounded,
                      size: 14,
                      color: muted,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget conditions() => DiscoveryFilters(
    filters: filters,
    jobs: results.jobs,
    onChanged: () => setState(() => limit = 12),
  );

  Widget portalFilters() {
    final counts = <String, int>{
      for (final portal in filters.selected['publisher'] ?? <String>{})
        portal: 0,
    };
    for (final job in results.jobs) {
      for (final portal
          in job.links
              .map((link) => link['publisher'])
              .whereType<String>()
              .toSet()) {
        counts[portal] = (counts[portal] ?? 0) + 1;
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text('${entry.key}  ${entry.value}'),
                selected:
                    filters.selected['publisher']?.contains(entry.key) ?? false,
                selectedColor: portalColor(entry.key).withValues(alpha: .15),
                labelStyle: type(12, bold, portalColor(entry.key)),
                side: BorderSide(
                  color: portalColor(entry.key).withValues(alpha: .28),
                ),
                backgroundColor: white,
                onSelected: (_) => setState(() {
                  filters.toggle('publisher', entry.key);
                  limit = 12;
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget toolbar(int count, bool narrow) {
    final title = Text(countLabel(count), style: type(narrow ? 21 : 24, heavy));
    final ordering = PopupMenuButton<String>(
      tooltip: 'Ordenar ofertas',
      initialValue: sort,
      onSelected: (s) => setState(() => sort = s),
      itemBuilder: (context) => [
        for (final s in sorts) PopupMenuItem(value: s, child: Text(s)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!narrow && MediaQuery.sizeOf(context).width > 1080)
              Text('Ordenar por  ', style: type(13, medium, muted)),
            Text(sort, style: type(13, bold)),
            const SizedBox(width: 5),
            const Icon(Icons.expand_more_rounded, size: 18),
          ],
        ),
      ),
    );
    final save = TextButton.icon(
      onPressed: saveSearch,
      icon: const Icon(Icons.bookmark_add_outlined, size: 20),
      label: const Text('Guardar búsqueda'),
    );
    final history = PopupMenuButton<String>(
      tooltip: 'Historial de vistas',
      initialValue: viewed,
      onSelected: (v) => setState(() => viewed = v),
      itemBuilder: (_) => [
        for (final v in ['Todas', 'Sin abrir', 'Vistas'])
          PopupMenuItem(value: v, child: Text(v)),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.visibility_outlined, size: 17, color: teal),
          gap,
          Text(viewed, style: type(13, bold, teal)),
          const Icon(Icons.expand_more_rounded, size: 18, color: teal),
        ],
      ),
    );
    final view = IconButton(
      tooltip: stack ? 'Ver lista' : 'Ver una a una',
      onPressed: () => setState(() => stack = !stack),
      icon: Icon(
        stack ? Icons.view_list_outlined : Icons.view_carousel_outlined,
        color: teal,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 6,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              title,
              if (!results.busy &&
                  !results.loading &&
                  results.sources.isNotEmpty)
                TextButton.icon(
                  onPressed: () => results.search(results.query, results.city),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Actualizar'),
                ),
              save,
            ],
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: narrow ? 8 : 17,
            children: [
              history,
              ordering,
              view,
              if (results.query.isNotEmpty ||
                  results.city.isNotEmpty ||
                  filters.count > 0 ||
                  viewed != 'Todas')
                TextButton(onPressed: reset, child: const Text('Limpiar todo')),
            ],
          ),
        ],
      ),
    );
  }

  Widget alert(String message, {bool retry = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Surface(
      padding: 12,
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: muted),
          gap,
          Expanded(child: Text(message, style: type(13, medium))),
          TextButton(
            onPressed: retry
                ? () => results.search(results.query, results.city)
                : sources,
            child: Text(retry ? 'Reintentar' : 'Fuentes'),
          ),
        ],
      ),
    ),
  );

  Widget offers(List<Job> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (items.isEmpty) empty(),
      if (tab == 0 && stack && items.isNotEmpty)
        Spotlight(
          key: ValueKey(
            [
              results.query,
              results.city,
              filters.toJson(),
              sort,
              viewed,
            ].join('|'),
          ),
          jobs: items,
          open: showDetails,
          save: (j) {
            book.saveJob(j);
            persist();
          },
          compare: compare,
          selected: comparison.keys.toSet(),
          seen: widget.account.views,
          book: book,
          today: results.today,
        )
      else
        for (final job in items.take(limit))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: JobCard(
              job: job,
              saved: book.saved.containsKey(job.id),
              step:
                  book.steps[job.id] ??
                  (widget.account.views.contains(job.id) ? 'Vista' : null),
              today: results.today,
              toggle: () {
                book.saveJob(job);
                persist();
              },
              onOpen: () => showDetails(job),
              compare: () => compare(job),
              selected: comparison.containsKey(job.id),
            ),
          ),
      if ((!stack || tab != 0) && items.length > limit)
        Center(
          child: OutlinedButton(
            onPressed: () => setState(() => limit += 12),
            child: Text('Ver ${countLabel(min(12, items.length - limit))} más'),
          ),
        ),
      if (tab == 0 && results.more) ...[
        space,
        Center(
          child: TextButton.icon(
            onPressed: results.busy
                ? null
                : () {
                    setState(() => limit = items.length + 12);
                    results.search(results.query, results.city, append: true);
                  },
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: const Text(
              'Consultar más en el servicio público',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
      if (tab == 0 && limit > 12)
        Center(
          child: TextButton(
            onPressed: () => scroll.jumpTo(0),
            child: const Text('Volver arriba'),
          ),
        ),
    ],
  );

  Widget empty() => Surface(
    padding: 30,
    child: Column(
      children: [
        Icon(icons[tab], size: 38, color: teal),
        space,
        Text(
          [
            'No hay coincidencias en las ofertas consultadas',
            'Aún no has guardado ofertas',
            'Aún no tienes postulaciones',
            'Aún no hay búsquedas guardadas',
          ][tab],
          style: type(18, bold),
          textAlign: TextAlign.center,
        ),
        gap,
        Text(
          [
            'Prueba otro cargo o quita algún filtro. También puedes ampliar la búsqueda en otros portales.',
            'Usa el marcador de una oferta para consultarla después.',
            'En el detalle de la oferta selecciona el estado de tu postulación.',
            'Usa «Guardar búsqueda» en la lista de resultados.',
          ][tab],
          textAlign: TextAlign.center,
          style: type(14, medium, muted),
        ),
        space,
        FilledButton(
          onPressed: tab == 0 ? reset : () => go(0),
          child: Text(tab == 0 ? 'Ver todas las ofertas' : 'Buscar empleo'),
        ),
        if (tab == 0)
          TextButton(
            onPressed: sources,
            child: const Text('Explorar otros portales'),
          ),
      ],
    ),
  );

  Widget savedSearches() => book.searches.isEmpty
      ? empty()
      : Column(
          children: [
            for (final item in book.searches)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Surface(
                  onTap: () {
                    term.text = item['query'];
                    city.text = item['city'];
                    filters = Filters(item['filters']);
                    sort = item['sort'];
                    submit();
                  },
                  child: Row(
                    children: [
                      const Icon(Icons.manage_search_rounded, color: teal),
                      space,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['query'] == ''
                                  ? 'Todas las profesiones'
                                  : item['query'],
                              style: type(17, bold),
                            ),
                            gap,
                            Text(
                              [
                                item['city'] == '' ? 'Colombia' : item['city'],
                                ...Filters(
                                  item['filters'],
                                ).selected.values.expand((s) => s),
                                item['sort'],
                              ].join('  ·  '),
                              style: type(13, medium, muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          book.searches.remove(item);
                          persist();
                        },
                        tooltip: 'Eliminar búsqueda',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: muted,
                        ),
                      ),
                      const Icon(Icons.arrow_forward_rounded, color: teal),
                    ],
                  ),
                ),
              ),
          ],
        );
}
