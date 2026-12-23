import 'dart:async';
import 'package:empleo_colombia/design.dart';
import 'package:empleo_colombia/entry.dart';
import 'package:empleo_colombia/jobs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class TestAccount extends Account {
  TestAccount() : super(JobApi());
  final attempts = <Completer<void>>[];
  final cancellations = <Completer<void>>[];
  int successes = 0;
  Json? recovery;
  @override
  Future<Json> post(String action, Json data) async {
    expect(action, 'recover');
    recovery = data;
    return {};
  }

  @override
  Future<void> signIn(bool register, Json values, Completer<void> cancel) {
    cancellations.add(cancel);
    attempts.add(Completer<void>());
    return attempts.last.future;
  }
}

Future<TestAccount> open(WidgetTester tester, {bool create = false}) async {
  final account = TestAccount();
  tester.view.physicalSize = const Size(390, 850);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: camelloTheme(),
      home: StatefulBuilder(
        builder: (context, refresh) => Registration(
          account: account,
          register: create,
          switchMode: (mode) => refresh(() => create = mode!),
          success: () async {
            account.successes++;
          },
        ),
      ),
    ),
  );
  return account;
}

Finder field(int n) => find.byType(TextField).at(n);
Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Recuperación de Firebase usa solo el correo y permite volver', (
    tester,
  ) async {
    final account = await open(tester);
    account.storage = 'Firebase Auth';
    await tester.enterText(field(0), 'prueba@example.invalid');
    await tester.enterText(field(1), 'clave equivocada');
    await press(tester, find.text('¿Olvidaste tu contraseña?'));
    await press(tester, find.text('Enviar enlace'));
    expect(account.recovery, {'email': 'prueba@example.invalid'});
    await press(tester, find.text('Volver a ingresar'));
    expect(tester.widget<TextField>(field(1)).controller!.text, isEmpty);
    expect(
      tester.widget<TextField>(field(0)).controller!.text,
      'prueba@example.invalid',
    );
  });
  testWidgets('Código local obligatorio antes de cambiar la contraseña', (
    tester,
  ) async {
    final account = await open(tester);
    account.storage = 'Local';
    await tester.enterText(field(0), 'prueba@example.invalid');
    await press(tester, find.text('¿Olvidaste tu contraseña?'));
    await press(tester, find.text('Cambiar contraseña'));
    expect(account.recovery, isNull);
    final controls = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(controls.at(1), 'codigo');
    await tester.enterText(controls.at(2), 'contraseña de prueba');
    await press(tester, find.text('Cambiar contraseña'));
    expect(account.recovery?['code'], 'codigo');
    expect(find.textContaining('Contraseña actualizada'), findsOneWidget);
  });
  testWidgets(
    'Corrige errores locales, correo duplicado y clave incorrecta sin cerrar',
    (tester) async {
      final account = await open(tester, create: true);
      final submit = find.text('Crear perfil');
      await press(tester, submit);
      expect(tester.widget<TextField>(field(0)).focusNode!.hasFocus, isTrue);
      await tester.enterText(field(0), 'María O’Neill');
      await tester.enterText(field(2), 'mal@');
      await press(tester, submit);
      expect(find.textContaining('correo válido'), findsOneWidget);
      await tester.enterText(field(2), 'prueba@example.invalid');
      await tester.enterText(field(3), 'corta');
      await press(tester, submit);
      expect(find.textContaining('12 y 128'), findsOneWidget);
      await tester.enterText(field(3), 'clave para prueba');
      await press(tester, submit);
      expect(find.textContaining('Acepta el tratamiento'), findsOneWidget);
      expect(account.attempts, isEmpty);
      await press(tester, find.byType(Checkbox));
      await press(tester, submit);
      account.attempts.single.completeError(ProfileError(409, 'duplicado'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ya tiene una cuenta'), findsOneWidget);
      await press(tester, find.text('Ya tengo cuenta · Iniciar sesión'));
      expect(
        tester.widget<TextField>(field(0)).controller!.text,
        'prueba@example.invalid',
      );
      expect(tester.widget<TextField>(field(1)).controller!.text, isEmpty);
      expect(tester.widget<TextField>(field(1)).focusNode!.hasFocus, isTrue);
      tester.testTextInput.enterText('fallo');
      await press(tester, find.text('Ingresar a Camello'));
      account.attempts.last.completeError(ProfileError(401, 'fallo'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field(1)).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(field(1)).controller!.text, isEmpty);
      tester.testTextInput.enterText('segunda incorrecta');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      account.attempts.last.completeError(ProfileError(401, 'fallo'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field(1)).focusNode!.hasFocus, isTrue);
      tester.testTextInput.enterText('otra clave');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(account.attempts.length, 4);
      account.attempts.last.complete();
      await tester.pumpAndSettle();
      expect(account.successes, 1);
    },
  );

  testWidgets(
    'Permite editar durante la espera, evita doble envío y descarta respuestas tardías',
    (tester) async {
      final account = await open(tester);
      await tester.enterText(field(0), 'prueba@example.invalid');
      await tester.enterText(field(1), 'clave');
      final submit = find.text('Ingresar a Camello');
      await press(tester, submit);
      await tester.enterText(field(1), 'corrección');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      expect(account.attempts.length, 1);
      account.attempts.single.completeError(ProfileError(401, 'fallo'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field(1)).controller!.text, 'corrección');
      await press(tester, submit);
      account.attempts.last.completeError(TimeoutException('timeout'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Revisa tu conexión'), findsOneWidget);
      await press(tester, submit);
      await press(tester, find.text('Crear una cuenta'));
      expect(account.cancellations.last.isCompleted, isTrue);
      account.attempts.last.complete();
      await tester.pumpAndSettle();
      expect(find.text('Crea tu perfil'), findsOneWidget);
      expect(account.successes, 0);
    },
  );
}
