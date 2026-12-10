import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/schema_v2.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Encrypted v2 migration and five-role authorization', (tester) async {
    final dir = await Directory.systemTemp.createTemp('agro-role-test-');
    final file = File('${dir.path}/roles.db');
    final key = randomProbeKey();
    const password = 'Example only password 123';
    LocalAuth? cleanup;
    try {
      final v1 = EncryptedProbeDatabase(file,key);
      try {
        await v1.customSelect('SELECT count(*) FROM organizations').getSingle();
      } finally { await v1.close(); }
      // Build an isolated v2 fixture using the actual encrypted engine.
      final raw = sqlite.sqlite3.open(file.path);
      try {
        configureCipher(raw,key);
        raw.execute('PRAGMA foreign_keys=ON');
        raw.execute('BEGIN IMMEDIATE');
        for (final sql in schemaV2) { raw.execute(sql); }
        raw.execute("INSERT INTO organizations VALUES('11111111-1111-4111-8111-111111111111','Preserved v2','local','2026-12-04')");
        raw.execute('PRAGMA user_version=2');
        raw.execute('COMMIT');
      } finally { raw.close(); }
      final db = IdentityDatabase(file,key);
      final auth = LocalAuth(db);
      cleanup = auth;
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.single,5);
      expect((await db.customSelect("SELECT name FROM organizations WHERE name='Preserved v2'").getSingle()).read<String>('name'),'Preserved v2');
      await auth.register(username:'role_a',displayName:'Example A',password:password,workspace:'Farm A');
      await auth.register(username:'role_b',displayName:'Example B',password:password,workspace:'Farm B');
      await auth.login('role_b',password);
      final b = (await auth.workspaces()).single;
      auth.logout();
      await auth.login('role_a',password);
      final a = (await auth.workspaces()).single;
      final owner = await auth.workspaceAccess(a.id);
      expect(owner.roles,{'Owner'});
      expect(owner.producerCount,0);
      expect(owner.members!.single.name,'Example A');
      expect(owner.events!.map((event) => event.code),['local.account.credential_verified','local.account.created']);
      await expectLater(auth.workspaceAccess(b.id),throwsA(isA<AuthDenied>()));
      // These role mutations exist only in this isolated test fixture, not the app.
      for (final role in ['Administrator','AgriculturalTechnician','Worker','Viewer']) {
        await db.customStatement('DELETE FROM member_roles WHERE organization_id=?',[a.id]);
        await db.customStatement('INSERT INTO member_roles SELECT organization_id,id,? FROM organization_members WHERE organization_id=?',[role,a.id]);
        final view = await auth.workspaceAccess(a.id);
        expect(view.roles,{role});
        if (role == 'Administrator') {
          expect(view.members!.single.name,'Example A');
          expect(view.events,isNotEmpty);
          expect(view.producerCount,0);
        } else {
          expect(view.members,isNull);
          expect(view.events,isNull);
          expect(view.producerCount,isNull);
          await expectLater(auth.producerCount(a.id),throwsA(isA<AuthDenied>()));
        }
        expect(view.permissions.contains('role.assign'),isFalse);
        await expectLater(auth.workspaceAccess(b.id),throwsA(isA<AuthDenied>()));
      }
      await db.customStatement('DELETE FROM member_roles WHERE organization_id=?',[a.id]);
      await expectLater(auth.workspaceAccess(a.id),throwsA(isA<AuthDenied>()));
      expect(await auth.workspaces(),isEmpty);
      await db.customStatement('INSERT INTO member_roles SELECT organization_id,id,? FROM organization_members WHERE organization_id=?',['Owner',a.id]);
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='audit.read'");
      expect((await auth.workspaceAccess(a.id)).events,isNull);
      // A restricted role's producer.read cannot supply the missing grant of
      // a broad role. These mutations are synthetic and never exposed in UI.
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='producer.read'");
      await db.customStatement('INSERT INTO member_roles SELECT organization_id,id,? FROM organization_members WHERE organization_id=?',['Viewer',a.id]);
      final mixed = await auth.workspaceAccess(a.id);
      expect(mixed.roles, {'Owner','Viewer'});
      expect(mixed.permissions.contains('producer.read'), isTrue);
      expect(mixed.producerCount, isNull);
      await db.customStatement("UPDATE organization_members SET status='revoked' WHERE organization_id=?",[a.id]);
      await expectLater(auth.workspaceAccess(a.id),throwsA(isA<AuthDenied>()));
      auth.logout();
      await expectLater(auth.workspaceAccess(a.id),throwsA(isA<AuthDenied>()));
      await expectLater(db.customStatement("UPDATE audit_events SET event_code='tampered'"),throwsA(anything));
      await expectLater(db.customStatement('DELETE FROM audit_events'),throwsA(anything));
      await expectLater(db.customStatement('INSERT OR REPLACE INTO audit_events SELECT * FROM audit_events LIMIT 1'),throwsA(anything));
      expect((await db.customSelect('SELECT count(*) AS n FROM audit_events').getSingle()).read<int>('n'),4);
    } finally {
      if (cleanup != null) await cleanup.close();
      await dir.delete(recursive:true);
    }
  });
}
