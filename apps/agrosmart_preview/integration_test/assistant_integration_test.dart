import 'package:agrosmart_preview/auth/local_auth.dart';
import 'package:agrosmart_preview/auth/agriculture_sql.dart';
import 'package:agrosmart_preview/auth/passwords.dart';
import 'package:agrosmart_preview/auth/resource_access.dart';
import 'package:agrosmart_preview/intelligence/agricultural_assistant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'agriculture_test.dart' show fixture;

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Assistant reads actual encrypted agricultural records without writes',(_)async{
    await fixture((f)async{
      final (_,plot,crop,_,input)=await f.farm();
      final now=DateTime.now();final future=now.add(const Duration(days:15));
      String day(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
      await f.auth.farmWrite(f.org,FarmAction.cropUpdate,['Maize',null,day(now),day(future)],id:crop.id,revision:1);
      final before=await f.count('sync_outbox');
      final plots=await f.auth.assistantProjection(f.org,AssistantKind.plot);expect(plots.records.single.reference,plot.id);
      final crops=await f.auth.assistantProjection(f.org,AssistantKind.harvest);expect(crops.records.single.reference,crop.id);
      final stock=await f.auth.assistantProjection(f.org,AssistantKind.lowStock);expect(stock.records.single.reference,input.id);expect(stock.completeKinds,isEmpty);
      final tasks=await f.auth.assistantProjection(f.org,AssistantKind.irrigation);expect(tasks.records,isEmpty);expect(tasks.completeKinds,isEmpty);expect(tasks.note,isNotNull);
      expect(await f.count('sync_outbox'),before);
      await expectLater(f.auth.assistantProjection(newId(),AssistantKind.plot),throwsA(isA<AuthDenied>()));
      f.auth.logout();await expectLater(f.auth.assistantProjection(f.org,AssistantKind.plot),throwsA(isA<AuthDenied>()));
    });
  });
  testWidgets('Assistant rechecks assignment and never exposes a second plot',(_)async{
    await fixture((f)async{
      final (_,plot,_,_,_)=await f.farm();await f.farm();
      final member=newId(),user=newId(),verifier=await Passwords.hash('Synthetic agriculture password 123!');
      await f.db.customStatement("INSERT INTO users(id,display_name,login_name,identity_kind) VALUES(?,?,?,'local')",[user,'Synthetic Viewer','qa_assistant_viewer']);
      await f.db.customStatement('INSERT INTO local_credentials VALUES(?,?,?)',[user,verifier,'2026-12-07T12:00:00Z']);
      await f.db.customStatement("INSERT INTO organization_members VALUES(?,?,?,'active')",[member,f.org,user]);
      await f.db.customStatement("INSERT INTO member_roles VALUES(?,?,'Viewer')",[f.org,member]);
      await f.auth.setResourceAssignment(organizationId:f.org,memberId:member,role:ResourceAssignmentRole.viewer,scope:ResourceKind.plot,resourceId:plot.id,grant:true,password:'Synthetic agriculture password 123!');
      f.auth.logout();await f.auth.login('qa_assistant_viewer','Synthetic agriculture password 123!');
      expect((await f.auth.assistantProjection(f.org,AssistantKind.plot)).records.single.reference,plot.id);
      await expectLater(f.auth.assistantProjection(f.org,AssistantKind.lowStock),throwsA(isA<AuthDenied>()));
      await f.db.customStatement("UPDATE organization_members SET status='revoked' WHERE id=?",[member]);
      await expectLater(f.auth.assistantProjection(f.org,AssistantKind.plot),throwsA(isA<AuthDenied>()));
    });
  });

}
