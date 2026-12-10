import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/main.dart' show AccountPage;
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

const _user = 'qa_automated';
const _password = 'Synthetic QA phrase only 123!';
const _farm = 'Isolated QA farm';
const _display = 'Synthetic QA';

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

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  final limit = Stopwatch()..start();
  while (!condition()) {
    if (limit.elapsed > const Duration(seconds: 90)) {
      fail('Timed out waiting for a UI state.');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
}

Finder _field(String label) => find.byWidgetPredicate((w) =>
    w is TextField && w.decoration?.labelText == label);

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
}

Future<void> _top(WidgetTester tester) async {
  final scroll = find.byType(Scrollable).first;
  if (scroll.evaluate().isNotEmpty) {
    final position = tester.state<ScrollableState>(scroll).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pump();
  }
}

Future<void> _login(WidgetTester tester, {String password = _password}) async {
  await _top(tester);
  await _until(tester, () => _field('Usuario').evaluate().isNotEmpty);
  await tester.ensureVisible(_field('Usuario'));
  await tester.enterText(_field('Usuario'), _user);
  await tester.scrollUntilVisible(_field('Contraseña'), 120, scrollable: find.byType(Scrollable).first);
  await tester.enterText(_field('Contraseña'), password);
  final submit = find.widgetWithText(FilledButton, 'Iniciar sesión');
  await tester.scrollUntilVisible(submit, 150, scrollable: find.byType(Scrollable).first);
  await _tapVisible(tester, submit);
  await tester.pump();
  await _top(tester);
  await _until(tester, () => find.text('Hola, $_display').evaluate().isNotEmpty);
  final farm = find.widgetWithText(ListTile, _farm);
  await tester.scrollUntilVisible(farm, 150, scrollable: find.byType(Scrollable).first);
  await _tapVisible(tester, farm);
  await tester.pump();
  await tester.scrollUntilVisible(find.text('Tus roles: Propietario'), 120,
      scrollable: find.byType(Scrollable).first, maxScrolls: 300,
      duration: const Duration(milliseconds: 100));
}

