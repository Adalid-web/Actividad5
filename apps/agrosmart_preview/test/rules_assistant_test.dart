import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_preview/intelligence/agricultural_assistant.dart';
void main(){
  test('authorized upcoming irrigation only',()async{
    final today=DateTime(2026,12,8);
    final projection=AssistantProjection('qa',[AssistantRecord(AssistantKind.irrigation,'a','Past',date:today.subtract(const Duration(days:1))),AssistantRecord(AssistantKind.irrigation,'b','Next',date:today)],{AssistantKind.irrigation});
    final answer=await RulesAssistant.answer('Próximo riego',scope:'qa',load:(_)async=>projection,current:()=>true,today:today);
    expect(answer.records.single.reference,'b');expect(answer.complete,isTrue);
  });
  test('wrong scope rejected',()async{
    await expectLater(RulesAssistant.answer('parcelas',scope:'a',load:(_)async=>AssistantProjection('b',[],{}),current:()=>true),throwsStateError);
  });
  test('revoked during await rejected',()async{
    var current=true;
    await expectLater(RulesAssistant.answer('parcelas',scope:'a',load:(_)async{current=false;return AssistantProjection('a',[],{});},current:()=>current),throwsStateError);
  });
  test('ambiguous intent does not load data',()async{
    final answer=await RulesAssistant.answer('riego y cosecha',scope:'a',load:(_)async=>throw StateError('must not load'),current:()=>true);
    expect(answer.records,isEmpty);
  });
  test('unsupported schedule is not reported as an empty complete schedule',()async{
    final answer=await RulesAssistant.answer('riego',scope:'a',load:(_)async=>AssistantProjection('a',[],{},note:'El esquema no registra riegos programados.'),current:()=>true);
    expect(answer.complete,isFalse);expect(answer.text,contains('no registra riegos programados'));
  });
  test('partial zero-stock observation is not a configured reorder threshold',()async{
    final answer=await RulesAssistant.answer('existencias',scope:'a',load:(_)async=>AssistantProjection('a',[const AssistantRecord(AssistantKind.lowStock,'i','Semillas',detail:'Sin existencias')],{},note:'No hay umbrales.'),current:()=>true);
    expect(answer.complete,isFalse);expect(answer.records.single.reference,'i');expect(answer.text,contains('No hay umbrales.'));
  });

  test('historical projections and producers use separate intents',() {
    expect(RulesAssistant.intent('estimación de cosecha'),AssistantKind.harvestProjection);
    expect(RulesAssistant.intent('predicción de consumo de insumos'),AssistantKind.supplyProjection);
    expect(RulesAssistant.intent('productores'),AssistantKind.producer);
    expect(RulesAssistant.intent('estimación de cosecha e inventario'),isNull);
  });
}
