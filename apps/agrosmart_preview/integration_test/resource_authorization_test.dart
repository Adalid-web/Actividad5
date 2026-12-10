import 'dart:io';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/identity_snapshots.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/auth/resource_access.dart';
import 'package:agrosmart_preview/auth/schema_v2.dart';
import 'package:agrosmart_preview/auth/schema_v3.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

const _password = 'Synthetic resource password 123!';
class _Fixture {
  final IdentityDatabase db;
  final LocalAuth auth;
  final String org, other, member, user, producer, otherProducer, plot, crop, activity, input, activityInput, movement;
  const _Fixture(this.db, this.auth, this.org, this.other, this.member, this.user,
      this.producer, this.otherProducer, this.plot, this.crop, this.activity,
      this.input, this.activityInput, this.movement);
  Future<void> owner() async {
    auth.logout();
    await auth.login('qa_scope_owner', _password);
  }
  Future<void> viewer() async {
    auth.logout();
    await auth.login('qa_scope_viewer', _password);
  }
  Future<void> assign(ResourceKind scope, String id, {bool grant = true,
      ResourceAssignmentRole role = ResourceAssignmentRole.viewer,
      String password = _password}) => auth.setResourceAssignment(
        organizationId: org, memberId: member, role: role, scope: scope,
        resourceId: id, grant: grant, password: password);
}
Future<void> _fixture(Future<void> Function(_Fixture) body) async {
  final dir = await Directory.systemTemp.createTemp('agro-resource-qa-');
  final db = IdentityDatabase(File('${dir.path}/identity.db'), randomProbeKey());
  final auth = LocalAuth(db);
  try {
    await auth.register(username:'qa_scope_owner',displayName:'QA Owner',password:_password,workspace:'Farm A');
    await auth.register(username:'qa_scope_viewer',displayName:'QA Viewer',password:_password,workspace:'Farm B');
    await auth.login('qa_scope_owner',_password);
    final org = (await auth.workspaces()).single.id;
    auth.logout();
    await auth.login('qa_scope_viewer',_password);
    final user = auth.session!.userId;
    final other = (await auth.workspaces()).single.id;
    final member = newId();
    // Only fixture provisioning bypasses the repository; no role assignment UI.
    await db.customStatement("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,org,user]);
    await db.customStatement("INSERT INTO member_roles VALUES(?,?,'Viewer')",[org,member]);
    final producer = newId(), otherProducer = newId(), plot = newId(), crop = newId(), activity = newId(), input = newId(), activityInput = newId(), movement = newId();
    for (final pair in [(org,producer),(other,otherProducer)]) {
      await db.customStatement('INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at) VALUES(?,?,?,?,?,?)',[pair.$2,pair.$1,'QA producer','Community','x','x']);
    }
    await db.customStatement('INSERT INTO plots(id,organization_id,producer_id,name,location,area_hectares,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)',[plot,org,producer,'QA plot','Location',2,'x','x']);
    await db.customStatement("INSERT INTO crop_batches(id,organization_id,plot_id,crop_name,planting_date,status,created_at,updated_at) VALUES(?,?,?,?,?,'active','x','x')",[crop,org,plot,'Maize','2026-12-05']);
    await db.customStatement("INSERT INTO agricultural_activities(id,organization_id,crop_batch_id,activity_type,performed_at,created_at,updated_at) VALUES(?,?,?,'irrigation','x','x','x')",[activity,org,crop]);
    await db.customStatement("INSERT INTO agricultural_inputs(id,organization_id,name,category,unit_of_measure,created_at,updated_at) VALUES(?,?,?,'qa','kg','x','x')",[input,org,'QA input']);
    await db.customStatement("INSERT INTO activity_inputs(id,organization_id,activity_id,input_id,quantity_milli,unit_of_measure,created_at,updated_at) VALUES(?,?,?,?,1000,'kg','x','x')",[activityInput,org,activity,input]);
    await db.customStatement("INSERT INTO inventory_movements(id,organization_id,input_id,member_id,kind,quantity_milli,unit_of_measure,performed_at,operation_id) VALUES(?,?,?,?,'receive',2000,'kg','x',?)",[movement,org,input,member,newId()]);
    final fixture = _Fixture(db,auth,org,other,member,user,producer,otherProducer,plot,crop,activity,input,activityInput,movement);
    await fixture.owner();
    await body(fixture);
  } finally {
    await auth.close();
    await dir.delete(recursive:true);
  }
}
Future<void> _denied<T>(Future<T> call) => expectLater(call, throwsA(isA<AuthDenied>()));
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Encrypted v3 migration preserves identity and denies implicit scope', (tester) async {
    final dir = await Directory.systemTemp.createTemp('agro-v4-migration-');
    final file = File('${dir.path}/v3.db');
    final key = randomProbeKey();
    final user = newId(), org = newId(), member = newId();
    IdentityDatabase? migrated;
    try {
      final v1 = EncryptedProbeDatabase(file,key);
      try { await v1.customSelect('SELECT count(*) FROM organizations').getSingle(); }
      finally { await v1.close(); }
      final verifier = await Passwords.hash(_password);
      final raw = sqlite.sqlite3.open(file.path);
      try {
        configureCipher(raw,key);
        raw.execute('PRAGMA foreign_keys=ON');
        raw.execute('BEGIN IMMEDIATE');
        for (final sql in [...schemaV2,...schemaV3]) { raw.execute(sql); }
        raw.execute("INSERT INTO users VALUES(?,?,?,'local',0)",[user,'Migrated user','qa_migrate']);
        raw.execute('INSERT INTO local_credentials VALUES(?,?,?)',[user,verifier,'x']);
        raw.execute("INSERT INTO organizations VALUES(?,?,'local','x')",[org,'Migrated farm']);
        raw.execute("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,org,user]);
        raw.execute("INSERT INTO member_roles VALUES(?,?,'Viewer')",[org,member]);
        raw.execute('PRAGMA user_version=3'); raw.execute('COMMIT');
      } finally { raw.close(); }
      expect(await IdentitySnapshots.verifyClosed(file,key),3);
      final backup = await IdentitySnapshots.checkpoint(file,Directory('${dir.path}/before_v4'),key);
      expect(await IdentitySnapshots.verifyClosed(backup,key),3);
      final db = IdentityDatabase(file,key);
      migrated = db;
      final auth = LocalAuth(db);
      expect((await db.customSelect('PRAGMA user_version').getSingle()).data.values.single,5);
      await auth.login('qa_migrate',_password);
      expect((await auth.workspaces()).single.id,org);
      expect(await auth.listResources(org,ResourceKind.plot),isEmpty);
      expect((await db.customSelect('SELECT count(*) AS n FROM resource_assignments').getSingle()).read<int>('n'),0);
      auth.logout();
      await db.close(); migrated = null;
      expect(await IdentitySnapshots.verifyClosed(file,key),5);
      expect(await IdentitySnapshots.verifyClosed(backup,key),3);
    } finally {
      if (migrated != null) { await migrated.close(); }
      await dir.delete(recursive:true);
    }
  });
  testWidgets('Owner can read all seven kinds but not another tenant', (tester) async {
    await _fixture((f) async {
      for (final pair in [(ResourceKind.producer,f.producer),(ResourceKind.plot,f.plot),(ResourceKind.cropBatch,f.crop),(ResourceKind.activity,f.activity),(ResourceKind.input,f.input),(ResourceKind.activityInput,f.activityInput),(ResourceKind.inventoryMovement,f.movement)]) {
        final page = await f.auth.listResources(f.org,pair.$1);
        expect(page.single.id,pair.$2);
        expect(() => page.clear(),throwsUnsupportedError);
        expect((await f.auth.resourceDetails(f.org,pair.$1,pair.$2)).id,pair.$2);
      }
      await _denied(f.auth.listResources(f.other,ResourceKind.producer));
      await _denied(f.auth.resourceDetails(f.org,ResourceKind.producer,f.otherProducer));
      await _denied(f.auth.resourceDetails(f.org,ResourceKind.producer,"' OR 1=1 --"));
      await _denied(f.auth.listResources(f.org,ResourceKind.plot,afterId:'bad'));
    });
  });
  testWidgets('Viewer receives explicit scopes and no inventory or unrelated producer', (tester) async {
    await _fixture((f) async {
      await f.assign(ResourceKind.plot,f.plot);
      expect(f.auth.session,isNull);
      await f.viewer();
      for (final pair in [(ResourceKind.plot,f.plot),(ResourceKind.cropBatch,f.crop),(ResourceKind.activity,f.activity),(ResourceKind.activityInput,f.activityInput)]) {
        expect((await f.auth.listResources(f.org,pair.$1)).single.id,pair.$2);
      }
      expect(await f.auth.listResources(f.org,ResourceKind.producer),isEmpty);
      await _denied(f.auth.listResources(f.org,ResourceKind.input));
      await _denied(f.auth.resourceDetails(f.org,ResourceKind.inventoryMovement,f.movement));
      await f.owner(); await f.assign(ResourceKind.producer,f.producer);
      await f.viewer();
      expect((await f.auth.resourceDetails(f.org,ResourceKind.producer,f.producer)).id,f.producer);
    });
  });
  testWidgets('Revocation is audited and removes access', (tester) async {
    await _fixture((f) async {
      await f.assign(ResourceKind.plot,f.plot);
      await f.owner(); await f.assign(ResourceKind.plot,f.plot,grant:false);
      final events = await f.db.customSelect('SELECT a.event_code,s.target_member_id,s.role_code FROM audit_events a JOIN resource_assignment_audit s ON s.event_id=a.id ORDER BY a.event_code').get();
      expect(events.map((e) => e.read<String>('event_code')).toSet(),{'local.resource.assignment_granted','local.resource.assignment_revoked','local.resource.assignment_removed'});
      expect(events.every((e) => e.read<String>('target_member_id') == f.member && e.read<String>('role_code') == 'Viewer'),isTrue);
      await f.viewer(); await _denied(f.auth.resourceDetails(f.org,ResourceKind.plot,f.plot));
      expect(await f.auth.listResources(f.org,ResourceKind.cropBatch),isEmpty);
    });
  });
  testWidgets('Restricted actor and incorrect password cannot grant scopes', (tester) async {
    await _fixture((f) async {
      await _denied(f.assign(ResourceKind.plot,f.plot,password:'Wrong password 123!'));
      expect(f.auth.session,isNull);
      await f.viewer(); await _denied(f.assign(ResourceKind.plot,f.plot));
      expect(f.auth.session,isNull);
      expect((await f.db.customSelect('SELECT count(*) AS n FROM resource_assignments').getSingle()).read<int>('n'),0);
    });
  });
  testWidgets('Same-role scope and permission remain coupled', (tester) async {
    await _fixture((f) async {
      await f.db.customStatement("INSERT INTO member_roles VALUES(?,?,'Worker')",[f.org,f.member]);
      await f.assign(ResourceKind.plot,f.plot,role:ResourceAssignmentRole.worker);
      await f.db.customStatement("DELETE FROM role_permissions WHERE role_code='Worker' AND permission_code='crop.read'");
      await f.viewer();
      expect((await f.auth.listResources(f.org,ResourceKind.plot)).single.id,f.plot);
      expect(await f.auth.listResources(f.org,ResourceKind.cropBatch),isEmpty);
      await _denied(f.auth.resourceDetails(f.org,ResourceKind.cropBatch,f.crop));
    });
  });
  testWidgets('Revoked membership and archived parent cannot resurrect assignments', (tester) async {
    await _fixture((f) async {
      await f.assign(ResourceKind.plot,f.plot);
      await f.viewer();
      await f.db.customStatement("UPDATE organization_members SET status='revoked' WHERE id=?",[f.member]);
      await _denied(f.auth.listResources(f.org,ResourceKind.plot));
      await f.db.customStatement("UPDATE organization_members SET status='active' WHERE id=?",[f.member]);
      expect(await f.auth.listResources(f.org,ResourceKind.plot),isEmpty);
      await f.owner(); await f.assign(ResourceKind.plot,f.plot);
      await f.viewer();
      await f.db.customStatement('UPDATE producers SET is_deleted=1 WHERE id=?',[f.producer]);
      await _denied(f.auth.resourceDetails(f.org,ResourceKind.activity,f.activity));
      await f.db.customStatement('UPDATE producers SET is_deleted=0 WHERE id=?',[f.producer]);
      expect(await f.auth.listResources(f.org,ResourceKind.plot),isEmpty);
    });
  });
  testWidgets('Audit failure rolls back grant and closes actor session', (tester) async {
    await _fixture((f) async {
      await f.db.customStatement("CREATE TRIGGER qa_assignment_audit_failure BEFORE INSERT ON resource_assignment_audit BEGIN SELECT RAISE(ABORT,'QA failure'); END");
      await expectLater(f.assign(ResourceKind.plot,f.plot),throwsA(anything));
      expect(f.auth.session,isNull);
      expect((await f.db.customSelect('SELECT count(*) AS n FROM resource_assignments').getSingle()).read<int>('n'),0);
      expect((await f.db.customSelect("SELECT count(*) AS n FROM audit_events WHERE event_code='local.resource.assignment_granted'").getSingle()).read<int>('n'),0);
    });
  });
  testWidgets('Pagination and current credential revalidation', (tester) async {
    await _fixture((f) async {
      for (var i=0;i<52;i++) {
        await f.db.customStatement('INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at) VALUES(?,?,?,?,?,?)',[newId(),f.org,'QA','QA','x','x']);
      }
      final first = await f.auth.listResources(f.org,ResourceKind.producer);
      final second = await f.auth.listResources(f.org,ResourceKind.producer,afterId:first.last.id);
      expect(first.length,50); expect(second.length,3);
      expect({...first.map((x) => x.id),...second.map((x) => x.id)}.length,53);
      await f.viewer();
      await f.db.customStatement('UPDATE local_credentials SET password_verifier=? WHERE user_id=?',[await Passwords.hash('Replacement synthetic password 456!'),f.user]);
      await _denied(f.auth.listResources(f.org,ResourceKind.plot));
      expect(f.auth.session,isNull);
    });
  });

  testWidgets('Owner provisions new local member, scoped reads and grant status', (tester) async {
    await _fixture((f) async {
      const newPassword = 'New member synthetic pass 456!';
      await f.auth.createManagedMember(org:f.org,username:'qa_new_member',displayName:'New QA member',
          memberPassword:newPassword,role:ManagedRole.technician,ownerPassword:_password);
      expect(f.auth.session,isNull);
      await f.owner();
      final row = (await f.auth.listManagedMembers(f.org)).singleWhere((m) => m.name == 'New QA member');
      expect(row.role,'AgriculturalTechnician');
      final before = await f.auth.listAssignmentStates(f.org,row.id,ResourceAssignmentRole.technician,ResourceKind.plot);
      expect(before.single.assigned,isFalse);
      await f.auth.setResourceAssignment(organizationId:f.org,memberId:row.id,role:ResourceAssignmentRole.technician,
          scope:ResourceKind.plot,resourceId:f.plot,grant:true,password:_password);
      await f.owner();
      expect((await f.auth.listAssignmentStates(f.org,row.id,ResourceAssignmentRole.technician,ResourceKind.plot)).single.assigned,isTrue);
      f.auth.logout(); await f.auth.login('qa_new_member',newPassword);
      expect((await f.auth.workspaces()).single.id,f.org);
      expect((await f.auth.listResources(f.org,ResourceKind.plot)).single.id,f.plot);
      expect(await f.auth.listResources(f.org,ResourceKind.producer),isEmpty);
      await _denied(f.auth.listManagedMembers(f.org));
    });
  });
  testWidgets('Replacing roles and reactivation never restore old scopes', (tester) async {
    await _fixture((f) async {
      await f.assign(ResourceKind.plot,f.plot); await f.owner();
      await f.auth.changeManagedMember(org:f.org,memberId:f.member,role:ManagedRole.worker,password:_password);
      await f.viewer(); expect(await f.auth.listResources(f.org,ResourceKind.plot),isEmpty);
      await f.owner(); await f.assign(ResourceKind.plot,f.plot,role:ResourceAssignmentRole.worker);
      await f.owner(); await f.auth.changeManagedMember(org:f.org,memberId:f.member,role:null,password:_password);
      await f.viewer(); await _denied(f.auth.listResources(f.org,ResourceKind.plot));
      await f.owner();
      expect((await f.auth.listManagedMembers(f.org)).single.active,isFalse);
      await f.auth.changeManagedMember(org:f.org,memberId:f.member,role:ManagedRole.viewer,password:_password);
      await f.viewer(); expect(await f.auth.listResources(f.org,ResourceKind.plot),isEmpty);
      expect((await f.db.customSelect("SELECT count(*) AS n FROM audit_events WHERE event_code IN ('local.member.role_changed','local.member.revoked','local.member.reactivated')").getSingle()).read<int>('n'),3);
    });
  });
  testWidgets('Management denies foreign targets, ownership and non-owner actors', (tester) async {
    await _fixture((f) async {
      await _denied(f.auth.listManagedMembers(f.other));
      final own = (await f.db.customSelect("SELECT organization_id,member_id FROM member_roles WHERE role_code='Owner'").get()).singleWhere((r) => r.read<String>('organization_id') == f.org).read<String>('member_id');
      await _denied(f.auth.changeManagedMember(org:f.org,memberId:own,role:ManagedRole.viewer,password:_password));
      expect(f.auth.session,isNull);
      await f.owner();
      await _denied(f.auth.changeManagedMember(org:f.other,memberId:f.member,role:null,password:_password));
      await f.viewer();
      await _denied(f.auth.listManagedMembers(f.org));
      await _denied(f.auth.changeManagedMember(org:f.org,memberId:f.member,role:ManagedRole.administrator,password:_password));
      await f.owner();
      expect((await f.auth.listManagedMembers(f.org)).single.role,'Viewer');
    });
  });
  testWidgets('Wrong password and duplicate login cannot provision a member', (tester) async {
    await _fixture((f) async {
      Future<void> create(String username,String pass) => f.auth.createManagedMember(org:f.org,
          username:username,displayName:'New QA member',memberPassword:'New member synthetic pass 456!',
          role:ManagedRole.administrator,ownerPassword:pass);
      await _denied(create('qa_new_member','Wrong synthetic password!'));
      await f.owner(); await _denied(create('qa_scope_viewer',_password));
      await f.owner(); expect((await f.auth.listManagedMembers(f.org)).length,1);
      expect((await f.db.customSelect('SELECT count(*) AS n FROM users').getSingle()).read<int>('n'),2);
    });
  });
  testWidgets('Membership audit failure rolls back provisioning and role replacement', (tester) async {
    await _fixture((f) async {
      await f.assign(ResourceKind.plot,f.plot); await f.owner();
      await f.db.customStatement("CREATE TRIGGER qa_member_audit_failure BEFORE INSERT ON audit_events WHEN NEW.event_code LIKE 'local.member.%' BEGIN SELECT RAISE(ABORT,'QA failure'); END");
      await expectLater(f.auth.createManagedMember(org:f.org,username:'qa_new_member',displayName:'New QA member',
          memberPassword:'New member synthetic pass 456!',role:ManagedRole.worker,ownerPassword:_password),throwsA(anything));
      expect(f.auth.session,isNull);
      await f.owner();
      await expectLater(f.auth.changeManagedMember(org:f.org,memberId:f.member,role:ManagedRole.worker,password:_password),throwsA(anything));
      expect(f.auth.session,isNull);
      await f.viewer(); expect((await f.auth.listResources(f.org,ResourceKind.plot)).single.id,f.plot);
      expect((await f.db.customSelect('SELECT count(*) AS n FROM users').getSingle()).read<int>('n'),2);
    });
  });
  testWidgets('Owner grants cannot be borrowed from Administrator role', (tester) async {
    await _fixture((f) async {
      final own = (await f.db.customSelect("SELECT organization_id,member_id FROM member_roles WHERE role_code='Owner'").get()).singleWhere((r) => r.read<String>('organization_id') == f.org).read<String>('member_id');
      await f.db.customStatement('INSERT INTO member_roles VALUES(?,?,?)',[f.org,own,'Administrator']);
      await f.db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='member.invite'");
      await f.db.customStatement("INSERT INTO role_permissions VALUES('Administrator','member.invite')");
      expect((await f.auth.workspaceAccess(f.org)).canCreateMember,isFalse);
      await _denied(f.auth.createManagedMember(org:f.org,username:'qa_new_member',displayName:'New QA member',
          memberPassword:'New member synthetic pass 456!',role:ManagedRole.viewer,ownerPassword:_password));
    });
  });
}
