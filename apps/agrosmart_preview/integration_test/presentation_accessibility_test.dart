import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart' as foundation;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' as services;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:agrosmart_preview/main.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/resource_access.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:agrosmart_preview/ui/presentation_policy.dart';
import 'package:agrosmart_preview/ui/visible_snapshot.dart';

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

Future<void> _until(WidgetTester tester, bool Function() condition) async {
  final clock = Stopwatch()..start();
  while (!condition()) {
    if (clock.elapsed > const Duration(seconds: 90)) fail('UI not ready');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump();
}

Future<void> _loginLayout(WidgetTester tester, Size size, double scale,
    Future<void> Function() body) async {
  final dir = await Directory.systemTemp.createTemp('agro-presentation-qa-');
  final key = randomProbeKey();
  final file = File('${dir.path}/identity.db');
  final seed = LocalAuth(IdentityDatabase(file,key));
  try {
    await seed.register(username:'qa_layout',displayName:'Synthetic layout',
        password:'Synthetic layout password 123!',workspace:'Layout QA farm');
  } finally { await seed.close(); }
  _TrackedDatabase? opened;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  try {
    await tester.pumpWidget(MaterialApp(theme: agroTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ), home: AccountPage.forTesting(openDatabase: () async {
        final db = _TrackedDatabase(file, key);
        opened = db;
        return db;
      })));
    // The ListView creates off-screen children lazily. At 320dp with
    // doubled text the introductory card can fill the viewport, so waiting
    // for the username finder before scrolling cannot make progress.
    await _until(tester, () => opened != null);
    await tester.scrollUntilVisible(_field('Usuario'), 120,
        scrollable: find.byType(Scrollable).first, maxScrolls: 80);
    await tester.ensureVisible(_field('Usuario'));
    await tester.pump();
    expect(_field('Usuario').hitTestable(), findsOneWidget);
    await body();
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    if (opened != null) await opened!.closed.future.timeout(const Duration(seconds: 30));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    await dir.delete(recursive: true);
  }
}

