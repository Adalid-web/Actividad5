import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_preview/auth/native_credential_anchor.dart';
void main(){
  const id='00000000-0000-4000-8000-000000000001',op='00000000-0000-4000-8000-000000000002',rev='00000000-0000-4000-8000-000000000003';
  final old=List.filled(40,'a').join(),next=List.filled(40,'b').join();
  late String? stored;late NativeCredentialState state;
  setUp((){stored=null;state=NativeCredentialState(()async=>stored,(v)async{stored=v;});});
  test('Password change survives restart at prepared and finished boundaries',()async{
    expect(await state.invoke('credentialEnroll',id,old),isTrue);
    Future<bool> change(String method)=>state.invoke(method,id,old,replacement:next,operation:op,event:'local.account.password_changed');
    expect(await change('credentialPrepare'),isTrue);expect(await state.invoke('credentialCheck',id,old),isFalse);
    state=NativeCredentialState(()async=>stored,(v)async{stored=v;});expect(await change('credentialIsPrepared'),isTrue);expect(await change('credentialFinish'),isTrue);
    expect(await change('credentialIsFinished'),isTrue);expect(await change('credentialFinish'),isTrue);expect(await state.invoke('credentialCheck',id,next),isTrue);
  });
  test('Recovery consumes binding in protected prepare and cannot replay with old password',()async{
    expect(await state.invoke('credentialEnroll',id,old),isTrue);
    final tag=base64UrlEncode((await Sha256().hash(utf8.encode('AgroSmartAI.recovery.credential.v1\n$old'))).bytes);
    final binding=<Object?>[rev,op,List.filled(43,'a').join(),tag,DateTime.now().millisecondsSinceEpoch,List.filled(64,'b').join()];
    expect(await state.replaceRecovery(null,binding),isTrue);
    Future<bool> recover(String method,{String? mac})=>state.invoke(method,id,old,replacement:next,operation:op,event:'local.account.password_recovered',payload:NativeCredentialState.recoveryPayload(id,binding),mac:mac??binding.last as String);
    expect(await recover('credentialPrepare',mac:'invalid'),isFalse);expect(await recover('credentialPrepare'),isTrue);expect(await state.recovery(),isNull);
    expect(await recover('credentialConsumePrepared'),isTrue);expect(await state.invoke('credentialCheck',id,old),isFalse);expect(await recover('credentialFinish'),isTrue);expect(await state.spent(op),isTrue);
    expect(await recover('credentialFinish'),isTrue);expect(await state.invoke('credentialCheck',id,next),isTrue);expect(await recover('credentialPrepare'),isFalse);
  });
}
