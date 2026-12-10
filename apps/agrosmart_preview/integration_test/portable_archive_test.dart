import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agrosmart_preview/auth/identity_database.dart';
import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/auth/portable_archive.dart';
import 'package:agrosmart_preview/phase1/probe_key_store.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _phrase = 'Synthetic portable QA phrase 2026!';
const _password = 'Synthetic local QA password 2026!';
const _vector = 'QUdST1BCAQAAAQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobezVup7/PepXOid/9T1w/35OUY82ckRsjy8OTY9oUPD8IfHarbN825zSmObkA9I09nO8kH/7pna/Dws9g5XlPhRLVSQFbtcqpHduZAkoeYvYeQVRjeatSotb+bFOdbqY4+IkvYy9rOooSS3kn08OEZJQ13Tn17GyP0cEmJ1FALEef6GOaErBhetC3QeJ3kieag70pDsmpHV9eWK5qPyH2iT4A6NvrO82OUsRQMGjZUp6f/Duag514czO50BlQb/lxGj4KxbLStIYF1tVK6lRd6vj6EibDAxcppiVYz5y6wsr2/sbYtO44Jd3pEj0orLokK7BEPphA6yv5';
Map<String,Object?> _empty() => {'version':1,'organization':'Synthetic QA','created':'2026-12-05T00:00:00Z','tables':<String,Object?>{for(final key in portableColumns.keys) key:<Map<String,Object?>>[]}};
Map<String,dynamic> _tables(Map<String,Object?> data) => data['tables'] as Map<String,dynamic>;
Future<void> _fixture(Future<void> Function(IdentityDatabase,LocalAuth,String,String) body) async {
  final dir=await Directory.systemTemp.createTemp('agro-portable-qa-');
  final db=IdentityDatabase(File('${dir.path}/identity.db'),randomProbeKey());
  final auth=LocalAuth(db);
  try {
    await auth.register(username:'qa_portable_owner',displayName:'QA owner',password:_password,workspace:'QA archive farm');
    await auth.register(username:'qa_portable_other',displayName:'QA other',password:_password,workspace:'Other farm');
    await auth.login('qa_portable_other',_password);
    final other=(await auth.workspaces()).single.id;
    final otherUser=auth.session!.userId;
    auth.logout();
    await auth.login('qa_portable_owner',_password);
    final org=(await auth.workspaces()).single.id;
    final member=newId();
    await db.customStatement("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,org,otherUser]);
    await db.customStatement("INSERT INTO member_roles VALUES(?,?,'Administrator')",[org,member]);
    final producer=newId(),plot=newId(),crop=newId(),activity=newId(),input=newId(),ai=newId();
    await db.customStatement('INSERT INTO producers(id,organization_id,full_name,phone,community,created_at,updated_at,is_deleted) VALUES(?,?,?,?,?,?,?,1)',[producer,org,'Historical QA producer','PRIVATE PHONE','QA community','x','x']);
    await db.customStatement('INSERT INTO producers(id,organization_id,full_name,community,created_at,updated_at) VALUES(?,?,?,?,?,?)',[newId(),other,'Foreign QA producer','Other','x','x']);
    await db.customStatement('INSERT INTO plots(id,organization_id,producer_id,name,location,area_hectares,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)',[plot,org,producer,'QA plot','QA location',2.5,'x','x']);
    await db.customStatement("INSERT INTO crop_batches(id,organization_id,plot_id,crop_name,planting_date,status,created_at,updated_at) VALUES(?,?,?,?,?,'active','x','x')",[crop,org,plot,'Maize','2026-12-05']);
    await db.customStatement("INSERT INTO agricultural_activities(id,organization_id,crop_batch_id,activity_type,performed_at,created_at,updated_at) VALUES(?,?,?,'irrigation','x','x','x')",[activity,org,crop]);
    await db.customStatement("INSERT INTO agricultural_inputs(id,organization_id,name,category,unit_of_measure,created_at,updated_at) VALUES(?,?,?,?,'kg','x','x')",[input,org,'QA input','QA']);
    await db.customStatement("INSERT INTO activity_inputs(id,organization_id,activity_id,input_id,quantity_milli,unit_of_measure,created_at,updated_at) VALUES(?,?,?,?,1000,'kg','x','x')",[ai,org,activity,input]);
    await db.customStatement("INSERT INTO inventory_movements(id,organization_id,input_id,member_id,kind,quantity_milli,unit_of_measure,performed_at,operation_id) VALUES(?,?,?,?,'receive',2000,'kg','x',?)",[newId(),org,input,member,newId()]);
    await body(db,auth,org,other);
  } finally { await auth.close(); await dir.delete(recursive:true); }
}
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Independent Argon2id AES-GCM vector opens', (tester) async {
    final data=await PortableArchive.open(base64Decode(_vector),_phrase);
    expect(data['organization'],'Independent QA'); expect(_tables(data).length,7);
  });
  testWidgets('Randomized authenticated archives and roundtrip', (tester) async {
    final data=_empty();
    final a=await PortableArchive.seal(data,_phrase),b=await PortableArchive.seal(data,_phrase);
    expect(a,isNot(equals(b))); expect(PortableArchive.hasHeader(a),isTrue);
    expect(await PortableArchive.open(a,_phrase),data);
    expect(utf8.decode(a,allowMalformed:true),isNot(contains('Synthetic QA')));
  });
  testWidgets('Wrong phrase and changed authentication tag denied', (tester) async {
    final a=base64Decode(_vector);
    await expectLater(PortableArchive.open(a,'Wrong independent phrase 2026!'),throwsA(anything));
    a[a.length-1]^=1;
    await expectLater(PortableArchive.open(a,_phrase),throwsA(anything));
  });
  testWidgets('Header version truncation and oversize refused', (tester) async {
    final a=base64Decode(_vector); a[6]=2;
    expect(PortableArchive.hasHeader(a),isFalse);
    expect(PortableArchive.hasHeader(Uint8List(52)),isFalse);
    expect(PortableArchive.hasHeader(Uint8List(PortableArchive.maxFile+1)),isFalse);
    await expectLater(PortableArchive.open(a,_phrase),throwsA(anything));
  });
  testWidgets('Security fields and unknown schema denied', (tester) async {
    final data=_empty(); _tables(data)['users']=[];
    expect(()=>PortableArchive.validate(data),throwsFormatException);
    final other=_empty(); other['password_verifier']='forbidden';
    expect(()=>PortableArchive.validate(other),throwsFormatException);
  });
  testWidgets('Orphan rows, duplicates and row bounds denied', (tester) async {
    final data=_empty();
    _tables(data)['plots']=[{'id':newId(),'producer_id':newId(),'name':'plot','location':'loc','area_hectares':2,'created_at':'x','updated_at':'x','is_deleted':0}];
    expect(()=>PortableArchive.validate(data),throwsFormatException);
    final row={'id':newId(),'full_name':'Name','community':'QA','created_at':'x','updated_at':'x','is_deleted':0};
    _tables(data)['plots']=[]; _tables(data)['producers']=[row,row];
    expect(()=>PortableArchive.validate(data),throwsFormatException);
    _tables(data)['producers']=List.filled(PortableArchive.maxRows+1,row);
    expect(()=>PortableArchive.validate(data),throwsFormatException);
  });
  testWidgets('Owner export and isolated cross-organization inspection', (tester) async {
    await _fixture((db,auth,org,other) async {
      final credentials=(await db.customSelect('SELECT * FROM local_credentials ORDER BY user_id').get()).map((r)=>r.data).toList();
      final roles=(await db.customSelect('SELECT * FROM member_roles ORDER BY organization_id,member_id,role_code').get()).map((r)=>r.data).toList();
      final archive=await auth.createPortableArchive(org,_password,_phrase);
      expect(auth.session,isNull);
      await auth.login('qa_portable_other',_password);
      final data=await auth.inspectPortableArchive(other,_password,_phrase,archive);
      expect(data['organization'],'QA archive farm');
      for(final table in portableColumns.keys) { expect(_tables(data)[table],hasLength(1)); }
      final json=jsonEncode(data);
      expect(json,contains('Historical QA producer')); expect(json,isNot(contains('Foreign QA producer')));
      expect(json,isNot(contains('PRIVATE PHONE'))); expect(json,isNot(contains('password_verifier')));
      expect((await db.customSelect('SELECT count(*) AS n FROM producers').getSingle()).read<int>('n'),2);
      expect((await db.customSelect('SELECT * FROM local_credentials ORDER BY user_id').get()).map((r)=>r.data).toList(),credentials);
      expect((await db.customSelect('SELECT * FROM member_roles ORDER BY organization_id,member_id,role_code').get()).map((r)=>r.data).toList(),roles);
      expect((await db.customSelect("SELECT event_code FROM audit_events WHERE event_code LIKE 'local.portable.%'").get()).length,2);
    });
  });
  testWidgets('Administrator, other tenant and unauthenticated export denied', (tester) async {
    await _fixture((db,auth,org,other) async {
      await expectLater(auth.createPortableArchive(other,_password,_phrase),throwsA(isA<AuthDenied>()));
      await auth.login('qa_portable_other',_password);
      await expectLater(auth.createPortableArchive(org,_password,_phrase),throwsA(isA<AuthDenied>()));
      await expectLater(auth.createPortableArchive(org,_password,_phrase),throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Revoked export permission and invalid current password denied', (tester) async {
    await _fixture((db,auth,org,other) async {
      await expectLater(auth.createPortableArchive(org,'Wrong current password 2026!',_phrase),throwsA(isA<AuthDenied>()));
      await auth.login('qa_portable_owner',_password);
      await db.customStatement("DELETE FROM role_permissions WHERE role_code='Owner' AND permission_code='report.export'");
      await expectLater(auth.createPortableArchive(org,_password,_phrase),throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Audit failure prevents releasing archive', (tester) async {
    await _fixture((db,auth,org,other) async {
      await db.customStatement("CREATE TRIGGER qa_fail_portable BEFORE INSERT ON audit_events WHEN NEW.event_code='local.portable.prepared' BEGIN SELECT RAISE(ABORT,'qa'); END");
      await expectLater(auth.createPortableArchive(org,_password,_phrase),throwsA(anything));
      expect(auth.session,isNull);
      expect((await db.customSelect("SELECT event_code FROM audit_events WHERE event_code='local.portable.prepared'").get()),isEmpty);
    });
  });
  testWidgets('Native document bridge rejects invalid request before picker', (tester) async {
    const channel=MethodChannel('com.agrosmart/portable_documents_v1');
    await expectLater(channel.invokeMethod<bool>('save',Uint8List(100)),throwsA(isA<PlatformException>()));
    await expectLater(channel.invokeMethod<Uint8List>('pick','forbidden path'),throwsA(isA<PlatformException>()));
  });
}
