final class GeneralTurn {
  final String conversation, id, question, answer, model, createdAt;
  const GeneralTurn(
    this.conversation,
    this.id,
    this.question,
    this.answer,
    this.model,
    this.createdAt,
  );
}

final class GeneralReply {
  final String text, model;
  const GeneralReply(this.text, this.model);
}

/// Only user-authorized generic history, never agricultural projections.
final class GeneralContextTurn {
  final String question, answer;
  const GeneralContextTurn(this.question, this.answer);
  Map<String, String> toJson() => {'question': question, 'answer': answer};
}
