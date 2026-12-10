import 'dart:io';

import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/identity_snapshots.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/auth/schema_v2.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Encrypted checkpoint and isolated recovery of a v2 account',
      (tester) async {
    final dir = await Directory.systemTemp.createTemp('agro-recovery-test-');
    final source = File('${dir.path}/source.db');
    final target = File('${dir.path}/restored.db');
    final key = randomProbeKey();
    const password = 'Synthetic recovery password 123';
    final user = newId(), org = newId(), member = newId(), event = newId();
    const date = '2026-12-04T12:00:00Z';
    LocalAuth? auth;
    try {
      final v1 = EncryptedProbeDatabase(source, key);
      try {
        await v1.customSelect('SELECT count(*) FROM organizations').getSingle();
      } finally {
        await v1.close();
      }
      final verifier = await Passwords.hash(password);
      final raw = sqlite.sqlite3.open(source.path);
      try {
        configureCipher(raw, key);
        raw.execute('PRAGMA foreign_keys=ON');
        raw.execute('BEGIN IMMEDIATE');
        for (final sql in schemaV2) {
          raw.execute(sql);
        }
        raw.execute("INSERT INTO users(id,display_name,login_name,identity_kind) VALUES(?,?,?,'local')", [user,'Recovery example','recovery_example']);
        raw.execute('INSERT INTO local_credentials VALUES(?,?,?)',[user,verifier,date]);
        raw.execute("INSERT INTO organizations VALUES(?,?,'local',?)",[org,'Recovered farm',date]);
        raw.execute("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,org,user]);
        raw.execute("INSERT INTO member_roles VALUES(?,?,'Owner')",[org,member]);
        raw.execute('INSERT INTO audit_events(id,organization_id,member_id,event_code,occurred_at) VALUES(?,?,?,?,?)',[event,org,member,'local.account.created',date]);
        raw.execute('PRAGMA user_version=2');
        raw.execute('COMMIT');
      } finally {
        raw.close();
      }
      expect(await IdentitySnapshots.verifyClosed(source,key),2);
      final snapshots = Directory('${dir.path}/snapshots');
      final backup = await IdentitySnapshots.checkpoint(source,snapshots,key);
      expect(await IdentitySnapshots.verifyClosed(backup,key),2);
      await expectLater(IdentitySnapshots.restoreToNewFile(backup,target,randomProbeKey()),throwsA(anything));
      expect(await target.exists(),isFalse);
      final plaintext = File('${dir.path}/plaintext.db');
      await plaintext.writeAsString('SQLite format 3\u0000 plaintext');
      await expectLater(IdentitySnapshots.restoreToNewFile(plaintext,target,key),throwsA(anything));
      final truncated = File('${dir.path}/truncated.db');
      await truncated.writeAsBytes([1,2,3]);
      await expectLater(IdentitySnapshots.restoreToNewFile(truncated,target,key),throwsA(anything));
      final journal = File('${backup.path}-journal');
      await journal.writeAsBytes([1,2,3]);
      await expectLater(IdentitySnapshots.restoreToNewFile(backup,target,key),throwsA(anything));
      await journal.delete();
      expect(await target.exists(),isFalse);
      await IdentitySnapshots.restoreToNewFile(backup,target,key);
      await expectLater(IdentitySnapshots.restoreToNewFile(backup,target,key),throwsA(anything));
      expect(await IdentitySnapshots.verifyClosed(source,key),2);
      expect(await IdentitySnapshots.verifyClosed(backup,key),2);
      final migrated = IdentityDatabase(target,key);
      auth = LocalAuth(migrated);
      await auth.login('recovery_example',password);
      final space = (await auth.workspaces()).single;
      expect(space.id,org);
      final details = await auth.workspaceAccess(org);
      expect(details.roles,{'Owner'});
      expect(details.members!.single.name,'Recovery example');
      expect(details.events!.map((event) => event.code),['local.account.credential_verified','local.account.created']);
      expect(details.events!.map((event) => event.legacy),[false,true]);
      await auth.verifyWorkspaceAudit(org);
      expect((await migrated.customSelect('PRAGMA user_version').getSingle()).data.values.single,5);
      await auth.close();
      auth = null;
      expect(await IdentitySnapshots.verifyClosed(target,key),5);
      expect(await IdentitySnapshots.verifyClosed(source,key),2);
      expect(await IdentitySnapshots.verifyClosed(backup,key),2);
      for (var i=0;i<4;i++) {
        await IdentitySnapshots.checkpoint(target,Directory('${dir.path}/rotating'),key);
      }
      expect(await Directory('${dir.path}/rotating').list().length,3);
    } finally {
      if (auth != null) await auth.close();
      await dir.delete(recursive:true);
    }
  });
}
