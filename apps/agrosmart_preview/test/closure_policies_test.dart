import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_preview/auth/native_identity_bootstrap.dart';
import 'package:agrosmart_preview/intelligence/plant_result_policy.dart';

void main(){
  final key=List.filled(64,'a').join(),other=List.filled(64,'b').join();
  late Map<String,String> store;
  late NativeIdentityBootstrap journal;
  setUp((){store={};journal=NativeIdentityBootstrap((n)async=>store[n],(n,v)async{store[n]=v;},'key');});
  Future<String> prepare({bool exists=false,bool artifacts=false})=>journal.prepare(exists:exists,otherArtifacts:artifacts,generate:()=>key);
  test('Initial creation writes pending journal and completes exact key',()async{expect(await prepare(),key);expect(store['key'],key);expect(store[journal.journalName],NativeIdentityBootstrap.pending(key));await journal.complete(key);expect(store[journal.journalName],await NativeIdentityBootstrap.ready(key));});
  test('Crash after pending journal before storing key',()async{store[journal.journalName]=NativeIdentityBootstrap.pending(other);expect(await prepare(),other);expect(store['key'],other);});
  test('Completed database must exist',()async{await prepare();await journal.complete(key);await expectLater(prepare(),throwsStateError);expect(await prepare(exists:true),key);});
  test('Existing orphan and mismatched keys fail closed',()async{await expectLater(prepare(artifacts:true),throwsStateError);store[journal.journalName]=NativeIdentityBootstrap.pending(other);store['key']=key;await expectLater(prepare(exists:true),throwsStateError);});
  test('Legacy key only permits an existing database',()async{store['key']=key;await expectLater(prepare(),throwsStateError);expect(await prepare(exists:true),key);await journal.complete(key);});
  test('Reviewed crop alias mapping is exact and conservative',(){expect(reviewedPlantCrop(' MAÍZ '),'maize');expect(reviewedPlantCrop('papa'),'potato');expect(reviewedPlantCrop('pimiento'),isNull);expect(reviewedPlantCrop('maíz desconocido'),isNull);});
  test('Incompatible disease family is never accepted',(){expect(compatiblePlantHypothesis('vid','grape_black_rot'),isTrue);expect(compatiblePlantHypothesis('papa','tomato_blight'),isFalse);expect(compatiblePlantHypothesis('tomate','tomato_'),isFalse);expect(compatiblePlantHypothesis('uva','unknown'),isFalse);});
}
