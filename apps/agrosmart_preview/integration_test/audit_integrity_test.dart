import 'dart:io';
import 'package:agrosmart_preview/auth/audit_integrity.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const _name = 'qa_audit_owner';
const _password = 'Synthetic audit password 123!';
Future<void> _fixture(Future<void> Function(LocalAuth, IdentityDatabase, String, String) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-audit-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  try {
    await auth.register(username: _name, displayName: 'Audit QA', password: _password, workspace: 'Audit farm');
    await auth.login(_name, _password);
    final org = (await auth.workspaces()).single.id;
    final member = (await db.customSelect('SELECT id FROM organization_members').getSingle()).read<String>('id');
    await body(auth, db, org, member);
  } finally {
    await auth.close();
    await dir.delete(recursive: true);
  }
}
Future<void> _event(IdentityDatabase db, String org, String member, String code) =>
    db.customStatement('INSERT INTO audit_events VALUES(?,?,?,?,?,?)', [newId(),org,member,code,null,'2020-01-01T00:00:00Z']);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('HMAC matches independent Python vector', (tester) async {
    final db = sqlite.sqlite3.openInMemory();
    try {
      registerAuditMac(db, List.generate(32,(i)=>i.toRadixString(16).padLeft(2,'0')).join());
      final result = db.select('SELECT agro_audit_mac(?,?,?,?,?,?,?,?,?,?) AS mac', ['event','org',1,'event','member','local.account.created',null,'2026-12-05T12:00:00Z','live',List.filled(64,'0').join()]);
      expect(result.single['mac'],'06392d578ed8fd16c083b8dfe78780440bab9e4edd6fbd7be4c763eb8675a1cc');
    } finally { db.close(); }
  });
  testWidgets('Login decisions are sealed and do not disclose credentials', (tester) async {
    await _fixture((auth,db,org,member) async {
      auth.logout();
      await expectLater(auth.login(_name,'Incorrect synthetic password 123!'), throwsA(isA<AuthDenied>()));
      await auth.login(_name,_password);
      final events = (await auth.workspaceAccess(org,auditFilter:AuditFilter.account)).events!;
      expect(events.map((e)=>e.code),['local.account.credential_verified','local.account.login_rejected','local.account.credential_verified','local.account.created']);
      expect(events.map((e)=>e.sequence),[4,3,2,1]);
      expect(events.every((e)=>!e.legacy),isTrue);
      expect(events.every((e)=>e.associatedName=='Audit QA'),isTrue);
      await auth.verifyWorkspaceAudit(org);
    });
  });
  testWidgets('Keyset pagination and filter are independent of event timestamps', (tester) async {
    await _fixture((auth,db,org,member) async {
      await db.transaction(() async {
        for (var i=0;i<55;i++) {
          await _event(db,org,member,i.isEven?'local.account.created':'local.portable.prepared');
        }
      });
      final first = await auth.workspaceAccess(org);
      expect(first.events!.length,50);
      expect(first.auditHasOlder,isTrue);
      final second = await auth.workspaceAccess(org,auditBefore:first.events!.last.sequence);
      expect(second.events!.length,7);
      expect(second.auditHasOlder,isFalse);
      expect([...first.events!,...second.events!].map((e)=>e.sequence),List.generate(57,(i)=>57-i));
      expect((await auth.workspaceAccess(org,auditFilter:AuditFilter.backup)).events!.length,27);
      expect((await auth.workspaceAccess(org,auditFilter:AuditFilter.access)).events,isEmpty);
      await auth.verifyWorkspaceAudit(org);
    });
  });
  testWidgets('Audit scope and names require independent current permissions', (tester) async {
    await _fixture((auth,db,org,member) async {
      await expectLater(auth.verifyWorkspaceAudit(newId()),throwsA(isA<AuthDenied>()));
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='member.read'");
      expect((await auth.workspaceAccess(org)).events!.every((e)=>e.associatedName==null),isTrue);
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='audit.read'");
      expect((await auth.workspaceAccess(org)).events,isNull);
      await expectLater(auth.verifyWorkspaceAudit(org),throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Failed seal rolls back event and head', (tester) async {
    await _fixture((auth,db,org,member) async {
      await db.customStatement("CREATE TRIGGER qa_audit_fail BEFORE INSERT ON audit_chain BEGIN SELECT RAISE(ABORT,'QA'); END");
      await expectLater(_event(db,org,member,'local.account.created'),throwsA(anything));
      await db.customStatement('DROP TRIGGER qa_audit_fail');
      expect((await auth.workspaceAccess(org)).events!.length,2);
      await auth.verifyWorkspaceAudit(org);
    });
  });
  testWidgets('Manipulated event fails audit page and full verification', (tester) async {
    await _fixture((auth,db,org,member) async {
      await db.customStatement('DROP TRIGGER audit_events_no_update');
      await db.customStatement("UPDATE audit_events SET event_code='local.account.forged'");
      await expectLater(auth.verifyWorkspaceAudit(org),throwsA(isA<StateError>()));
      await expectLater(auth.workspaceAccess(org),throwsA(isA<StateError>()));
    });
  });
  testWidgets('Resource archival seals automatic assignment removal', (tester) async {
    await _fixture((auth,db,org,member) async {
      final producer=newId();
      await db.customStatement("INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at) VALUES(?,?,'QA','QA','x','x')",[producer,org]);
      await db.customStatement("INSERT INTO member_roles VALUES(?,?,'Viewer')",[org,member]);
      await db.customStatement("INSERT INTO resource_assignments VALUES(?,?,'Viewer','producer',?,?,NULL)",[org,member,producer,producer]);
      await db.customStatement('UPDATE producers SET is_deleted=1 WHERE id=?',[producer]);
      final event=(await auth.workspaceAccess(org,auditFilter:AuditFilter.access)).events!.single;
      expect(event.code,'local.resource.assignment_removed');
      expect(event.targetRole,'Viewer');
      expect(event.targetName,'Audit QA');
      await auth.verifyWorkspaceAudit(org);
    });
  });
  testWidgets('Replacing a security trigger with same name fails verification', (tester) async {
    await _fixture((auth,db,org,member) async {
      await db.customStatement('DROP TRIGGER audit_chain_no_update');
      await db.customStatement('CREATE TRIGGER audit_chain_no_update BEFORE UPDATE ON audit_chain BEGIN SELECT 1; END');
      await expectLater(auth.verifyWorkspaceAudit(org),throwsA(isA<StateError>()));
    });
  });
}
