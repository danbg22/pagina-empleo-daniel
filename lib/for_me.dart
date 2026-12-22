import 'package:flutter/material.dart';

import 'design.dart';
import 'details.dart';
import 'match.dart';

/// Formulario de preferencias. No pide datos personales.
class MatchForm extends StatefulWidget {
  const MatchForm({super.key, required this.initial, required this.onSave});
  final MatchProfile initial;
  final ValueChanged<MatchProfile> onSave;

  @override
  State<MatchForm> createState() => _MatchFormState();
}

class _MatchFormState extends State<MatchForm> {
  late final me = MatchProfile.of(widget.initial.toJson());
  late final city = TextEditingController(text: me.city);
  bool all = false;

  @override
  void dispose() {
    city.dispose();
    super.dispose();
  }

  Widget heading(String text, [String? hint]) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: type(15, heavy)),
        if (hint != null) ...[
          const SizedBox(height: 3),
          Text(hint, style: type(12.5, medium, muted)),
        ],
      ],
    ),
  );

  Widget option(String label, bool selected, VoidCallback onTap) => FilterChip(
    key: ValueKey('me-$label'),
    label: Text(label),
    selected: selected,
    showCheckmark: false,
    shape: const StadiumBorder(),
    backgroundColor: const Color(0xfff0f8f6),
    selectedColor: night,
    side: BorderSide(color: selected ? night : border),
    labelStyle: type(13, bold, selected ? lime : ink),
    onSelected: (_) => setState(onTap),
  );

  void toggle(Set<String> values, String value) {
    if (!values.remove(value)) values.add(value);
  }

  @override
  Widget build(BuildContext context) {
    final suggested = {
      ...?careerSkills[me.career],
      if (me.career.isNotEmpty) skillGroups.keys.last,
    };
    final groups = [
      for (final e in skillGroups.entries)
        if (all ||
            suggested.isEmpty ||
            suggested.contains(e.key) ||
            e.value.any(me.skills.contains))
          e,
    ];
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dialogTitle(context, 'Mis preferencias'),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Con esto ordenamos las ofertas y te explicamos por qué encajan. Se guarda solo en este navegador.',
                    style: type(13.5, medium, muted),
                  ),
                  heading('Carrera'),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('me-career'),
                    initialValue: me.career.isEmpty ? null : me.career,
                    isExpanded: true,
                    dropdownColor: white,
                    hint: Text(
                      'Elige la más cercana',
                      style: type(14, medium, muted),
                    ),
                    items: [
                      for (final career in careerSkills.keys)
                        DropdownMenuItem(
                          value: career,
                          child: Text(
                            career,
                            overflow: TextOverflow.ellipsis,
                            style: type(14, medium),
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => me.career = value ?? ''),
                  ),
                  heading('Tu situación', 'Puedes elegir más de una.'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final value in situations)
                        option(
                          value,
                          me.stages.contains(value),
                          () => toggle(me.stages, value),
                        ),
                    ],
                  ),
                  heading('Experiencia en tu carrera'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final value in experienceMonths.keys)
                        option(
                          value,
                          me.experience == value,
                          () => me.experience = value,
                        ),
                    ],
                  ),
                  heading('Dónde'),
                  TextField(
                    key: const ValueKey('me-city'),
                    controller: city,
                    maxLength: 60,
                    style: type(14, medium),
                    decoration: const InputDecoration(
                      counterText: '',
                      hintText: 'Tu ciudad',
                      prefixIcon: Icon(Icons.location_on_outlined, color: teal),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: me.anywhere,
                    onChanged: (value) => setState(() => me.anywhere = value),
                    title: Text(
                      'También en otras ciudades',
                      style: type(14, medium),
                    ),
                    subtitle: Text(
                      'Las remotas se incluyen siempre.',
                      style: type(12.5, medium, muted),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: me.practices,
                    onChanged: (value) => setState(() => me.practices = value),
                    title: Text(
                      'Incluir prácticas y contrato de aprendizaje',
                      style: type(14, medium),
                    ),
                  ),
                  heading(
                    'Lo que sabes hacer',
                    'Marca lo que manejas. Entre más completo, mejores resultados.',
                  ),
                  for (final group in groups) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 8),
                      child: Text(group.key, style: type(13, bold, muted)),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final skill in group.value)
                          option(
                            skill,
                            me.skills.contains(skill),
                            () => toggle(me.skills, skill),
                          ),
                      ],
                    ),
                    gap,
                  ],
                  if (!all && groups.length < skillGroups.length)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => all = true),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Ver todas las habilidades'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          space,
          FilledButton(
            onPressed: me.ready
                ? () {
                    me.city = city.text.trim();
                    Navigator.pop(context);
                    widget.onSave(me);
                  }
                : null,
            child: Text(
              me.ready
                  ? 'Ver ofertas para mí'
                  : 'Elige tu carrera o dos habilidades',
            ),
          ),
        ],
      ),
    );
  }
}

/// Explica en la tarjeta por qué aparece la oferta.
class FitNote extends StatelessWidget {
  const FitNote(this.fit, {super.key});
  final Fit fit;

  Widget note(IconData icon, String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 7),
        Expanded(child: Text(text, style: type(12.5, medium, ink))),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(13),
    decoration: const BoxDecoration(color: mint, borderRadius: smallCorners),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tag(Icons.auto_awesome_rounded, fit.label),
        for (final reason in fit.reasons)
          note(Icons.check_rounded, reason, teal),
        for (final caution in fit.cautions.take(2))
          note(
            Icons.info_outline_rounded,
            caution,
            const Color(0xff9a5b13),
          ),
      ],
    ),
  );
}
