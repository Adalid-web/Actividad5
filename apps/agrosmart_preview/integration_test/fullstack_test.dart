// Integrated debug candidate only: encrypted database and native fixture keys.
import 'dart:io';
import 'package:agrosmart_preview/auth/agriculture_sql.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/identity_snapshots.dart';
import 'package:agrosmart_preview/auth/lab_credential_anchor.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/resource_access.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Credential change preserves encrypted agricultural data after reopening', (_) async {
    const old = 'Synthetic fullstack password 123!';
    const next = 'Synthetic fullstack password 456!';
    const user = 'qa_fullstack_owner';
    final dir = await Directory.systemTemp.createTemp('agro-fullstack-');
    final file = File('${dir.path}/identity.db');
    final key = randomProbeKey();
    var db = IdentityDatabase(file,key);
    LocalAuth? auth = LocalAuth(db);
    final ids = <String>[];
    try {
      final initial = auth!;
      await initial.register(username:user,displayName:'Synthetic',password:old,workspace:'QA Farm');
      await initial.login(user,old);
      ids.add(initial.session!.userId);
      final org = (await initial.workspaces()).single.id;
      final producer = await initial.farmWrite(org,FarmAction.producerCreate,['QA producer','QA community']);
      final plot = await initial.farmWrite(org,FarmAction.plotCreate,['QA plot','QA location',2.5],parent:producer.id);
      expect((await initial.browseFarm(org,ResourceKind.plot,query:'QA plot')).single.id,plot.id);
      await initial.changePassword(old,next);
      expect(initial.session,isNull);
      await initial.close(); auth=null;
      expect(await IdentitySnapshots.verifyClosed(file,key),7);
      db=IdentityDatabase(file,key);
      final reopened=LocalAuth(db); auth=reopened;
      await expectLater(reopened.login(user,old),throwsA(isA<AuthDenied>()));
      await reopened.login(user,next);
      expect((await reopened.browseFarm(org,ResourceKind.plot,query:'QA plot')).single.id,plot.id);
      await reopened.verifyWorkspaceAudit(org);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(),isEmpty);
      reopened.logout();
      await reopened.register(username:'qa_fullstack_other',displayName:'Other',password:old,workspace:'Other farm');
      await reopened.login('qa_fullstack_other',old);
      ids.add(reopened.session!.userId);
      await expectLater(reopened.browseFarm(org,ResourceKind.plot),throwsA(isA<AuthDenied>()));
    } finally {
      try { if(auth!=null) await auth.close(); }
      finally {
        for(final id in ids) { await LabCredentialAnchor.disposeFixture(id); }
        await dir.delete(recursive:true);
      }
    }
  });
}
