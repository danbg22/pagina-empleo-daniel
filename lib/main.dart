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
      builder: (account, logout, openProfile, market) => Home(
        initial: market,
        api: api,
        account: account,
        logout: logout,
        openProfile: openProfile,
      ),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.api,
    required this.account,
    required this.logout,
    required this.openProfile,
    this.initial,
  });
  final SearchResults? initial;
  final Account account;
  final void Function(bool create) openProfile;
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
  late final bool guest = widget.account.user == null;
  late final book = Notebook(guest ? '' : widget.account.user!['uid']);
  late final name = guest
      ? ''
      : widget.account.user!['name'].toString().split(' ').first;
  Set<String> get seen => guest ? book.views : widget.account.views;
  int savedCount = 0;
  bool invited = false;
  bool stack = false;
  String viewed = 'Todas';
  late final results = SearchResults(widget.api);
  final comparison = <String, Job>{};
  Filters filters = Filters();
  int tab = 0, limit = 12;
  String sort = sorts[0];
  Timer? poll;

  @override
  void initState() {
    super.initState();
    results.addListener(changed);
    if (widget.initial?.jobs.isNotEmpty ?? false) {
      results.adopt(widget.initial!);
      changed();
    } else {
      results.search('', '');
    }
    book.restore().then((ok) {
      if (!mounted) return;
      setState(() => savedCount = book.saved.length);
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
        Duration(seconds: results.loading ? 5 : 30),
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
    results.search(term.text, city.text, practices: filters.practices);
  }

  void reset() {
    term.clear();
    city.clear();
    viewed = "Todas";
    filters = Filters();
    sort = sorts[0];
    submit();
  }

  /// Las prácticas se consultan aparte para traer más de las ya cargadas.
  void refine() {
    setState(() => limit = 12);
    if (filters.practices != results.practices) {
      results.search(results.query, results.city, practices: filters.practices);
    }
  }

  Future<void> persist() async {
    final added = book.saved.length > savedCount;
    savedCount = book.saved.length;
    setState(() {});
    final stored = await book.store();
    if (!mounted) return;
    if (!stored) {
      notice(context, 'No se pudo guardar en este navegador.');
    } else if (guest && added && !invited) {
      invited = true;
      notice(
        context,
        'Oferta guardada en este navegador. El perfil es opcional.',
        action: SnackBarAction(
          label: 'Crear perfil',
          textColor: lime,
          onPressed: () => widget.openProfile(true),
        ),
      );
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
    if (guest) {
      if (book.views.add(job.id)) {
        setState(() {});
        await book.store();
      }
      return;
    }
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

  // Con miles de ofertas conviene filtrar y ordenar solo cuando algo cambia.
  List<Job> _filtered = [];
  Object? _filteredFor;
  List<Job> get filtered {
    if (tab != 0) return _select();
    final key = Object.hash(
      results.jobs,
      results.jobs.length,
      results.today,
      jsonEncode(filters.toJson()),
      sort,
      viewed,
      viewed == 'Todas' ? 0 : seen.length,
    );
    if (key != _filteredFor) {
      _filtered = _select();
      _filteredFor = key;
    }
    return _filtered;
  }

  List<Job> _select() {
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
                  (viewed == 'Vistas') == seen.contains(job.id)),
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
                    term: term,
                    city: city,
                    results: results,
                    onSearch: submit,
                  ),
                  const SizedBox(height: 18),
                  DiscoveryFilters(
                    filters: filters,
                    jobs: results.jobs,
                    onChanged: refine,
                    count: () => filtered.length,
                  ),
                  const SizedBox(height: 22),
                  toolbar(listings.length, width < 750),
                  if (results.error != null) alert(results.error!, retry: true),
                  if (results.warning != null)
                    alert(results.warning!, retry: true)
                  else if (results.incomplete)
                    alert(
                      'Cobertura parcial. Revisa el estado de las fuentes.',
                    ),
                  if (results.growing && !results.loading && !results.busy) ...[
                    Text(
                      'Recorriendo todos los departamentos. En unos minutos habrá miles de ofertas más.',
                      style: type(13, medium, muted),
                    ),
                    space,
                  ],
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
    color: night,
    child: SafeArea(
      bottom: false,
      child: SizedBox(
        child: Center(
          child: Container(
            constraints: BoxConstraints(maxWidth: 1220 + 2 * pad),
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                InkWell(
                  onTap: reset,
                  borderRadius: smallCorners,
                  child: wordmark(),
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
                              color: tab == i ? lime : Colors.transparent,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              icons[i],
                              size: 20,
                              color: tab == i ? lime : dim,
                            ),
                            gap,
                            Text(
                              pages[i],
                              style: type(
                                13.5,
                                tab == i ? bold : medium,
                                tab == i ? lime : dim,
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
                    color: results.incomplete ? Colors.orange.shade300 : dim,
                  ),
                  label: Text('Fuentes', style: type(13, medium, dim)),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Mi perfil',
                  onSelected: (choice) => choice == 'logout'
                      ? widget.logout()
                      : widget.openProfile(choice == 'create'),
                  itemBuilder: (_) => guest
                      ? const [
                          PopupMenuItem(
                            value: 'create',
                            child: Text('Crear perfil (opcional)'),
                          ),
                          PopupMenuItem(
                            value: 'login',
                            child: Text('Ya tengo perfil'),
                          ),
                        ]
                      : [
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
                    backgroundColor: const Color(0xff1a4246),
                    radius: 18,
                    child: name.isEmpty
                        ? const Icon(
                            Icons.person_outline_rounded,
                            size: 20,
                            color: lime,
                          )
                        : Text(
                            name[0].toUpperCase(),
                            style: type(15, heavy, lime),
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

  Widget toolbar(int count, bool narrow) {
    final ordering = PopupMenuButton<String>(
      tooltip: 'Ordenar ofertas',
      initialValue: sort,
      color: white,
      position: PopupMenuPosition.under,
      onSelected: (s) => setState(() => sort = s),
      itemBuilder: (context) => [
        for (final s in sorts) PopupMenuItem(value: s, child: Text(s)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.swap_vert_rounded, size: 19, color: teal),
            const SizedBox(width: 5),
            Text(sort, style: type(13, bold)),
          ],
        ),
      ),
    );
    final save = narrow
        ? IconButton(
            tooltip: 'Guardar búsqueda',
            onPressed: saveSearch,
            icon: const Icon(Icons.bookmark_add_outlined, color: teal),
          )
        : TextButton.icon(
            onPressed: saveSearch,
            icon: const Icon(Icons.bookmark_add_outlined, size: 19),
            label: const Text('Guardar búsqueda'),
          );
    final options = PopupMenuButton<String>(
      tooltip: 'Más opciones',
      color: white,
      position: PopupMenuPosition.under,
      icon: const Icon(Icons.more_horiz_rounded, color: teal),
      onSelected: (choice) {
        switch (choice) {
          case 'refresh':
            results.search(results.query, results.city);
          case 'view':
            setState(() => stack = !stack);
          case 'reset':
            reset();
          default:
            setState(() => viewed = choice);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'refresh', child: Text('Actualizar')),
        PopupMenuItem(
          value: 'view',
          child: Text(stack ? 'Ver como lista' : 'Ver una a una'),
        ),
        const PopupMenuItem(value: 'reset', child: Text('Limpiar todo')),
        const PopupMenuDivider(),
        for (final v in ['Todas', 'Sin abrir', 'Vistas'])
          CheckedPopupMenuItem(value: v, checked: viewed == v, child: Text(v)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            count == 0 && (results.busy || results.loading)
                ? 'Buscando ofertas…'
                : countLabel(count),
            style: type(narrow ? 21 : 24, heavy),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: ordering),
              save,
              options,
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

  /// Dos columnas del mismo alto en pantallas anchas y una en las demás.
  Widget cards(List<Job> items) {
    final columns = tab == 0 && MediaQuery.sizeOf(context).width >= 1160
        ? 2
        : 1;
    return Column(
      children: [
        for (var i = 0; i < items.length; i += columns)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: columns == 1
                ? SizedBox(width: double.infinity, child: card(items[i]))
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: card(items[i])),
                        const SizedBox(width: 14),
                        Expanded(
                          child: i + 1 < items.length
                              ? card(items[i + 1])
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }

  Widget card(Job job) => JobCard(
    job: job,
    saved: book.saved.containsKey(job.id),
    step: book.steps[job.id] ?? (seen.contains(job.id) ? 'Vista' : null),
    today: results.today,
    toggle: () {
      book.saveJob(job);
      persist();
    },
    onOpen: () => showDetails(job),
    compare: () => compare(job),
    selected: comparison.containsKey(job.id),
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
          seen: seen,
          book: book,
          today: results.today,
        )
      else
        cards(items.take(limit).toList()),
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
              'Buscar más ofertas',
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
