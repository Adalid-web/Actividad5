import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:agrosmart_preview/auth/private_asset_cipher.dart';

void main(){
  final root=List.filled(32,'12').join(),raw=Uint8List.fromList([1,2,3,4,5]);
  test('Authenticated binary roundtrip, metadata and ciphertext integrity',()async{
    final cipher=PrivateAssetCipher(root),hash=await PrivateAssetCipher.digest(raw);
    final meta=PrivateAssetCipher.aad('org','owner','asset',null,'jpeg',hash,raw.length,'2026-12-09T00:00:00.000Z');
    final box=await cipher.seal(raw,meta);expect(await cipher.open(box,meta,hash,raw.length),raw);
    final another=await cipher.seal(raw,meta);expect(another.nonce,isNot(box.nonce));
    final wrong=PrivateAssetCipher.aad('org','other','asset',null,'jpeg',hash,raw.length,'2026-12-09T00:00:00.000Z');
    await expectLater(cipher.open(box,wrong,hash,raw.length),throwsA(anything));
    await expectLater(cipher.open(SecretBox([box.cipherText.first^1,...box.cipherText.skip(1)],nonce:box.nonce,mac:box.mac),meta,hash,raw.length),throwsA(anything));
    await expectLater(PrivateAssetCipher(List.filled(32,'34').join()).open(box,meta,hash,raw.length),throwsA(anything));
  });
  test('Size and hash checks reject invalid persistence',()async{
    final cipher=PrivateAssetCipher(root);await expectLater(cipher.seal(Uint8List(0),[]),throwsFormatException);
    await expectLater(cipher.seal(Uint8List(PrivateAssetCipher.maxBytes+1),[]),throwsFormatException);
    final box=await cipher.seal(raw,[]);await expectLater(cipher.open(box,[],List.filled(64,'0').join(),raw.length),throwsFormatException);
  });
}
