import 'dart:convert';
import 'jobs.dart';
import 'tab_store.dart' if (dart.library.js_interop) 'tab_store_web.dart';

/// Solo preferencias de presentación. El servidor decide qué cuenta está activa.
class ResumeView {
  static const _key = 'camello.view.v1';
  static const _form = 'camello.form.v1';
  static String? get form => readTab(_form);
  static void rememberForm(bool? register) => writeTab(
    _form,
    register == null
        ? null
        : register
        ? 'register'
        : 'login',
  );
  static void clear() {
    writeTab(_key, null);
    rememberForm(null);
  }

  static void save(Json data) {
    final raw = jsonEncode(data);
    writeTab(_key, raw.length <= 16384 ? raw : null);
  }

  static Json? load(String? uid) => parse(readTab(_key), uid);
  static Json? parse(String? raw, String? uid) {
    if (raw == null || raw.length > 16384) return null;
    try {
      final v = jsonDecode(raw) as Json;
      if (!v.containsKey('owner') || v['owner'] != uid) return null;
      int bounded(String key, int min, int max) {
        final n = v[key];
        return n is int && n >= min && n <= max ? n : min;
      }

      String text(String key, int max) {
        final t = v[key];
        return t is String &&
                t.length <= max &&
                !RegExp(r'[\x00-\x1f]').hasMatch(t)
            ? t
            : '';
      }

      final filters = <String, dynamic>{};
      for (final e in (v['filters'] as Json? ?? {}).entries) {
        final values = e.value;
        if (filterNames.containsKey(e.key) &&
            values is List &&
            values.length <= 100 &&
            values.every((x) => x is String && x.length <= 256)) {
          filters[e.key] = values;
        }
      }
      final id = text('detail', 24);
      return {
        'tab': bounded('tab', 0, 4),
        'offset': bounded('offset', 0, 500000),
        'limit': bounded('limit', 12, 600),
        'page': bounded('page', 1, 10),
        'query': text('query', 200),
        'city': text('city', 60),
        'sort': text('sort', 50),
        'viewed': text('viewed', 20),
        'stack': v['stack'] == true,
        'filters': filters,
        if (RegExp(r'^[0-9a-f]{24}$').hasMatch(id)) 'detail': id,
      };
    } catch (_) {
      return null;
    }
  }
}
