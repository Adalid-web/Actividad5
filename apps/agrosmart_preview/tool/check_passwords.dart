import 'dart:io';

import 'package:agrosmart_preview/auth/passwords.dart';

Future<void> main() async {
  const password = 'AgroSmart test vector';
  // Independently calculated using argon2-cffi (Argon2id v19).
  const vector =
      r'$argon2id$v=19$m=19456,t=2,p=1$AAECAwQFBgcICQoLDA0ODw$jyYZPcnCNeCXaoN9OhuLUZELt/6FHyk6PsMfPphWdys';
  if (!await Passwords.verify(password, vector)) {
    throw StateError('Known vector failed');
  }
  stdout.writeln('PASS: Argon2id reference vector');
  final a = await Passwords.hash(password), b = await Passwords.hash(password);
  if (a == b || !await Passwords.verify(password, a)) {
    throw StateError('Salt or verification failed');
  }
  stdout.writeln('PASS: Random salt and verification');
  if (await Passwords.verify('incorrect password', a) ||
      await Passwords.verify(password, null)) {
    throw StateError('Invalid password accepted');
  }
  stdout.writeln('PASS: Wrong or missing verifier rejected');
  if (Passwords.valid('short') || !Passwords.valid(password)) {
    throw StateError('Password policy failed');
  }
  stdout.writeln('PASS: Password length policy');
}
