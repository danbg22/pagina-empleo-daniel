import 'dart:convert';
import 'package:empleo_colombia/resume_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Restaura la vista solo para la cuenta activa y descarta datos ajenos',
    () {
      final raw = jsonEncode({
        'owner': 'uno',
        'tab': 3,
        'limit': 48,
        'offset': 550,
        'page': 2,
        'query': 'seguridad y salud',
        'city': 'Cali',
        'detail': '0123456789abcdef01234567',
        'filters': {
          'company': ['Cerrejón'],
          'inventado': ['a'],
        },
        'password': 'descartar',
        'url': 'descartar',
      });
      expect(ResumeView.parse(raw, null), isNull);
      expect(ResumeView.parse(raw, 'dos'), isNull);
      final saved = ResumeView.parse(raw, 'uno')!;
      expect(saved['tab'], 3);
      expect(saved['offset'], 550);
      expect(saved['query'], 'seguridad y salud');
      expect(saved['filters'], {
        'company': ['Cerrejón'],
      });
      expect(saved['detail'], '0123456789abcdef01234567');
      expect(saved.containsKey('password'), isFalse);
      expect(saved.containsKey('url'), isFalse);
    },
  );

  test('Ignora almacenamiento dañado y limita la paginación restaurada', () {
    expect(ResumeView.parse('{', null), isNull);
    expect(ResumeView.parse('[]', null), isNull);
    final saved = ResumeView.parse(
      jsonEncode({
        'owner': null,
        'tab': 99,
        'limit': 999999,
        'page': 9999,
        'offset': -10,
        'query': 'a' * 201,
        'detail': 'desconocida',
        'filters': {
          'company': [42],
        },
      }),
      null,
    )!;
    expect(saved['tab'], 0);
    expect(saved['limit'], 12);
    expect(saved['page'], 1);
    expect(saved['offset'], 0);
    expect(saved['query'], '');
    expect(saved['filters'], isEmpty);
    expect(saved['detail'], isNull);
  });
}
