import 'dart:io';
import 'package:agrosmart_preview/auth/agriculture_sql.dart';
import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/auth/identity_snapshots.dart';
import 'package:agrosmart_preview/auth/portable_archive.dart';
import 'package:agrosmart_preview/auth/audit_integrity.dart';
import 'package:agrosmart_preview/auth/schema_v2.dart';
import 'package:agrosmart_preview/auth/schema_v3.dart';
import 'package:agrosmart_preview/auth/schema_v4.dart';
import 'package:agrosmart_preview/auth/schema_v5.dart';
import 'package:agrosmart_preview/phase1/schema_v1.dart';
import 'package:agrosmart_preview/phase1/encrypted_probe_database.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:agrosmart_preview/auth/resource_access.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const password='Synthetic agriculture password 123!';
const stamp='2026-12-07T12:00:00Z';
class Fixture {
  final IdentityDatabase db;
  final LocalAuth auth;
  final String org;
  Fixture(this.db,this.auth,this.org);
  Future<FarmRecord> producer() => auth.farmWrite(org,FarmAction.producerCreate,['QA producer','QA community']);
  Future<(FarmRecord,FarmRecord,FarmRecord,FarmRecord,FarmRecord)> farm() async {
    final p=await producer();
    final q=await auth.farmWrite(org,FarmAction.plotCreate,['QA plot','QA location',2.5],parent:p.id);
    final c=await auth.farmWrite(org,FarmAction.cropCreate,['Maize',null,'2026-12-01','2027-03-01'],parent:q.id);
    final a=await auth.farmWrite(org,FarmAction.activityCreate,['irrigation',null,stamp,null,null],parent:c.id);
    final i=await auth.farmWrite(org,FarmAction.inputCreate,['Seed','Seeds','kg']);
    return (p,q,c,a,i);
  }
  Future<int> count(String table) async => (await db.customSelect('SELECT count(*) AS n FROM $table').getSingle()).read<int>('n');
}
Future<void> fixture(Future<void> Function(Fixture) work) async {
  final dir=await Directory.systemTemp.createTemp('agro-farm-synthetic-');
  final db=IdentityDatabase(File('${dir.path}/identity.db'),randomProbeKey());
  final auth=LocalAuth(db);
  try {
    await auth.register(username:'qa_farm_owner',displayName:'QA',password:password,workspace:'Synthetic farm');
    await auth.login('qa_farm_owner',password);
    await work(Fixture(db,auth,(await auth.workspaces()).single.id));
  } finally { await auth.close(); await dir.delete(recursive:true); }
}
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Encrypted agricultural create and report; audit/outbox consistent', (_) async {
    await fixture((f) async {
      await f.farm();
      expect(await f.count('sync_outbox'),5);
      expect(await f.auth.farmCounts(f.org),{'producers':1,'plots':1,'crops':1,'activities':1,'harvests':0});
      expect((await f.auth.listResources(f.org,ResourceKind.producer)).single.label,'QA producer');
      await f.auth.verifyWorkspaceAudit(f.org);
      expect((await f.db.customSelect('PRAGMA foreign_key_check').get()),isEmpty);
    });
  });
  testWidgets('Revision conflict and archive parent protection', (_) async {
    await fixture((f) async {
      final (p,_,_,_,_)=await f.farm();
      expect((await f.auth.farmWrite(f.org,FarmAction.producerUpdate,['New','QA'],id:p.id,revision:p.revision)).revision,2);
      await expectLater(f.auth.farmWrite(f.org,FarmAction.producerUpdate,['Stale','QA'],id:p.id,revision:1),throwsA(isA<FarmConflict>()));
      await expectLater(f.auth.farmWrite(f.org,FarmAction.producerArchive,[],id:p.id,revision:2),throwsA(isA<FarmConflict>()));
      expect(await f.count('sync_outbox'),6);
    });
  });
  testWidgets('Inventory receive, consumption and insufficient stock atomicity', (_) async {
    await fixture((f) async {
      final (_,_,_,a,i)=await f.farm();
      await f.auth.farmStockMovement(f.org,i.id,FarmMovement.receive,5000);
      await expectLater(f.auth.farmConsume(f.org,a.id,i.id,6000),throwsA(anything));
      expect(await f.count('activity_inputs'),0);
      expect(await f.count('sync_outbox'),6);
      await f.auth.farmConsume(f.org,a.id,i.id,2000);
      expect((await f.auth.farmStock(f.org)).single.milli,3000);
      expect(await f.count('sync_outbox'),8);
      await f.auth.verifyWorkspaceAudit(f.org);
    });
  });
  testWidgets('One compensating reversal; no deletion or duplicate', (_) async {
    await fixture((f) async {
      final (_,_,_,_,i)=await f.farm();
      final movement=await f.auth.farmStockMovement(f.org,i.id,FarmMovement.receive,1000);
      await f.auth.farmReverse(f.org,movement,'Synthetic correction');
      expect((await f.auth.farmStock(f.org)).single.milli,0);
      await expectLater(f.auth.farmReverse(f.org,movement,'Duplicate'),throwsA(anything));
      expect(await f.count('inventory_movements'),2);
    });
  });
  testWidgets('No write after logout or without tenant permission', (_) async {
    await fixture((f) async {
      await expectLater(f.auth.farmWrite(newId(),FarmAction.producerCreate,['QA','QA']),throwsA(isA<AuthDenied>()));
      f.auth.logout();
      await expectLater(f.producer(),throwsA(isA<AuthDenied>()));
      expect(await f.count('producers'),0);
    });
  });
  testWidgets('Worker requires explicit plot; viewer cannot mutate', (_) async {
    await fixture((f) async {
      final (_,q,c,_,_)=await f.farm();
      f.auth.logout();
      await f.auth.register(username:'qa_worker',displayName:'Worker',password:password,workspace:'Other');
      await f.auth.login('qa_worker',password);
      final u=f.auth.session!.userId,m=newId();
      await f.db.customStatement("INSERT INTO organization_members VALUES(?,?,?,'active')",[m,f.org,u]);
      await f.db.customStatement("INSERT INTO member_roles VALUES(?,?,'Worker')",[f.org,m]);
      await expectLater(f.auth.farmWrite(f.org,FarmAction.activityCreate,['irrigation',null,stamp,null,null],parent:c.id),throwsA(isA<AuthDenied>()));
      await f.db.customStatement("INSERT INTO resource_assignments(organization_id,member_id,role_code,scope_kind,resource_id,producer_id,plot_id) VALUES(?,?,?,'plot',?,NULL,?)",[f.org,m,'Worker',q.id,q.id]);
      await f.auth.farmWrite(f.org,FarmAction.activityCreate,['irrigation',null,stamp,null,null],parent:c.id);
      await expectLater(f.auth.farmCounts(f.org),throwsA(isA<AuthDenied>()));
      await f.db.customStatement("UPDATE organization_members SET status='revoked' WHERE id=?",[m]);
      await expectLater(f.auth.farmWrite(f.org,FarmAction.activityCreate,['irrigation',null,stamp,null,null],parent:c.id),throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Invalid values are rejected before database write', (_) async {
    await fixture((f) async {
      final p=await f.producer();
      await expectLater(f.auth.farmWrite(f.org,FarmAction.plotCreate,['QA','QA',double.infinity],parent:p.id),throwsA(isA<AuthDenied>()));
      final q=await f.auth.farmWrite(f.org,FarmAction.plotCreate,['QA','QA',1],parent:p.id);
      await expectLater(f.auth.farmWrite(f.org,FarmAction.cropCreate,['QA',null,'2026-02-31',null],parent:q.id),throwsA(isA<AuthDenied>()));
      expect(await f.count('crop_batches'),0);
    });
  });
  testWidgets('Harvest activity and crop state transition', (_) async {
    await fixture((f) async {
      final (_,_,c,_,_)=await f.farm();
      await f.auth.farmWrite(f.org,FarmAction.cropActivate,[],id:c.id,revision:1);
      await expectLater(f.auth.farmWrite(f.org,FarmAction.cropHarvest,[],id:c.id,revision:2),throwsA(isA<FarmConflict>()));
      final a=await f.auth.farmWrite(f.org,FarmAction.activityCreate,['harvest',null,stamp,125500,'kg'],parent:c.id);
      await f.auth.farmWrite(f.org,FarmAction.cropHarvest,[],id:c.id,revision:2);
      expect((await f.auth.farmCounts(f.org))['harvests'],1);
      expect(await f.auth.farmHarvestTotals(f.org),{'kg':125500});
      await expectLater(f.auth.farmWrite(f.org,FarmAction.activityArchive,[],id:a.id,revision:1),throwsA(isA<FarmConflict>()));
    });
  });
  testWidgets('Encrypted non-destructive v5 to v6 migration and checkpoint', (_) async {
    final dir=await Directory.systemTemp.createTemp('agro-harvest-migration-');
    final file=File('${dir.path}/identity.db'), key=randomProbeKey();
    final user=newId(),org=newId(),member=newId(),p=newId(),q=newId(),c=newId(),a=newId();
    IdentityDatabase? db;
    try {
      final verifier=await Passwords.hash(password);
      final raw=sqlite.sqlite3.open(file.path);
      try {
        configureCipher(raw,key);registerAuditMac(raw,key);
        raw.execute('PRAGMA foreign_keys=ON');raw.execute('BEGIN IMMEDIATE');
        for(final sql in [...schemaV1,...schemaV2,...schemaV3,...schemaV4,...schemaV5]) {raw.execute(sql);}
        raw.execute("INSERT INTO organizations VALUES(?,?,'local',?)",[org,'Synthetic',stamp]);
        raw.execute("INSERT INTO users(id,display_name,login_name,identity_kind) VALUES(?,?,?,'local')",[user,'QA','qa_old_farm']);
        raw.execute('INSERT INTO local_credentials VALUES(?,?,?)',[user,verifier,stamp]);
        raw.execute("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,org,user]);
        raw.execute("INSERT INTO member_roles VALUES(?,?,'Owner')",[org,member]);
        raw.execute('INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at) VALUES(?,?,?,?,?,?)',[p,org,'QA','QA',stamp,stamp]);
        raw.execute('INSERT INTO plots(id,organization_id,producer_id,name,location,area_hectares,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)',[q,org,p,'QA','QA',2,stamp,stamp]);
        raw.execute("INSERT INTO crop_batches(id,organization_id,plot_id,crop_name,planting_date,status,created_at,updated_at) VALUES(?,?,?,?,?,'active',?,?)",[c,org,q,'QA','2026-12-01',stamp,stamp]);
        raw.execute("INSERT INTO agricultural_activities(id,organization_id,crop_batch_id,activity_type,performed_at,created_at,updated_at) VALUES(?,?,?,'harvest',?,?,?)",[a,org,c,stamp,stamp,stamp]);
        raw.execute('PRAGMA user_version=5');raw.execute('COMMIT');
      } finally {raw.close();}
      expect(await IdentitySnapshots.verifyClosed(file,key),5);
      final backup=await IdentitySnapshots.checkpoint(file,Directory('${dir.path}/before'),key);
      final migrated=IdentityDatabase(file,key);db=migrated;
      expect((await migrated.customSelect('PRAGMA user_version').getSingle()).data.values.single,6);
      final legacy=await migrated.customSelect('SELECT harvest_quantity_milli,harvest_unit FROM agricultural_activities').getSingle();
      expect(legacy.data.values.toList(),[null,null]);
      final auth=LocalAuth(migrated);await auth.login('qa_old_farm',password);
      expect(await auth.farmHarvestTotals(org),isEmpty);
      await auth.farmWrite(org,FarmAction.activityUpdate,['harvest',null,stamp,1500,'kg'],id:a,revision:1);
      expect(await auth.farmHarvestTotals(org),{'kg':1500});await auth.close();db=null;
      expect(await IdentitySnapshots.verifyClosed(file,key),6);expect(await IdentitySnapshots.verifyClosed(backup,key),5);
    } finally {if(db!=null)await db.close();await dir.delete(recursive:true);}
  });
  testWidgets('Encrypted portable v2 preserves harvest; v1 remains readable', (_) async {
    await fixture((f) async {
      const phrase='Synthetic separate archive phrase 2026!';
      final (_,_,c,_,_)=await f.farm();
      await f.auth.farmWrite(f.org,FarmAction.activityCreate,['harvest',null,stamp,125500,'kg'],parent:c.id);
      final bytes=await f.auth.createPortableArchive(f.org,password,phrase);
      final data=await PortableArchive.open(bytes,phrase);
      expect(data['version'],2);
      final activities=(data['tables'] as Map)['agricultural_activities'] as List;
      final harvest=activities.firstWhere((r)=>r['activity_type']=='harvest') as Map;
      expect(harvest['harvest_quantity_milli'],125500);expect(harvest['harvest_unit'],'kg');
      final v1=<String,Object?>{'version':1,'organization':'Legacy QA','created':stamp,'tables':<String,Object?>{for(final k in portableColumnsV1.keys)k:<Map<String,Object?>>[]}};
      final old=await PortableArchive.seal(v1,phrase);expect((await PortableArchive.open(old,phrase))['version'],1);
      expect(f.auth.session,isNull);
    });
  });

  testWidgets('Scoped report and calendar exclude other assigned plots', (_) async {
    await fixture((f) async {
      final (_,q,c,_,_)=await f.farm();
      await f.farm();
      await f.auth.farmWrite(f.org,FarmAction.activityCreate,['harvest',null,stamp,1500,'kg'],parent:c.id);
      final member=newId(),user=newId();
      final verifier=await Passwords.hash(password);
      await f.db.customStatement("INSERT INTO users(id,display_name,login_name,identity_kind) VALUES(?,?,?,'local')",[user,'QA Viewer','qa_scoped_viewer']);
      await f.db.customStatement('INSERT INTO local_credentials VALUES(?,?,?)',[user,verifier,stamp]);
      await f.db.customStatement("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,f.org,user]);
      await f.db.customStatement("INSERT INTO member_roles VALUES(?,?,'Viewer')",[f.org,member]);
      await f.auth.setResourceAssignment(organizationId:f.org,memberId:member,role:ResourceAssignmentRole.viewer,scope:ResourceKind.plot,resourceId:q.id,grant:true,password:password);
      f.auth.logout();await f.auth.login('qa_scoped_viewer',password);
      expect(await f.auth.scopedFarmCounts(f.org),{'plot':1,'cropBatch':1,'activity':2});
      expect(await f.auth.scopedHarvestTotals(f.org),{'kg':1500});
      final calendar=await f.auth.farmCalendarPage(f.org);expect(calendar.single.id,c.id);
      expect(await f.auth.farmCalendarPage(f.org,after:calendar.single),isEmpty);
      expect(await f.auth.farmMovementPage(f.org),isEmpty);
    });
  });
  testWidgets('Inventory read models and movement history retain immutable rows', (_) async {
    await fixture((f) async {
      final (_,_,_,a,i)=await f.farm();
      final receive=await f.auth.farmStockMovement(f.org,i.id,FarmMovement.receive,5000);
      final consume=await f.auth.farmConsume(f.org,a.id,i.id,2000);
      await f.auth.farmReverse(f.org,consume,'Synthetic correction');
      final history=await f.auth.farmMovementPage(f.org);
      expect(history.map((r)=>r.kind).toSet(),{'receive','consume','reverseIn'});
      expect(history.firstWhere((r)=>r.id==receive).milli,5000);
      expect((await f.auth.farmStock(f.org)).single.milli,5000);
      expect(await f.auth.farmMovementPage(f.org,after:history.last.id),isEmpty);
      f.auth.logout();await expectLater(f.auth.farmMovementPage(f.org),throwsA(isA<AuthDenied>()));
    });
  });

}
