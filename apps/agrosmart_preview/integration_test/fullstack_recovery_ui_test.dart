// QA-only. No persistent app-support database, production accounts or keys.
import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/main.dart' show AccountPage;
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/lab_credential_anchor.dart';
import 'package:agrosmart_preview/auth/qa_recovery_store.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

class _TrackedDatabase extends IdentityDatabase {
  _TrackedDatabase(super.file, super.key);
  final closed = Completer<void>();
  @override
  Future<void> close() async {
    try { await super.close(); } finally {
      if (!closed.isCompleted) closed.complete();
    }
  }
}

Finder _field(String label) => find.byWidgetPredicate((w) =>
    w is TextField && w.decoration?.labelText == label);
Future<void> _until(WidgetTester t, bool Function() ready) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 90)) fail('QA UI state not reached');
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pump();
}
Future<void> _top(WidgetTester t) async {
  final scroll = find.byType(Scrollable).first;
  if (scroll.evaluate().isNotEmpty) {
    final p = t.state<ScrollableState>(scroll).position;
    p.jumpTo(p.minScrollExtent);
    await t.pump();
  }
}
Future<void> _visible(WidgetTester t, Finder f) async {
  await _top(t);
  await t.scrollUntilVisible(f, 100, scrollable: find.byType(Scrollable).first,
      maxScrolls: 100, duration: const Duration(milliseconds: 100));
  await t.ensureVisible(f);
  await t.pump();
  // Do not include a code or credential in failure output.
  if (f.hitTestable().evaluate().length != 1) fail('QA control is not reachable');
}
Future<void> _enter(WidgetTester t, String label, String value) async {
  final f = _field(label);
  await _visible(t, f);
  await t.enterText(f, value);
  await t.pump();
}
Future<void> _tap(WidgetTester t, Finder f) async {
  await _visible(t, f);
  await t.tap(f);
  await t.pump();
}
Future<void> _message(WidgetTester t, String text) async {
  // Message is at the bottom of a lazy ListView. Scroll instead of waiting
  // for a widget that may not yet be built.
  await _visible(t, find.text(text));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Integrated recovery UI: issue, reset, reject old password and replay', (t) async {
    const user = 'qa_closure_ui';
    const old = 'Synthetic QA closure old 123!';
    const next = 'Synthetic QA closure new 456!';
    final dir = await Directory.systemTemp.createTemp('agro-closure-ui-');
    final identity = File('${dir.path}/identity.db');
    final registry = File('${dir.path}/registry.db');
    final key = randomProbeKey(), registryKey = randomProbeKey();
    final seed = LocalAuth(IdentityDatabase(identity, key));
    String? fixtureId;
    _TrackedDatabase? opened;
    try {
      try {
        await seed.register(username:user, displayName:'QA Closure', password:old, workspace:'QA Closure Farm');
        await seed.login(user,old);
        fixtureId = seed.session!.userId;
      } finally { await seed.close(); }
      QaRecoveryStore.openFile(registry,registryKey,create:true).close();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(MaterialApp(home:AccountPage.forTesting(
        openDatabase: () async { final db = _TrackedDatabase(identity,key); opened = db; return db; },
        openRecoveryStore: () async => QaRecoveryStore.openFile(registry,registryKey,create:false),
      )));
      await _until(t, () => opened != null && find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await _enter(t,'Usuario',user);
      await _enter(t,'Contraseña',old);
      await _tap(t,find.widgetWithText(FilledButton,'Iniciar sesión'));
      await _until(t,()=>find.byTooltip('Cerrar sesión').evaluate().length==1);
      await _tap(t,find.widgetWithText(OutlinedButton,'Emitir código de recuperación QA'));
      await _enter(t,'Contraseña actual',old);
      await _tap(t,find.widgetWithText(FilledButton,'Confirmar operación QA'));
      await _until(t,()=>find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await _message(t,'Código QA emitido. Guárdalo fuera de esta app; se muestra una sola vez.');
      final codeFinder = find.byWidgetPredicate((w) => w is SelectableText && (w.data?.startsWith('ASR1-') ?? false));
      await _top(t);
      await t.scrollUntilVisible(codeFinder,100,scrollable:find.byType(Scrollable).first);
      final code = t.widget<SelectableText>(codeFinder).data!;
      if (code.length != 48) fail('Unexpected recovery code length');
      await t.tap(find.byTooltip('Cerrar sesión')); await t.pump();
      await _tap(t,find.widgetWithText(TextButton,'Olvidé mi contraseña (QA)'));
      await _enter(t,'Usuario',user);
      await _enter(t,'Código de recuperación QA',code);
      await _enter(t,'Nueva contraseña',next);
      await _enter(t,'Confirmar nueva contraseña',next);
      await _tap(t,find.widgetWithText(FilledButton,'Confirmar operación QA'));
      await _until(t,()=>find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await _message(t,'Contraseña QA restablecida. Inicia sesión con la nueva.');
      expect(find.byTooltip('Cerrar sesión'),findsNothing);
      await _enter(t,'Usuario',user);
      await _enter(t,'Contraseña',old);
      await _tap(t,find.widgetWithText(FilledButton,'Iniciar sesión'));
      await _until(t,()=>find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await _message(t,'No se pudo iniciar sesión con esos datos.');
      expect(find.byTooltip('Cerrar sesión'),findsNothing);
      await _enter(t,'Usuario',user);
      await _enter(t,'Contraseña',next);
      await _tap(t,find.widgetWithText(FilledButton,'Iniciar sesión'));
      await _until(t,()=>find.byTooltip('Cerrar sesión').evaluate().length==1);
      await _visible(t,find.text('QA Closure Farm'));
      await t.tap(find.byTooltip('Cerrar sesión')); await t.pump();
      await _tap(t,find.widgetWithText(TextButton,'Olvidé mi contraseña (QA)'));
      await _enter(t,'Usuario',user);
      await _enter(t,'Código de recuperación QA',code);
      const third = 'Synthetic QA closure third 789!';
      await _enter(t,'Nueva contraseña',third);
      await _enter(t,'Confirmar nueva contraseña',third);
      await _tap(t,find.widgetWithText(FilledButton,'Confirmar operación QA'));
      await _until(t,()=>find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await _message(t,'Operación QA denegada. No borres los datos ni las claves.');
      expect(find.byTooltip('Cerrar sesión'),findsNothing);
    } finally {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(const SizedBox.shrink()); await t.pump();
      final db = opened;
      if (db != null) await db.closed.future.timeout(const Duration(seconds:30));
      if (fixtureId != null) {
        // Only the synthetic fixture created by this test.
        await LabCredentialAnchor.disposeFixture(fixtureId);
      }
      await dir.delete(recursive:true);
    }
  });
}