WorkspaceAccess _access({bool portable = true, bool create = true,
    Set<String> roles = const {'Owner'}, Set<String> permissions = const {'audit.read'},
    Set<ResourceKind> kinds = const {ResourceKind.producer}, int? count = 2,
    bool older = false, bool revoke = true, bool manage = true,
    List<WorkspaceMember>? members = const [WorkspaceMember('Synthetic','Owner','active')],
    List<WorkspaceEvent>? events = const [WorkspaceEvent('local.account.created','x',1,false)]}) =>
  WorkspaceAccess(name:'Synthetic',roles:roles,permissions:permissions,resourceKinds:kinds,
      producerCount:count,members:members,events:events,canManageMembers:manage,
      canCreateMember:create,canRevokeMember:revoke,canPortableArchive:portable,auditHasOlder:older);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('layout widths and accessible themes', (tester) async {
    expect(PresentationLayout.forWidth(320,signedIn:false).padding,12);
    expect(PresentationLayout.forWidth(1024,signedIn:false).maxWidth,540);
    expect(PresentationLayout.forWidth(1024,signedIn:true).maxWidth,820);
    expect(PresentationLayout.forWidth(500,signedIn:true).maxWidth,540);
    for (final brightness in Brightness.values) {
      for (final contrast in [false,true]) {
        final theme = agroTheme(brightness,highContrast:contrast);
        expect(theme.colorScheme.brightness,brightness);
        expect(theme.materialTapTargetSize,MaterialTapTargetSize.padded);
        expect(theme.visualDensity,VisualDensity.standard);
        final scheme = theme.colorScheme;
        for (final pair in [(scheme.onSurface,scheme.surface),(scheme.onPrimary,scheme.primary)]) {
          final a = pair.$1.computeLuminance(), b = pair.$2.computeLuminance();
          final contrastRatio = a > b ? (a+0.05)/(b+0.05) : (b+0.05)/(a+0.05);
          expect(contrastRatio,greaterThanOrEqualTo(4.5));
        }
      }
    }
  });
  testWidgets('unsupported native target is blocked before account UI', (tester) async {
    foundation.debugDefaultTargetPlatformOverride = foundation.TargetPlatform.windows;
    try {
      await tester.pumpWidget(const AgroSmartApp());
      await tester.pump();
      expect(find.text('Plataforma aún no validada'),findsOneWidget);
      expect(find.byType(AccountPage),findsNothing);
      expect(_field('Usuario'),findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally { foundation.debugDefaultTargetPlatformOverride = null; }
  });
  testWidgets('compact 320dp login with doubled text can reach submit', (tester) async {
    await _loginLayout(tester,const Size(320,568),2,() async {
      final submit = find.widgetWithText(FilledButton,'Iniciar sesión');
      await tester.scrollUntilVisible(submit,120,scrollable:find.byType(Scrollable).first);
      await tester.ensureVisible(submit);
      await tester.pump();
      expect(submit.hitTestable(),findsOneWidget);
      expect(tester.widget<FilledButton>(submit).onPressed,isNotNull);
      expect(tester.getSize(submit).height,greaterThanOrEqualTo(48));
      expect(tester.takeException(),isNull);
    });
  });
  testWidgets('wide login retains bounded form and labeled controls', (tester) async {
    await _loginLayout(tester,const Size(1024,900),1,() async {
      final semantics = tester.ensureSemantics();
      try {
        expect(tester.getSize(_field('Usuario')).width,lessThanOrEqualTo(540));
        await tester.scrollUntilVisible(find.byTooltip('Mostrar contraseña'),100,
            scrollable:find.byType(Scrollable).first);
        expect(find.byTooltip('Mostrar contraseña'),findsOneWidget);
        await expectLater(tester,meetsGuideline(labeledTapTargetGuideline));
        expect(tester.takeException(),isNull);
      } finally { semantics.dispose(); }
    });
  });
  testWidgets('keyboard next and done actions on login form', (tester) async {
    await _loginLayout(tester,const Size(540,900),1,() async {
      await tester.ensureVisible(_field('Usuario'));
      expect(tester.widget<TextField>(_field('Usuario')).textInputAction,services.TextInputAction.next);
      await tester.enterText(_field('Usuario'),'qa_layout');
      await tester.pump();
      await tester.testTextInput.receiveAction(services.TextInputAction.next);
      await tester.pump();
      final password = _field('Contraseña');
      await tester.ensureVisible(password);
      expect(tester.widget<TextField>(password).textInputAction,services.TextInputAction.done);
      expect(tester.widget<TextField>(password).onSubmitted,isNotNull);
      final editor = tester.widget<EditableText>(find.descendant(of:password,matching:find.byType(EditableText)));
      expect(editor.focusNode.hasFocus,isTrue);
      expect(tester.takeException(),isNull);
    });
  });
  testWidgets('signed-in wide workspace and accessibility scale retain security', (tester) async {
    await _loginLayout(tester,const Size(1024,900),1.5,() async {
      await tester.ensureVisible(_field('Usuario'));
      await tester.enterText(_field('Usuario'),'qa_layout');
      await tester.scrollUntilVisible(_field('Contraseña'),100,scrollable:find.byType(Scrollable).first);
      await tester.enterText(_field('Contraseña'),'Synthetic layout password 123!');
      final submit = find.widgetWithText(FilledButton,'Iniciar sesión');
      await tester.scrollUntilVisible(submit,100,scrollable:find.byType(Scrollable).first);
      await tester.tap(submit);
      await tester.pump();
      final scroll = find.byType(Scrollable).first;
      tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await _until(tester,()=>find.text('Hola, Synthetic layout').evaluate().isNotEmpty);
      final farm = find.widgetWithText(ListTile,'Layout QA farm');
      await tester.scrollUntilVisible(farm,100,scrollable:scroll);
      expect(tester.getSize(farm).width,greaterThan(540));
      await tester.tap(farm);
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Tus roles: Propietario'),100,
          scrollable:scroll,maxScrolls:300,duration:const Duration(milliseconds:100));
      expect(tester.takeException(),isNull);
      await tester.tap(find.byTooltip('Cerrar sesión'));
      await tester.pump();
      tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await tester.pump();
      expect(find.text('Bienvenido al campo'),findsOneWidget);
      expect(find.text('Layout QA farm'),findsNothing);
    });
  });
  testWidgets('unchanged snapshot equivalence requires every capability and visible field', (tester) async {
    final base = _access();
    expect(sameWorkspaceAccess(base,_access()),isTrue);
    for (final changed in [
      _access(portable:false),_access(create:false),_access(revoke:false),_access(manage:false),
      _access(roles:{'Viewer'}),_access(permissions:{}),_access(kinds:{}),_access(count:3),
      _access(older:true),_access(members:null),_access(events:null),
      _access(members:[const WorkspaceMember('Synthetic','Owner','revoked')]),
      _access(events:[const WorkspaceEvent('local.account.created','x',1,true)]),
      _access(events:[const WorkspaceEvent('local.account.created','x',1,false,targetName:'Other')]),
    ]) { expect(sameWorkspaceAccess(base,changed),isFalse); }
    expect(sameWorkspaceAccess(null,base),isFalse);
    expect(sameWorkspaces([const LocalWorkspace('a','A')],[const LocalWorkspace('a','A')]),isTrue);
    expect(sameWorkspaces([const LocalWorkspace('a','A')],[const LocalWorkspace('b','A')]),isFalse);
    expect(sameResources([const ResourceSummary('a','A')],[const ResourceSummary('a','B')]),isFalse);
  });
}
