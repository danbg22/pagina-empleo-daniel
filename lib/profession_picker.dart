import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design.dart';
import 'jobs.dart';
import 'match.dart';

/// DANE, índice de denominaciones ocupacionales CUOC 2026.
/// https://www.dane.gov.co/files/sen/nomenclatura/cuoc/CUOC-indice-2026.xlsx
/// Hoja numérica, columna B de códigos XXXXX.XXX. Se separan variantes
/// con " / ", se normalizan espacios y se ordena sin duplicados.
class ProfessionIndex {
  ProfessionIndex(Iterable<String> names)
    : entries = {
        for (final name in names)
          if (name.isNotEmpty) fold(name): name,
      };
  final Map<String, String> entries;

  static ProfessionIndex? _cache;
  static Future<ProfessionIndex> load() async {
    if (_cache != null) return _cache!;
    try {
      final data = await rootBundle.loadString('assets/cuoc-2026.txt');
      return _cache ??= ProfessionIndex([
        ...careerSkills.keys,
        ...const LineSplitter().convert(data),
      ]);
    } catch (_) {
      return ProfessionIndex(careerSkills.keys);
    }
  }

  List<String> search(String query) {
    final key = fold(query.trim());
    if (key.isEmpty) return entries.values.toList();
    final words = key
        .split(RegExp(r'\s+'))
        .where((w) => !const {'de', 'en', 'del', 'la', 'y'}.contains(w))
        .toList();
    final first = <String>[], others = <String>[];
    for (final item in entries.entries) {
      if (item.key == key) {
        first.insert(0, item.value);
      } else if (item.key.startsWith(key)) {
        first.add(item.value);
      } else if (words.isNotEmpty && words.every(item.key.contains)) {
        others.add(item.value);
      }
    }
    return first..addAll(others);
  }
}

class ProfessionPicker extends StatelessWidget {
  const ProfessionPicker({
    super.key,
    required this.controller,
    required this.onChanged,
  });
  final TextEditingController controller;
  final VoidCallback onChanged;

  Future<void> open(BuildContext context) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (_) => _Picker(initial: controller.text),
    );
    if (!context.mounted || choice == null || choice == controller.text) return;
    controller.text = choice;
    onChanged();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: controller,
      readOnly: true,
      onTap: () => open(context),
      style: type(14, medium),
      decoration: InputDecoration(
        labelText: 'Profesión (opcional)',
        hintText: 'Busca o escribe tu profesión',
        filled: true,
        fillColor: white,
        border: const OutlineInputBorder(borderRadius: smallCorners),
        enabledBorder: const OutlineInputBorder(
          borderRadius: smallCorners,
          borderSide: BorderSide(color: border),
        ),
        suffixIcon: IconButton(
          tooltip: 'Elegir profesión',
          icon: const Icon(Icons.expand_more_rounded, color: teal),
          onPressed: () => open(context),
        ),
      ),
    ),
  );
}

class _Picker extends StatefulWidget {
  const _Picker({required this.initial});
  final String initial;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final search = TextEditingController();
  final focus = FocusNode();
  ProfessionIndex? index;
  List<String> results = [];
  bool custom = false;

  @override
  void initState() {
    super.initState();
    ProfessionIndex.load().then((value) {
      if (!mounted) return;
      index = value;
      update(search.text);
    });
  }

  @override
  void dispose() {
    search.dispose();
    focus.dispose();
    super.dispose();
  }

  void update(String text) => setState(() {
    results = custom ? [] : index?.search(text) ?? [];
  });

  void other() {
    if (fold(search.text.trim()) == 'otra') search.clear();
    setState(() => custom = true);
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final value = search.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final valid = value.isNotEmpty && fold(value) != 'otra';
    void choose(String v) => Navigator.pop(context, v);
    return Dialog(
      backgroundColor: white,
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510, maxHeight: 580),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Profesión u oficio', style: type(18, heavy)),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              gap,
              TextField(
                autofocus: true,
                controller: search,
                focusNode: focus,
                maxLength: 256,
                onChanged: update,
                onSubmitted: (_) {
                  if (!custom && fold(value) == 'otra') {
                    other();
                  } else if (custom && valid) {
                    choose(value);
                  } else if (results.isNotEmpty && valid) {
                    choose(results.first);
                  }
                },
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: paper,
                  border: const OutlineInputBorder(
                    borderRadius: smallCorners,
                    borderSide: BorderSide.none,
                  ),
                  hintText: custom
                      ? 'Escribe tu profesión'
                      : 'Buscar profesión',
                  prefixIcon: Icon(
                    custom ? Icons.edit_outlined : Icons.search_rounded,
                    color: teal,
                  ),
                ),
              ),
              gap,
              if (!custom) ...[
                Flexible(
                  child: index == null
                      ? const LinearProgressIndicator()
                      : results.isEmpty
                      ? Text(
                          'Elige Otra para escribir tu profesión.',
                          style: type(13, medium, muted),
                        )
                      : ListView.builder(
                          key: ValueKey(value),
                          itemCount: results.length,
                          itemBuilder: (_, i) {
                            final item = results[i];
                            return ListTile(
                              selected: item == widget.initial,
                              selectedTileColor: mint,
                              leading: const Icon(
                                Icons.work_outline_rounded,
                                color: teal,
                                size: 18,
                              ),
                              title: Text(item, style: type(14, medium)),
                              onTap: () => choose(item),
                            );
                          },
                        ),
                ),
                Text(
                  'DANE · CUOC 2026 y carreras de Camello',
                  style: type(11, medium, muted),
                ),
              ],
              gap,
              Wrap(
                spacing: 8,
                children: [
                  if (custom)
                    TextButton(
                      onPressed: () {
                        custom = false;
                        update(search.text);
                      },
                      child: const Text('Ver lista'),
                    )
                  else if (widget.initial.isNotEmpty)
                    TextButton(
                      onPressed: () => choose(''),
                      child: const Text('Quitar'),
                    ),
                  if (custom)
                    FilledButton(
                      onPressed: valid ? () => choose(value) : null,
                      child: const Text('Usar profesión'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: other,
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('Otra'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
