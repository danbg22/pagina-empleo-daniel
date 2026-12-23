import 'package:flutter/material.dart';

import 'design.dart';
import 'details.dart';
import 'jobs.dart';
import 'match.dart';

/// Avisos dentro de la app. No hay correos ni datos que salgan del navegador.
class Alerts {
  Alerts([Json? json]) {
    if (json == null) return;
    final every = json['every'], level = json['level'];
    if (frequencies.containsKey(every)) this.every = every as int;
    if (levels.containsKey(level)) this.level = level as int;
    last = DateTime.tryParse('${json['last']}');
    known.addAll((json['known'] as List? ?? []).whereType<String>());
    unread.addAll((json['unread'] as List? ?? []).whereType<String>());
    for (final row in (json['inbox'] as List? ?? []).whereType<Json>()) {
      final job = Job(row);
      if (job.links.isNotEmpty) inbox[job.id] = job;
    }
    unread.retainWhere(inbox.containsKey);
  }

  /// Minutos entre revisiones. Cero las apaga.
  static const frequencies = {
    15: 'Cada 15 minutos',
    60: 'Cada hora',
    240: 'Cada 4 horas',
    0: 'Apagados',
  };
  static const levels = {70: 'Solo muy afines', 50: 'Afines y muy afines'};
  static const inboxLimit = 40, knownLimit = 4000, freshDays = 7;

  int every = 60, level = 50;
  DateTime? last;
  final known = <String>{};
  final unread = <String>{};
  final inbox = <String, Job>{};

  bool due(DateTime now) =>
      every > 0 &&
      (last == null ||
          now.difference(last!).inMinutes >= every ||
          now.isBefore(last!));

  /// Tras cambiar las preferencias, lo que ya existe no cuenta como novedad.
  void restart() {
    last = null;
    known.clear();
  }

  /// Registra una revisión y devuelve solo lo nuevo que cumple lo pedido.
  List<Fit> review(List<Fit> found, DateTime now, DateTime today) {
    final first = last == null;
    last = now;
    final news = <Fit>[
      if (!first)
        for (final fit in found)
          if (!known.contains(fit.job.id) &&
              fit.suitable &&
              fit.score >= level &&
              // Una oferta antigua puede reaparecer si un portal estuvo caído.
              (fit.job.published == null ||
                  today.difference(fit.job.published!).inDays <= freshDays))
            fit,
    ];
    for (final fit in found) {
      known
        ..remove(fit.job.id)
        ..add(fit.job.id);
    }
    while (known.length > knownLimit) {
      known.remove(known.first);
    }
    // La más afín queda de primera al mostrar la bandeja en orden inverso.
    for (final fit in news.reversed) {
      inbox
        ..remove(fit.job.id)
        ..[fit.job.id] = fit.job;
      unread.add(fit.job.id);
    }
    while (inbox.length > inboxLimit) {
      unread.remove(inbox.keys.first);
      inbox.remove(inbox.keys.first);
    }
    return news;
  }

  Json toJson() => {
    'every': every,
    'level': level,
    'last': ?last?.toIso8601String(),
    'known': known.toList(),
    'unread': unread.toList(),
    'inbox': [for (final job in inbox.values) job.data],
  };
}

String alertText(int count) => count == 1
    ? 'Hay 1 oferta nueva que cumple lo que pides.'
    : 'Hay $count ofertas nuevas que cumplen lo que pides.';

/// Bandeja de avisos y su configuración.
class AlertsPanel extends StatefulWidget {
  const AlertsPanel({
    super.key,
    required this.alerts,
    required this.ready,
    required this.today,
    required this.fitOf,
    required this.open,
    required this.changed,
    required this.preferences,
  });
  final Alerts alerts;
  final bool ready;
  final DateTime today;
  final Fit? Function(Job) fitOf;
  final ValueChanged<Job> open;
  final VoidCallback changed, preferences;

  @override
  State<AlertsPanel> createState() => _AlertsPanelState();
}

class _AlertsPanelState extends State<AlertsPanel> {
  Alerts get alerts => widget.alerts;
  void change(VoidCallback update) {
    setState(update);
    widget.changed();
  }

  Widget choices(Map<int, String> options, int value, ValueChanged<int> pick) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in options.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: value == e.key,
              showCheckmark: false,
              selectedColor: mint,
              backgroundColor: paper,
              side: BorderSide(color: value == e.key ? teal : border),
              labelStyle: type(12.5, bold, value == e.key ? teal : ink),
              onSelected: (_) => change(() => pick(e.key)),
            ),
        ],
      );

  Widget row(Job job) {
    final fit = widget.fitOf(job);
    final fresh = alerts.unread.contains(job.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        padding: 14,
        viewed: !fresh,
        onTap: () {
          change(() => alerts.unread.remove(job.id));
          widget.open(job);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(job.title, style: type(15, bold))),
                if (fresh) ...[
                  gap,
                  const Tag(Icons.fiber_new_rounded, 'Nueva'),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (job.hasCompany) job.company,
                job.city,
                job.age(widget.today),
              ].join('  ·  '),
              style: type(12.5, medium, muted),
            ),
            if (fit != null) ...[
              const SizedBox(height: 6),
              Text(
                [fit.label, ...fit.reasons.take(2)].join('  ·  '),
                style: type(12.5, medium, teal),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = alerts.inbox.values.toList().reversed.toList();
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle(context, 'Avisos'),
          gap,
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.ready) ...[
                    Text(
                      'Dinos tu carrera, experiencia y ciudad. Solo te avisaremos de ofertas que cumplan con eso.',
                      style: type(14, medium, muted),
                    ),
                    space,
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        widget.preferences();
                      },
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Personalizar con mi perfil'),
                    ),
                  ] else ...[
                    if (items.isEmpty)
                      Text(
                        alerts.every == 0
                            ? 'Los avisos están apagados.'
                            : 'Aún no hay novedades. Aquí verás las ofertas nuevas que cumplan tus preferencias.',
                        style: type(14, medium, muted),
                      )
                    else ...[
                      if (alerts.unread.isNotEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => change(alerts.unread.clear),
                            icon: const Icon(Icons.done_all_rounded, size: 18),
                            label: const Text('Marcar todas como leídas'),
                          ),
                        ),
                      gap,
                      for (final job in items) row(job),
                    ],
                    space,
                    line,
                    space,
                    Text('¿Cada cuánto reviso?', style: type(14.5, heavy)),
                    gap,
                    choices(
                      Alerts.frequencies,
                      alerts.every,
                      (value) => alerts.every = value,
                    ),
                    space,
                    Text('¿Qué te aviso?', style: type(14.5, heavy)),
                    gap,
                    choices(
                      Alerts.levels,
                      alerts.level,
                      (value) => alerts.level = value,
                    ),
                    space,
                    Text(
                      'No avisamos de ofertas que piden más experiencia de la que tienes, matrícula CONTE, cargos de jefatura si estás empezando ni publicaciones de más de ${Alerts.freshDays} días. Funciona mientras Camello esté abierto. Al volver, revisamos lo que salió. Nunca enviamos correos.',
                      style: type(12.5, medium, muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
