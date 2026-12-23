import 'dart:js_interop';

@JS('sessionStorage.getItem')
external JSString? _get(JSString key);
@JS('sessionStorage.setItem')
external void _set(JSString key, JSString value);
@JS('sessionStorage.removeItem')
external void _remove(JSString key);

String? readTab(String key) {
  try {
    return _get(key.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

void writeTab(String key, String? value) {
  try {
    if (value == null) {
      _remove(key.toJS);
    } else {
      _set(key.toJS, value.toJS);
    }
  } catch (_) {
    // Algunos navegadores bloquean el almacenamiento de pestaña.
  }
}
