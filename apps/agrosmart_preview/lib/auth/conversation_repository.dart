part of 'local_auth.dart';

extension PrivateConversations on LocalAuth {
  Future<List<GeneralTurn>> savedConversations(
    String org, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(session, expected) || !conversationsEnabled) {
      throw const AuthDenied();
    }
    final rows = await _db.transaction(() async {
      await _insightMember(session, org);
      await _db.customStatement(conversationTrim, [
        org,
        session.userId,
        LocalAgriculturalServices._utc(
          DateTime.now().subtract(const Duration(days: 30)),
        ),
      ]);
      final result = await _select(conversationList, [org, session.userId]);
      _check(session);
      return List<GeneralTurn>.unmodifiable(
        result.map(
          (r) => GeneralTurn(
            r.read<String>('conversation_id'),
            r.read<String>('id'),
            r.read<String>('question'),
            r.read<String>('answer'),
            r.read<String>('model'),
            r.read<String>('created_at'),
          ),
        ),
      );
    });
    _check(session);
    return rows;
  });
  Future<void> saveGeneralTurn(
    String org,
    String conversation,
    String question,
    GeneralReply reply, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(session, expected) ||
        !conversationsEnabled ||
        !LocalAuth._resourceId(conversation)) {
      throw const AuthDenied();
    }
    final q = LocalAgriculturalServices._note(question, 1000, required: true),
        a = LocalAgriculturalServices._note(reply.text, 8000, required: true),
        model = reply.model;
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,119}$').hasMatch(model)) {
      throw const FormatException('Model');
    }
    await _db.transaction(() async {
      await _insightMember(session, org);
      await _db.customStatement(conversationAdd, [
        org,
        session.userId,
        conversation,
        newId(),
        q,
        a,
        model,
        LocalAgriculturalServices._utc(DateTime.now()),
      ]);
      await _farmChanged(session);
      await _db.customStatement(conversationTrim, [
        org,
        session.userId,
        LocalAgriculturalServices._utc(
          DateTime.now().subtract(const Duration(days: 30)),
        ),
      ]);
      _check(session);
    });
    _check(session);
  });
  Future<void> deleteGeneralConversation(
    String org,
    String? conversation, {
    required LocalSession expected,
  }) => _exclusive(() async {
    final session = _require();
    if (!identical(session, expected) ||
        !conversationsEnabled ||
        conversation != null && !LocalAuth._resourceId(conversation)) {
      throw const AuthDenied();
    }
    await _db.transaction(() async {
      await _insightMember(session, org);
      await _db.customStatement(
        conversation == null ? conversationClear : conversationDelete,
        [org, session.userId, ?conversation],
      );
      _check(session);
    });
    _check(session);
  });
}
