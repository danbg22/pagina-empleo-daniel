import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'alerts.dart';
import 'design.dart';
import 'details.dart';
import 'discovery.dart';
import 'entry.dart';
import 'resume_view.dart';
import 'for_me.dart';
import 'jobs.dart';
import 'linkedin.dart';
import 'origin_filters.dart';
import 'match.dart';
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

const pages = [
  'Buscar empleo',
  'Guardados',
  'Postulaciones',
  'Historial',
  'Ofertas para mí',
];
const icons = [
  Icons.search_rounded,
  Icons.bookmark_border_rounded,
  Icons.work_outline_rounded,
  Icons.history_rounded,
  Icons.auto_awesome_rounded,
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
  Set<String> get seen => book.views;
  final saving = <String>{};
  late final profileIds = (widget.account.user?['saved'] as List? ?? [])
      .cast<String>()
      .toSet();
  String get profession => widget.account.user?['profession'] ?? '';
  late final suggestions = SearchResults(widget.api);
  Timer? retry;
  List<Job> matches = [];
  Map<String, Fit> fits = {};
  MatchProfile get me => MatchProfile.of(book.preferences);
  bool restored = false;
  void refreshMatches() {
    retry?.cancel();
    if (!mounted) return;
    restoreBookmarks(suggestions.jobs);
    if (tab != 4) return;
    if (!suggestions.busy) {
      retry = Timer(
        Duration(seconds: suggestions.loading || suggestions.growing ? 10 : 60),
        () => suggestions.search('', '', poll: true),
      );
    }
    final profile = me;
    if (profile.ready) {
      final found = rankFor(
        suggestions.pool.where((job) => !book.hidden.contains(job.id)),
        profile,
        suggestions.today,
      );
      setState(() {
        matches = [for (final item in found) item.job];
        fits = {for (final item in found) item.job.id: item};
      });
      return;
    }
    fits = {};
    setState(
      () => matches = recommended(
        (results.query.isEmpty && results.city.isEmpty)
            ? suggestions.jobs
            : {
                for (final job in [...suggestions.jobs, ...results.jobs])
                  job.id: job,
              }.values.toList(),
        book.recent,
        profession,
        suggestions.today,
      ).where((job) => !book.hidden.contains(job.id)).toList(),
    );
  }

  Alerts alerts = Alerts();
  Timer? watch;
  bool reviewing = false;

  /// Revisa el catálogo cada cierto tiempo, en cualquier pestaña de Camello.
  Future<void> review() async {
    final now = DateTime.now();
    if (!mounted || !restored || reviewing || !me.ready || !alerts.due(now)) {
      return;
    }
    reviewing = true;
    try {
      if (suggestions.jobs.isEmpty &&
          results.query.isEmpty &&
          results.city.isEmpty &&
          !results.practices &&
          results.page == 1) {
        suggestions.adopt(results);
      }
      await suggestions.search('', '', poll: suggestions.jobs.isNotEmpty);
      // Un catálogo a medio cargar haría pasar por nuevas ofertas ya conocidas.
      if (!mounted ||
          suggestions.jobs.isEmpty ||
          suggestions.busy ||
          suggestions.loading ||
          suggestions.growing ||
          suggestions.error != null) {
        return;
      }
      if (suggestions.enriching) return;
      await suggestions.enrich(me.queries);
      if (!mounted || suggestions.enriching) return;
      final found = rankFor(
        suggestions.pool.where((job) => !book.hidden.contains(job.id)),
        me,
        suggestions.today,
      );
      final news = alerts.review(found, now, suggestions.today);
      await persist();
      if (news.isNotEmpty && mounted) {
        notice(
          context,
          alertText(news.length),
          action: SnackBarAction(
            label: 'Ver',
            textColor: lime,
            onPressed: showAlerts,
          ),
        );
      }
    } finally {
      reviewing = false;
    }
  }

  void showAlerts() {
    if (!mounted) return;
    panel(
      context,
      AlertsPanel(
        alerts: alerts,
        ready: me.ready,
        today: results.today,
        fitOf: (job) => fit(job, me, results.today),
        open: showDetails,
        changed: persist,
        preferences: preferences,
      ),
      width: 620,
    );
  }

  void showLinkedIn() => panel(
    context,
    LinkedInPanel(profile: me, today: results.today, save: addOffer),
    width: 620,
  );

  /// Una oferta propia se conserva en este navegador, también sin perfil.
  Future<void> addOffer(Job job, bool applied) async {
    if (applied) {
      book.track(job, applicationSteps.first);
    } else {
      book.saved[job.id] = job;
    }
    await persist();
    if (!applied) unawaited(syncSaved());
    if (!mounted) return;
    notice(
      context,
      applied ? 'Agregada a tus postulaciones.' : 'Oferta guardada.',
      action: SnackBarAction(
        label: 'Ver',
        textColor: lime,
        onPressed: () => go(applied ? 2 : 1),
      ),
    );
  }

  void preferences() => panel(
    context,
    MatchForm(
      initial: me.ready || profession.isEmpty
          ? me
          : MatchProfile(career: careerForProfession(profession)),
      onSave: (value) {
        book.preferences = value.toJson();
        alerts.restart();
        limit = 12;
        persist();
        refreshMatches();
        suggestions.enrich(value.queries);
      },
    ),
    width: 700,
  );

  void restoreBookmarks(List<Job> jobs) {
    if (!restored || guest || profileIds.isEmpty) return;
    for (final job in jobs) {
      if (profileIds.contains(job.id)) {
        final previous = book.saved[job.id];
        book.saved[job.id] = previous == null
            ? job
            : Job({...previous.data, ...job.data});
      }
    }
  }

  bool stack = false;
  String viewed = 'Todas';
  late final results = SearchResults(widget.api);
  final comparison = <String, Job>{};
  Filters filters = Filters();
  int tab = 0, limit = 12;
  String sort = sorts[0];
  Timer? poll;
  late final String? owner = widget.account.user?['uid'];
  Json? resume;
  String? detailId;
  bool scheduled = false;

  void remember() {
    if (!mounted || resume != null || widget.account.user?['uid'] != owner) {
      return;
    }
    ResumeView.save({
      'owner': owner,
      'tab': tab,
      'query': results.query,
      'city': results.city,
      'filters': filters.toJson(),
      'sort': sort,
      'viewed': viewed,
      'stack': stack,
      'limit': limit,
      'page': results.page,
      'detail': detailId,
      'offset': scroll.hasClients ? scroll.offset.round() : 0,
    });
  }

  void afterLayout() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      if (!mounted) return;
      final saved = resume;
      if (saved == null) return remember();
      if (!restored || results.busy || (tab == 4 && suggestions.busy)) return;
      if (tab == 0 &&
          results.page < saved['page'] &&
          results.more &&
          results.error == null &&
          results.warning == null) {
        results.search(results.query, results.city, append: true);
        return;
      }
      if (!scroll.hasClients) return;
      final offset = (saved['offset'] as int).toDouble();
      final max = scroll.position.maxScrollExtent;
      final id = saved['detail'];
      final job = id == null
          ? null
          : filtered.where((j) => j.id == id).firstOrNull;
      if (tab == 0 &&
          results.error == null &&
          results.loading &&
          (offset > max || (id != null && job == null))) {
        return;
      }
      resume = null;
      scroll.jumpTo(min(offset, max));
      if (job != null) showDetails(job, reopening: true);
      remember();
    });
  }

  @override
  void initState() {
    super.initState();
    results.addListener(changed);
    suggestions.addListener(refreshMatches);
    scroll.addListener(() {
      if (scroll.position.userScrollDirection != ScrollDirection.idle) {
        resume = null;
      }
      remember();
    });
    final saved = resume = ResumeView.load(owner);
    if (saved != null) {
      tab = saved['tab'];
      term.text = saved['query'];
      city.text = saved['city'];
      filters = Filters(saved['filters']);
      if (sorts.contains(saved['sort'])) sort = saved['sort'];
      if (const ['Todas', 'Sin abrir', 'Vistas'].contains(saved['viewed'])) {
        viewed = saved['viewed'];
      }
      stack = saved['stack'];
      limit = saved['limit'];
      results.search(term.text, city.text, practices: filters.practices);
      if (tab == 4) suggestions.search('', '');
    } else if (widget.initial?.jobs.isNotEmpty ?? false) {
      results.adopt(widget.initial!);
      changed();
    } else {
      results.search('', '');
    }
    book.restore().then((ok) {
      if (!mounted) return;
      setState(() {
        book.views.addAll(widget.account.views);
        restored = true;
        if (!guest) {
          book.saved.removeWhere(
            (id, _) => book.synced.contains(id) && !profileIds.contains(id),
          );
          book.synced
            ..clear()
            ..addAll(profileIds);
        }
        alerts = Alerts(book.alerts);
        restoreBookmarks(results.jobs);
      });
      unawaited(syncSaved());
      watch = Timer.periodic(const Duration(minutes: 1), (_) => review());
      if (tab == 4) refreshMatches();
      if (!ok) {
        notice(
          context,
          'No pudimos recuperar los datos guardados en este navegador.',
        );
      }
    });
  }

  void changed() {
    restoreBookmarks(results.jobs);
    poll?.cancel();
    if (!results.busy && results.page == 1) {
      poll = Timer(
        Duration(
          seconds: results.error != null
              ? 15
              : results.loading
              ? 5
              : 30,
        ),
        () => results.search(results.query, results.city, poll: true),
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    poll?.cancel();
    watch?.cancel();
    results.dispose();
    retry?.cancel();
    suggestions.dispose();
    term.dispose();
    city.dispose();
    scroll.dispose();
    super.dispose();
  }

  void go(int page) {
    resume = null;
    setState(() {
      tab = page;
      limit = 12;
    });
    retry?.cancel();
    if (page == 4) {
      if (results.query.isEmpty &&
          results.city.isEmpty &&
          !results.practices &&
          results.page == 1 &&
          results.jobs.isNotEmpty) {
        suggestions.adopt(results);
        refreshMatches();
        suggestions.search('', '', poll: true);
      } else {
        suggestions.search('', '');
      }
      if (me.ready && !suggestions.enriching) suggestions.enrich(me.queries);
    }
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void submit() {
    FocusScope.of(context).unfocus();
    go(0);
    if (term.text.trim().isNotEmpty || city.text.trim().isNotEmpty) {
      book.remember(term.text, city.text);
      unawaited(persist());
    }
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
    resume = null;
    setState(() => limit = 12);
    if (filters.practices != results.practices) {
      results.search(results.query, results.city, practices: filters.practices);
    }
  }

  Future<void> persist() async {
    setState(() {});
    // Sin preferencias no hay avisos que conservar.
    if (me.ready) book.alerts = alerts.toJson();
    if (!await book.store() && mounted) {
      notice(context, 'No se pudo guardar en este navegador.');
    }
  }

  /// Oculta una oferta cerrada o que no interesa, con opción de deshacer.
  void hideOffer(Job job, String message) {
    final saved = book.saved.containsKey(job.id);
    book.hide(job.id);
    alerts.inbox.remove(job.id);
    alerts.unread.remove(job.id);
    comparison.remove(job.id);
    persist();
    refreshMatches();
    notice(
      context,
      saved ? '$message Sigue en Guardados.' : message,
      action: SnackBarAction(
        label: 'Deshacer',
        textColor: lime,
        onPressed: () => showAgain([job.id]),
      ),
    );
  }

  void showAgain(Iterable<String> ids) {
    if (!mounted) return;
    book.hidden.removeAll(ids.toList());
    persist();
    refreshMatches();
  }

  /// Sube lo que se guardó mientras el servidor no respondía.
  Future<void> syncSaved() async {
    if (guest) return;
    final pending = book.saved.keys
        .where((id) => !profileIds.contains(id))
        .toList();
    for (final id in pending) {
      try {
        await widget.account.post('bookmark', {
          'uid': book.uid,
          'id': id,
          'save': true,
        });
        if (!mounted) return;
        profileIds.add(id);
        book.synced.add(id);
      } catch (_) {
        return;
      }
    }
    if (pending.isNotEmpty) await persist();
  }

  Future<String> toggleOffer(Job job) async {
    if (guest && job.data['added'] == true) {
      final add = book.saved.remove(job.id) == null;
      if (add) book.saved[job.id] = job;
      await persist();
      return add ? 'Oferta guardada' : 'Oferta eliminada de Guardados';
    }
    if (guest) {
      notice(
        context,
        'Ingresa para guardar ofertas.',
        action: SnackBarAction(
          label: 'Ingresar',
          textColor: lime,
          onPressed: () => widget.openProfile(false),
        ),
      );
      return '';
    }
    if (!restored || !saving.add(job.id)) return '';
    final add = !book.saved.containsKey(job.id);
    try {
      await widget.account.post('bookmark', {
        'uid': book.uid,
        'id': job.id,
        'save': add,
      });
      if (!mounted) return '';
      if (add) {
        profileIds.add(job.id);
        book.synced.add(job.id);
      } else {
        profileIds.remove(job.id);
        book.synced.remove(job.id);
      }
      widget.account.user!['saved'] = profileIds.toList();
      book.saveJob(job);
      await persist();
      return add ? 'Oferta guardada' : 'Oferta eliminada de Guardados';
    } catch (e) {
      if (e is StateError) return e.message;
      if (!mounted) return '';
      if (!add) return 'El servidor no responde. Inténtalo más tarde.';
      // Sin conexión con el servidor, la ficha queda aquí hasta la próxima entrada.
      book.saveJob(job);
      await persist();
      return 'Guardada en este navegador. El servidor no responde y se sincronizará cuando vuelvas a entrar.';
    } finally {
      saving.remove(job.id);
    }
  }

  Future<void> saveOffer(Job job) async {
    final message = await toggleOffer(job);
    if (mounted && message.isNotEmpty) notice(context, message);
  }

  void saveSearch() {
    final item = <String, dynamic>{
      'query': results.query,
      'city': results.city,
      'filters': filters.toJson(),
      'sort': sort,
    };
    if (book.searches.any((e) => jsonEncode(e) == jsonEncode(item))) {
      notice(context, 'Esta búsqueda ya está en Guardados.');
      return;
    }
    book.searches.insert(0, item);
    persist();
    notice(context, 'Búsqueda guardada. Puedes repetirla desde Guardados.');
  }

  Future<void> mark(Job job) async {
    book.recordView(job);
    unawaited(persist());
    if (guest) return;
    try {
      await widget.account.post('view', {
        'id': job.id,
        'uid': widget.account.user?['uid'],
      });
    } catch (_) {
      if (mounted) {
        notice(context, 'No se pudo sincronizar la vista con tu perfil.');
      }
    }
  }

  void showDetails(Job job, {bool reopening = false}) {
    resume = null;
    detailId = job.id;
    remember();
    if (!reopening) mark(job);
    panel(
      context,
      Details(
        job: job,
        toggle: toggleOffer,
        hide: (message) => hideOffer(job, message),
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
    ).whenComplete(() {
      detailId = null;
      remember();
    });
  }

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
  List<OriginOption> origins = [];
  Object? _filteredFor;
  List<Job> get filtered {
    if (tab == 4) return matches;
    if (tab != 0) return _select();
    final key = Object.hash(
      results.jobs,
      results.jobs.length,
      results.today,
      jsonEncode(filters.toJson()),
      sort,
      viewed,
      viewed == 'Todas' ? 0 : seen.length,
      book.hidden.length,
    );
    if (key != _filteredFor) {
      _filtered = _select();
      _filteredFor = key;
    }
    return _filtered;
  }

  List<Job> _select() {
    if (tab != 0) {
      final collection = switch (tab) {
        1 => book.saved,
        2 => book.applied,
        _ => book.history,
      };
      return collection.values.toList().reversed.toList();
    }
    final candidates = results.jobs
        .where(
          (job) =>
              !book.hidden.contains(job.id) &&
              filters.matches(job, results.today, ignoreOrigins: true) &&
              (viewed == 'Todas' ||
                  (viewed == 'Vistas') == seen.contains(job.id)),
        )
        .toList();
    origins = originOptions(candidates, filters);
    final items = filters.hasOrigins
        ? candidates.where(filters.acceptsOrigin).toList()
        : candidates;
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
    final mobile = width < 1120;
    final pad = width < 620 ? 14.0 : 32.0;
    afterLayout();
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
                        backgroundColor: lime,
                        foregroundColor: night,
                        disabledForegroundColor: border,
                      ),
                      child: const Text('Comparar'),
                    ),
                    IconButton(
                      onPressed: () => setState(comparison.clear),
                      tooltip: 'Vaciar comparación',
                      icon: const Icon(Icons.close_rounded, color: teal),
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
              labelTextStyle: WidgetStatePropertyAll(
                type(width < 370 ? 9 : 11, medium),
              ),
              destinations: [
                for (var i = 0; i < pages.length; i++)
                  NavigationDestination(
                    icon: Icon(icons[i], color: tab == i ? teal : muted),
                    label: [
                      'Buscar',
                      'Guardados',
                      'Procesos',
                      'Historial',
                      'Para mí',
                    ][i],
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
              maxWidth: (tab == 0 || tab == 4) ? 1220 + 2 * pad : 900,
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
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 4),
                    padding: EdgeInsets.symmetric(
                      horizontal: width < 620 ? 12 : 22,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(12),
                        bottom: Radius.circular(24),
                      ),
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xffd6f1e6),
                          Color(0xffeff9f3),
                          Color(0xffddeeea),
                        ],
                      ),
                      border: Border.all(color: const Color(0xffc5e6db)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x13043d35),
                          offset: Offset(0, 5),
                          blurRadius: 16,
                        ),
                      ],
                    ),
                    child: DiscoveryFilters(
                      filters: filters,
                      jobs: results.jobs,
                      onChanged: refine,
                      count: () => filtered.length,
                    ),
                  ),
                  const SizedBox(height: 22),
                  toolbar(listings.length, width < 750),
                  if (results.interpretation.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.manage_search_rounded,
                          color: teal,
                          size: 20,
                        ),
                        gap,
                        Expanded(
                          child: Text(
                            results.interpretation,
                            style: type(13, bold, teal),
                          ),
                        ),
                      ],
                    ),
                    space,
                  ],
                  if (results.error != null)
                    alert(results.error!, retry: true)
                  else if (results.warning != null)
                    alert(results.warning!, retry: true),
                  if (results.growing && !results.loading && !results.busy) ...[
                    Text(
                      'Seguimos consultando ofertas por departamento. Los resultados se actualizan aquí.',
                      style: type(13, medium, muted),
                    ),
                    space,
                  ],
                  if (results.loading || results.busy) ...[
                    const LinearProgressIndicator(minHeight: 2),
                    gap,
                    Text(
                      results.busy
                          ? listings.isEmpty
                                ? 'Consultando el catálogo…'
                                : 'Buscando más coincidencias…'
                          : 'Consultando las demás fuentes…',
                      style: type(13, medium, muted),
                    ),
                    space,
                  ],
                  if (origins.isNotEmpty)
                    OriginFilters(
                      options: origins,
                      filters: filters,
                      onChanged: refine,
                    ),
                  if (listings.isNotEmpty ||
                      !(results.busy ||
                          results.loading ||
                          results.error != null))
                    offers(listings),
                ] else if (tab == 4) ...[
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: const BoxDecoration(
                      gradient: forest,
                      borderRadius: corners,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            roundGlyph(Icons.auto_awesome_rounded),
                            gap,
                            Expanded(
                              child: Text(
                                'Ofertas para mí',
                                style: type(23, heavy, white),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Actualizar recomendaciones',
                              onPressed: () => go(4),
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                          ],
                        ),
                        gap,
                        Text(
                          me.ready
                              ? summary(me)
                              : book.recent.isEmpty && profession.isEmpty
                              ? 'Empieza con estas ofertas. Busca un cargo o una ciudad para personalizar esta selección.'
                              : 'Priorizamos ${[if (profession.isNotEmpty) 'tu profesión ($profession)', if (book.recent.isNotEmpty) 'tus búsquedas más recientes'].join(' y ')}.',
                          style: type(14, medium, white),
                        ),
                        space,
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.icon(
                              key: const ValueKey('preferences'),
                              onPressed: preferences,
                              style: FilledButton.styleFrom(
                                backgroundColor: lime,
                                foregroundColor: night,
                              ),
                              icon: const Icon(Icons.tune_rounded, size: 18),
                              label: Text(
                                me.ready
                                    ? 'Editar preferencias'
                                    : 'Personalizar con mi perfil',
                              ),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('linkedin'),
                              onPressed: showLinkedIn,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: white,
                                side: const BorderSide(color: Colors.white38),
                              ),
                              icon: const Icon(
                                Icons.work_outline_rounded,
                                size: 18,
                              ),
                              label: const Text('Buscar en LinkedIn'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  space,
                  if (me.ready && listings.isNotEmpty) ...[
                    Text(countLabel(listings.length), style: type(22, heavy)),
                    gap,
                  ],
                  if (suggestions.enriching ||
                      suggestions.busy ||
                      suggestions.loading ||
                      (suggestions.growing && listings.isEmpty)) ...[
                    const LinearProgressIndicator(),
                    gap,
                    Text(
                      'Buscando coincidencias en el catálogo…',
                      style: type(13, medium, muted),
                    ),
                    space,
                  ],
                  if (suggestions.error != null)
                    Text(suggestions.error!, style: type(14, bold)),
                  if (listings.isNotEmpty ||
                      !(suggestions.busy ||
                          suggestions.loading ||
                          suggestions.growing ||
                          suggestions.error != null))
                    offers(listings),
                ] else ...[
                  Text(pages[tab], style: type(28, heavy)),
                  gap,
                  Text(
                    [
                      '',
                      guest
                          ? 'Ingresa con tu perfil para guardar ofertas. Aquí también puedes repetir tus búsquedas guardadas.'
                          : 'Usa el marcador para guardar ofertas en tu perfil. Aquí también puedes repetir búsquedas.',
                      'Postúlate en el sitio original y registra aquí tu avance. Abre cada oferta para actualizar su estado.',
                      'Aquí aparecen las últimas ${Notebook.historyLimit} ofertas que abriste, de la más reciente a la más antigua. Las reconocerás por la etiqueta «Vista».',
                    ][tab],
                    style: type(14, medium, muted),
                  ),
                  gap,
                  Text(
                    tab == 1
                        ? 'Las búsquedas guardadas se conservan en este navegador.'
                        : 'Guardado solo en este navegador.',
                    style: type(12.5, medium, muted),
                  ),
                  space,
                  if (tab == 3 && book.hidden.isNotEmpty) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () => showAgain(book.hidden),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: Text(
                          'Volver a mostrar las ocultas (${book.hidden.length})',
                        ),
                      ),
                    ),
                    space,
                  ],
                  if (tab == 1 && book.searches.isNotEmpty) ...[
                    ExpansionTile(
                      leading: const Icon(
                        Icons.manage_search_rounded,
                        color: teal,
                      ),
                      title: Text(
                        'Búsquedas guardadas (${book.searches.length})',
                        style: type(15, bold),
                      ),
                      children: [savedSearches()],
                    ),
                    space,
                  ],
                  offers(listings),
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
                Badge(
                  isLabelVisible: alerts.unread.isNotEmpty,
                  label: Text('${alerts.unread.length}'),
                  backgroundColor: lime,
                  textColor: night,
                  child: IconButton(
                    key: const ValueKey('alerts'),
                    tooltip: 'Avisos',
                    onPressed: showAlerts,
                    style: IconButton.styleFrom(
                      foregroundColor: aqua,
                      backgroundColor: Colors.white12,
                    ),
                    icon: const Icon(Icons.notifications_none_rounded),
                  ),
                ),
                const SizedBox(width: 6),
                catalogInfo(context, results),
                gap,
                PopupMenuButton<String>(
                  tooltip: 'Mi perfil',
                  position: PopupMenuPosition.under,
                  offset: const Offset(0, 10),
                  color: white,
                  surfaceTintColor: Colors.transparent,
                  elevation: 12,
                  shadowColor: const Color(0x44072c29),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 240,
                    maxWidth: 270,
                  ),
                  onSelected: (choice) => choice == 'logout'
                      ? widget.logout()
                      : widget.openProfile(choice == 'create'),
                  itemBuilder: (_) => [
                    menuTitle(
                      guest ? 'Exploras como visitante' : 'Hola, $name',
                      guest
                          ? 'Ingresa para guardar ofertas en tu perfil.'
                          : profession.isEmpty
                          ? 'Tu espacio en Camello'
                          : profession,
                    ),
                    if (guest) ...[
                      menuAction(
                        'login',
                        Icons.login_rounded,
                        'Iniciar sesión',
                      ),
                      menuAction(
                        'create',
                        Icons.person_add_alt_rounded,
                        'Crear perfil',
                      ),
                    ] else
                      menuAction(
                        'logout',
                        Icons.logout_rounded,
                        'Cerrar sesión',
                      ),
                  ],
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [lime, aqua],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: name.isEmpty
                        ? const Icon(
                            Icons.person_outline_rounded,
                            size: 23,
                            color: night,
                          )
                        : Text(
                            name.characters.first.toUpperCase(),
                            style: type(16, heavy, night),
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

  Widget toolbar(int count, bool narrow) {
    final ordering = PopupMenuButton<String>(
      tooltip: 'Ordenar ofertas',
      constraints: const BoxConstraints(minWidth: 248, maxWidth: 280),
      color: white,
      position: PopupMenuPosition.under,
      onSelected: (s) => setState(() => sort = s),
      itemBuilder: (context) => [
        menuTitle('Ordenar ofertas'),
        for (final (i, s) in sorts.indexed)
          menuAction(
            s,
            [
              Icons.tune_rounded,
              Icons.schedule_rounded,
              Icons.payments_outlined,
              Icons.event_busy_outlined,
            ][i],
            s,
            selected: s == sort,
          ),
      ],
      child: Container(
        decoration: const ShapeDecoration(color: mint, shape: StadiumBorder()),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.swap_vert_rounded, size: 19, color: teal),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                sort,
                overflow: TextOverflow.ellipsis,
                style: type(13, bold),
              ),
            ),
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
            style: TextButton.styleFrom(
              backgroundColor: mint,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
            ),
            icon: const Icon(Icons.bookmark_add_outlined, size: 19),
            label: const Text('Guardar búsqueda'),
          );
    final options = PopupMenuButton<String>(
      tooltip: 'Más opciones',
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 270),
      offset: const Offset(0, 8),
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
        menuTitle('Opciones de búsqueda'),
        menuAction('refresh', Icons.refresh_rounded, 'Actualizar'),
        menuAction(
          'view',
          stack ? Icons.grid_view_rounded : Icons.view_carousel_outlined,
          stack ? 'Ver como lista' : 'Ver una a una',
        ),
        menuAction('reset', Icons.filter_alt_off_outlined, 'Limpiar todo'),
        const PopupMenuDivider(),
        for (final (i, v) in ['Todas', 'Sin abrir', 'Vistas'].indexed)
          menuAction(
            v,
            [
              Icons.apps_rounded,
              Icons.visibility_off_outlined,
              Icons.visibility_outlined,
            ][i],
            v,
            selected: viewed == v,
          ),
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
            count > 0
                ? countLabel(count)
                : results.error != null
                ? 'Búsqueda pendiente'
                : results.busy || results.loading
                ? 'Buscando ofertas…'
                : 'Sin coincidencias',
            style: type(narrow ? 21 : 24, heavy),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: ordering),
              gap,
              save,
              gap,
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
          if (retry)
            TextButton(
              onPressed: () => results.search(results.query, results.city),
              child: const Text('Reintentar'),
            ),
        ],
      ),
    ),
  );

  /// Dos columnas del mismo alto en pantallas anchas y una en las demás.
  Widget cards(List<Job> items) {
    final columns =
        (tab == 0 || tab == 4) && MediaQuery.sizeOf(context).width >= 1160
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
                        Expanded(child: card(items[i], mosaic: true)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: i + 1 < items.length
                              ? card(items[i + 1], mosaic: true)
                              : const SizedBox(),
                        ),
                      ],
                    ),
                  ),
          ),
      ],
    );
  }

  String summary(MatchProfile me) => [
    if (me.career.isNotEmpty) me.career,
    if (me.stages.isNotEmpty) me.stages.join(', ').toLowerCase(),
    me.experience.toLowerCase(),
    if (me.city.isNotEmpty) me.city,
    if (me.skills.isNotEmpty)
      '${me.skills.length} ${me.skills.length == 1 ? 'habilidad' : 'habilidades'}',
  ].join('  ·  ');

  Widget card(Job job, {bool mosaic = false}) => JobCard(
    mosaic: mosaic,
    job: job,
    saved: book.saved.containsKey(job.id),
    note: tab == 4 && fits[job.id] != null ? FitNote(fits[job.id]!) : null,
    step: book.steps[job.id],
    viewed: seen.contains(job.id),
    today: results.today,
    toggle: () => saveOffer(job),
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
          save: saveOffer,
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
            'Aún no has abierto ofertas',
            'Aún no hay coincidencias para ti',
          ][tab],
          style: type(18, bold),
          textAlign: TextAlign.center,
        ),
        gap,
        Text(
          [
            results.jobs.isNotEmpty
                ? 'Hay ofertas que los filtros ocultan. Quita algún filtro para ver más resultados.'
                : 'Prueba con una función, por ejemplo «atender clientes», o amplía la zona de búsqueda.',
            guest
                ? 'Inicia sesión o crea un perfil para empezar.'
                : 'Usa el marcador de una oferta para consultarla después.',
            'En el detalle de la oferta selecciona el estado de tu postulación.',
            'Abre el detalle de una oferta para volver a encontrarla aquí.',
            'Prueba una búsqueda con otro cargo o especialidad.',
          ][tab],
          textAlign: TextAlign.center,
          style: type(14, medium, muted),
        ),
        space,
        FilledButton(
          onPressed: tab == 1 && guest
              ? () => widget.openProfile(false)
              : tab == 0
              ? reset
              : () => go(0),
          child: Text(
            tab == 1 && guest
                ? 'Ingresar'
                : tab == 0
                ? 'Ver todas las ofertas'
                : 'Buscar empleo',
          ),
        ),
      ],
    ),
  );

  Widget savedSearches() => Column(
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
                  icon: const Icon(Icons.delete_outline_rounded, color: muted),
                ),
                const Icon(Icons.arrow_forward_rounded, color: teal),
              ],
            ),
          ),
        ),
    ],
  );
}
