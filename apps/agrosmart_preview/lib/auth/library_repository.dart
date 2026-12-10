part of 'local_auth.dart';

extension PrivateAgronomyLibrary on LocalAuth {
  Future<void> authorizeAttachment(
    String org, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled || !identical(session, expected)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await _validateSessionCredential(session);
      await _insightMember(session, org);
      _check(session);
    });
    _check(session);
  });
  Future<List<FarmDocument>> libraryDocuments(
    String org, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled || !identical(session, expected)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _insightMember(session, org);
      final rows = await _select(libraryList, [org, session.userId]);
      _check(session);
      return rows
          .map(
            (r) => FarmDocument(
              r.read<String>('id'),
              r.read<String>('title'),
              r.read<String>('source'),
              r.read<String>('rights'),
              r.read<String>('digest'),
            ),
          )
          .toList(growable: false);
    });
    _check(session);
    return result;
  });
  Future<void> addLibraryDocument(
    String org, {
    required String title,
    required String source,
    required String rights,
    required String text,
    required bool consent,
    required LocalSession expected,
    bool Function()? active,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled ||
        !identical(session, expected) ||
        !consent ||
        active?.call() == false) {
      throw const AuthDenied();
    }
    final t = LocalAgriculturalServices._note(title, 120, required: true),
        s = LocalAgriculturalServices._note(source, 500, required: true),
        r = LocalAgriculturalServices._note(rights, 500, required: true);
    LocalAgriculturalServices._note(text, 20000, required: true);
    final chunks = LibraryText.chunks(text);
    final hash = await Sha256().hash(
      utf8.encode(text.trim().replaceAll(RegExp(r'\s+'), ' ')),
    );
    final digest = hash.bytes
        .map((x) => x.toRadixString(16).padLeft(2, '0'))
        .join();
    await _db.transaction(() async {
      await _insightMember(session, org);
      if (active?.call() == false) throw const AuthDenied();
      final id = newId(), now = LocalAgriculturalServices._utc(DateTime.now());
      await _db.customStatement(libraryAdd, [
        org,
        session.userId,
        id,
        t,
        s,
        r,
        digest,
        now,
      ]);
      await _farmChanged(session);
      for (var i = 0; i < chunks.length; i++) {
        if (active?.call() == false) throw const AuthDenied();
        final tokens = LibraryText.terms(chunks[i]);
        final tf = <String, int>{};
        for (final word in tokens) {
          tf.update(word, (v) => v + 1, ifAbsent: () => 1);
        }
        await _db.customStatement(libraryChunk, [
          org,
          session.userId,
          id,
          i + 1,
          chunks[i],
          tokens.length,
        ]);
        await _farmChanged(session);
        for (final term in tf.entries) {
          await _db.customStatement(libraryTerm, [
            org,
            session.userId,
            id,
            i + 1,
            term.key,
            term.value,
          ]);
          await _farmChanged(session);
        }
      }
      if (active?.call() == false) throw const AuthDenied();
      _check(session);
    });
    _check(session);
    _libraryRevision++;
  });
  Future<void> deleteLibraryDocument(
    String org,
    String id, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled ||
        !identical(session, expected) ||
        !LocalAuth._resourceId(id)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await _insightMember(session, org);
      await _db.customStatement(libraryDelete, [org, session.userId, id]);
      await _farmChanged(session);
    });
    _check(session);
    _libraryRevision++;
  });
  Future<List<DocumentHit>> searchLibrary(
    String org,
    String question, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!libraryEnabled ||
        !identical(session, expected) ||
        question.length > 1000) {
      throw const AuthDenied();
    }
    final terms = LibraryText.terms(question).toSet().take(12).toList();
    if (terms.isEmpty) return <DocumentHit>[];
    final result = await _db.transaction(() async {
      await _insightMember(session, org);
      final stats = (await _select(libraryStats, [org, session.userId])).single;
      final total = stats.read<int>('total'),
          avg = (stats.data['average'] as num).toDouble();
      if (total == 0) return <DocumentHit>[];
      final matches = await _select(libraryMatches, [
        org,
        session.userId,
        jsonEncode(terms),
      ]);
      _check(session);
      final scores = <(String, int), double>{};
      for (final row in matches) {
        final key = (row.read<String>('document_id'), row.read<int>('ordinal'));
        final score = LibraryText.bm25(
          row.read<int>('frequency'),
          row.read<int>('documents'),
          row.read<int>('tokens'),
          total,
          avg,
        );
        scores.update(key, (v) => v + score, ifAbsent: () => score);
      }
      final ranked = scores.entries.toList()
        ..sort((a, b) {
          final rank = b.value.compareTo(a.value);
          if (rank != 0) return rank;
          final doc = a.key.$1.compareTo(b.key.$1);
          return doc != 0 ? doc : a.key.$2.compareTo(b.key.$2);
        });
      final hits = <DocumentHit>[];
      for (final item in ranked.take(5)) {
        final rows = await _select(libraryRead, [
          org,
          session.userId,
          item.key.$1,
          item.key.$2.toString(),
        ]);
        _check(session);
        if (rows.length != 1) throw const AuthDenied();
        final r = rows.single;
        hits.add(
          DocumentHit(
            r.read<String>('title'),
            r.read<String>('source'),
            r.read<String>('rights'),
            r.read<String>('body'),
            r.read<int>('ordinal'),
            item.value,
            id: r.read<String>('id'),
            digest: r.read<String>('digest'),
          ),
        );
      }
      return List<DocumentHit>.unmodifiable(hits);
    });
    _check(session);
    return result;
  });
}