Future<void> _waitReal(WidgetTester tester, Duration duration) async {
  final clock = Stopwatch()..start();
  while (clock.elapsed < duration) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _expectLocked(WidgetTester tester) async {
  await _top(tester);
  expect(find.text('Bienvenido al campo'), findsOneWidget);
  expect(find.text('Tus roles: Propietario'), findsNothing);
  expect(find.text(_farm), findsNothing);
  await tester.scrollUntilVisible(_field('Contraseña'), 120, scrollable: find.byType(Scrollable).first);
  expect(tester.widget<TextField>(_field('Contraseña')).controller!.text, isEmpty);
}

Future<void> _fixture(WidgetTester tester, Future<void> Function() body,
    {void Function(IdentityDatabase)? onOpen}) async {
  final dir = await Directory.systemTemp.createTemp('agro-ui-qa-');
  final file = File('${dir.path}/identity.db');
  final key = randomProbeKey();
  final seed = LocalAuth(IdentityDatabase(file, key));
  _TrackedDatabase? opened;
  try {
    try {
      await seed.register(username: _user, displayName: _display,
          password: _password, workspace: _farm);
    } finally { await seed.close(); }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(home: AccountPage.forTesting(
      openDatabase: () async {
        final db = _TrackedDatabase(file, key);
        opened = db;
        onOpen?.call(db);
        return db;
      },
    )));
    await body();
  } finally {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    final db = opened;
    if (db != null) await db.closed.future.timeout(const Duration(seconds: 30));
    await dir.delete(recursive: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('UI: login, workspace, manual logout, reauthentication and inactive lock', (tester) async {
    await _fixture(tester, () async {
      await _login(tester);
      await _tapVisible(tester, find.byTooltip('Cerrar sesión'));
      await tester.pump();
      await _expectLocked(tester);
      await _login(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await _expectLocked(tester);
      await _login(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await _expectLocked(tester);
    });
  });
  testWidgets('Repository: logout cancels pending login and protected reads', (tester) async {
    final dir = await Directory.systemTemp.createTemp('agro-race-qa-');
    final auth = LocalAuth(IdentityDatabase(File('${dir.path}/race.db'), randomProbeKey()));
    try {
      await auth.register(username: _user, displayName: _display,
          password: _password, workspace: _farm);
      final pending = auth.login(_user, _password);
      final denied = expectLater(pending, throwsA(isA<AuthDenied>()));
      auth.logout();
      await denied;
      expect(auth.session, isNull);
      await auth.login(_user, _password);
      final space = (await auth.workspaces()).single;
      final read = auth.workspaceAccess(space.id);
      final rejected = expectLater(read, throwsA(isA<AuthDenied>()));
      auth.logout();
      await rejected;
      expect(auth.session, isNull);
      expect(auth.recordUserActivity(), isFalse);
    } finally {
      await auth.close();
      await dir.delete(recursive: true);
    }
  });
  testWidgets('UI: password change requires reauthentication and clears session', (tester) async {
    await _fixture(tester, () async {
      const replacement = 'Synthetic QA replacement 456!';
      await _login(tester);
      final change = find.widgetWithText(OutlinedButton, 'Cambiar contraseña');
      await tester.scrollUntilVisible(change, 150, scrollable: find.byType(Scrollable).first);
      await _tapVisible(tester, change);
      await tester.pump();
      await _top(tester);
      for (final entry in <String, String>{
        'Contraseña actual': _password,
        'Nueva contraseña': replacement,
        'Confirmar nueva contraseña': replacement,
      }.entries) {
        final input = _field(entry.key);
        await tester.scrollUntilVisible(input, 120, scrollable: find.byType(Scrollable).first);
        await tester.enterText(input, entry.value);
      }
      final save = find.widgetWithText(FilledButton, 'Guardar nueva contraseña');
      await tester.scrollUntilVisible(save, 120, scrollable: find.byType(Scrollable).first);
      await _tapVisible(tester, save);
      await tester.pump();
      await _top(tester);
      await _until(tester, () => find.text('Bienvenido al campo').evaluate().isNotEmpty);
      await _expectLocked(tester);
      final login = find.widgetWithText(FilledButton, 'Iniciar sesión');
      await tester.scrollUntilVisible(login, 120, scrollable: find.byType(Scrollable).first);
      await _until(tester, () => login.evaluate().isNotEmpty && tester.widget<FilledButton>(login).onPressed != null);
      await _login(tester, password: replacement);
    });
  });
  testWidgets('UI: manual checkpoint requires sign-in and current password', (tester) async {
    await _fixture(tester, () async {
      await _until(tester, () => _field('Usuario').evaluate().isNotEmpty);
      final checkpoint = find.widgetWithText(OutlinedButton, 'Crear punto de recuperación local');
      expect(checkpoint, findsNothing);
      await _login(tester);
      await tester.scrollUntilVisible(checkpoint, 120, scrollable: find.byType(Scrollable).first);
      await _tapVisible(tester, checkpoint);
      await tester.pump();
      await _top(tester);
      final password = _field('Contraseña actual');
      await tester.scrollUntilVisible(password, 120, scrollable: find.byType(Scrollable).first);
      await tester.enterText(password, _password);
      final confirm = find.widgetWithText(FilledButton, 'Confirmar punto de recuperación');
      await tester.scrollUntilVisible(confirm, 120, scrollable: find.byType(Scrollable).first);
      await _tapVisible(tester, confirm);
      await tester.pump();
      await _top(tester);
      await _until(tester, () => _field('Usuario').evaluate().isNotEmpty);
      await _expectLocked(tester);
      final login = find.widgetWithText(FilledButton, 'Iniciar sesión');
      await tester.scrollUntilVisible(login, 120, scrollable: find.byType(Scrollable).first);
      await _until(tester, () => login.evaluate().isNotEmpty && tester.widget<FilledButton>(login).onPressed != null);
      await _login(tester);
      await tester.scrollUntilVisible(find.text('Solicitud de punto de recuperación local'), 120,
          scrollable: find.byType(Scrollable).first, maxScrolls: 100);
      expect(find.text('Solicitud de punto de recuperación local'), findsOneWidget);
    });
  });
  testWidgets('UI: a disabled visible account is locked without user action', (tester) async {
    late IdentityDatabase db;
    await _fixture(tester, () async {
      await _login(tester);
      await db.customStatement("UPDATE users SET disabled=1 WHERE login_name=?", [_user]);
      await _until(tester, () => find.byTooltip('Cerrar sesión').evaluate().isEmpty);
      await _expectLocked(tester);
    }, onOpen: (opened) { db = opened; });
  });
  testWidgets('UI: authorized resource disappears after permission revocation', (tester) async {
    late IdentityDatabase db;
    await _fixture(tester, () async {
      await _login(tester);
      final org = (await db.customSelect('SELECT id FROM organizations').getSingle()).read<String>('id');
      await db.customStatement('INSERT INTO producers(id,organization_id,full_name,phone,community,created_at,updated_at) VALUES(?,?,?,?,?,?,?)',[newId(),org,'QA visible producer','QA private phone','QA','x','x']);
      final button = find.widgetWithText(TextButton, 'Productores');
      await tester.scrollUntilVisible(button,120,scrollable:find.byType(Scrollable).first);
      // Poll may own the repository briefly; retry the harmless UI action.
      final limit = Stopwatch()..start();
      while (find.text('QA visible producer').evaluate().isEmpty) {
        if (limit.elapsed > const Duration(seconds:30)) { fail('Authorized resource not visible'); }
        if (button.evaluate().isNotEmpty && tester.widget<TextButton>(button).onPressed != null) {
          await _tapVisible(tester, button);
        }
        await tester.pump(const Duration(milliseconds:250));
      }
      expect(find.text('QA private phone'),findsNothing);
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='producer.read'");
      await _until(tester, () => find.text('QA visible producer').evaluate().isEmpty && button.evaluate().isEmpty);
      expect(find.byTooltip('Cerrar sesión'),findsOneWidget);
    }, onOpen: (opened) { db = opened; });
  });
  testWidgets('UI: owner creates local member and management closes session', (tester) async {
    late IdentityDatabase db;
    await _fixture(tester, () async {
      await _login(tester);
      final manage = find.widgetWithText(TextButton,'Administrar accesos');
      await tester.scrollUntilVisible(manage,120,scrollable:find.byType(Scrollable).first);
      final create = find.widgetWithText(TextButton,'Crear miembro local');
      final clock = Stopwatch()..start();
      while (create.evaluate().isEmpty) {
        if (clock.elapsed > const Duration(seconds:30)) { fail('Management did not open'); }
        if (manage.evaluate().isNotEmpty && tester.widget<TextButton>(manage).onPressed != null) {
          await _tapVisible(tester, manage);
        }
        await tester.pump(const Duration(milliseconds:100));
      }
      await tester.ensureVisible(create);
      await _tapVisible(tester, create); await tester.pump();
      final fields = <String,String>{
        'Usuario nuevo':'qa_ui_member', 'Nombre del miembro':'QA UI member',
        'Contraseña del nuevo miembro':'Synthetic new member phrase 789!',
        'Confirmar contraseña del miembro':'Synthetic new member phrase 789!',
        'Tu contraseña de propietario':_password,
      };
      // The periodic refresh can own the repository briefly. Taps that open a
      // form are harmless; retry only until the form is present.
      while (_field('Usuario nuevo').evaluate().isEmpty) {
        if (clock.elapsed > const Duration(seconds:30)) { fail('Member form did not open'); }
        if (create.evaluate().isNotEmpty) { await _tapVisible(tester, create); }
        await tester.pump(const Duration(milliseconds:100));
      }
      for (final entry in fields.entries) {
        final field = _field(entry.key);
        await tester.ensureVisible(field); await tester.enterText(field,entry.value);
        await tester.pump();
      }
      final confirm = find.widgetWithText(FilledButton,'Confirmar alta local');
      await tester.ensureVisible(confirm);
      final submitClock = Stopwatch()..start();
      while (find.byTooltip('Cerrar sesión').evaluate().isNotEmpty) {
        if (submitClock.elapsed > const Duration(seconds:45)) { fail('Member operation did not finish'); }
        if (confirm.evaluate().isNotEmpty && tester.widget<FilledButton>(confirm).onPressed != null) {
          await _tapVisible(tester, confirm);
        }
        await tester.pump(const Duration(milliseconds:200));
      }
      await _expectLocked(tester);
      final rows = await db.customSelect("SELECT mr.role_code FROM member_roles mr JOIN organization_members m ON m.id=mr.member_id JOIN users u ON u.id=m.user_id WHERE u.login_name='qa_ui_member'").get();
      expect(rows.single.read<String>('role_code'),'Viewer');
      expect(find.text('Synthetic new member phrase 789!'),findsNothing);
    }, onOpen:(opened) { db = opened; });
  });
  testWidgets('UI: management disappears when owner role.assign is revoked', (tester) async {
    late IdentityDatabase db;
    await _fixture(tester, () async {
      await _login(tester);
      final manage = find.widgetWithText(TextButton,'Administrar accesos');
      await tester.scrollUntilVisible(manage,120,scrollable:find.byType(Scrollable).first);
      final create = find.widgetWithText(TextButton,'Crear miembro local');
      final clock = Stopwatch()..start();
      while (create.evaluate().isEmpty) {
        if (clock.elapsed > const Duration(seconds:30)) { fail('Management did not open'); }
        if (manage.evaluate().isNotEmpty && tester.widget<TextButton>(manage).onPressed != null) {
          await _tapVisible(tester, manage);
        }
        await tester.pump(const Duration(milliseconds:100));
      }
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='role.assign'");
      await _until(tester,() => create.evaluate().isEmpty && manage.evaluate().isEmpty);
      expect(find.byTooltip('Cerrar sesión'),findsOneWidget);
    }, onOpen:(opened) { db = opened; });
  });
  testWidgets('UI: portable backup form disappears when export permission is revoked', (tester) async {
    late IdentityDatabase db;
    await _fixture(tester, () async {
      await _login(tester);
      final start = find.widgetWithText(TextButton,'Crear respaldo portátil');
      await tester.scrollUntilVisible(start,120,scrollable:find.byType(Scrollable).first,maxScrolls:300);
      final field = _field('Frase del archivo (20 caracteres mínimo)');
      final clock = Stopwatch()..start();
      while (field.evaluate().isEmpty) {
        if (clock.elapsed > const Duration(seconds:30)) { fail('Portable form did not open'); }
        if (start.evaluate().isNotEmpty && tester.widget<TextButton>(start).onPressed != null) {
          await _tapVisible(tester, start);
        }
        await tester.pump(const Duration(milliseconds:100));
      }
      await tester.ensureVisible(field);
      expect(tester.widget<TextField>(field).obscureText,isTrue);
      await tester.enterText(field,'Synthetic portable phrase for UI');
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='report.export'");
      await _until(tester,()=>field.evaluate().isEmpty && start.evaluate().isEmpty);
      expect(find.byTooltip('Cerrar sesión'),findsOneWidget);
    },onOpen:(opened) { db=opened; });
  });
  testWidgets('UI: audit panel disappears after audit permission is revoked', (tester) async {
    late IdentityDatabase db;
    await _fixture(tester, () async {
      await _login(tester);
      final title = find.text('Bitácora de seguridad');
      await tester.scrollUntilVisible(title,120,scrollable:find.byType(Scrollable).first,maxScrolls:300);
      expect(title,findsOneWidget);
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='audit.read'");
      await _until(tester,()=>title.evaluate().isEmpty);
      expect(find.text('Verificar integridad local'),findsNothing);
      expect(find.byTooltip('Cerrar sesión'),findsOneWidget);
    },onOpen:(opened) { db=opened; });
  });
  if (const bool.fromEnvironment('AGRO_QA_FULL_TIMING')) {
    testWidgets('UI: real idle timer expires after user activity', (tester) async {
      await _fixture(tester, () async {
        await _login(tester);
        await _waitReal(tester, const Duration(seconds: 60));
        final role = find.text('Tus roles: Propietario');
        await tester.ensureVisible(role);
        await _tapVisible(tester, role);
        await tester.pump();
        await _waitReal(tester, const Duration(seconds: 70));
        expect(find.text('Bienvenido al campo'), findsNothing);
        expect(find.byTooltip('Cerrar sesión'), findsOneWidget);
        await _waitReal(tester, const Duration(seconds: 55));
        await _top(tester);
        await _expectLocked(tester);
      });
    });
  }
}
