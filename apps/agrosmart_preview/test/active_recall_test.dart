import 'package:agrosmart_preview/active_recall_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recall reducer gates reveal and rating, then advances immutably', () {
    final initial = ActiveRecallState.initial();
    final emptyReveal = reduceActiveRecall(
      initial,
      const RecallAnswerRevealed(),
    );
    expect(emptyReveal.revealed, isFalse);

    final answered = reduceActiveRecall(
      initial,
      const RecallAnswerChanged('Revisar la etiqueta y el equipo.'),
    );
    final prematureRating = reduceActiveRecall(
      answered,
      const RecallRated(RecallRating.remembered),
    );
    expect(prematureRating.index, 0);
    expect(prematureRating.ratings, isEmpty);

    final revealed = reduceActiveRecall(answered, const RecallAnswerRevealed());
    final next = reduceActiveRecall(
      revealed,
      const RecallRated(RecallRating.remembered),
    );
    expect(revealed.revealed, isTrue);
    expect(next.index, 1);
    expect(next.answer, isEmpty);
    expect(next.ratings, [RecallRating.remembered]);
    expect(() => next.ratings.add(RecallRating.easy), throwsUnsupportedError);
  });

  testWidgets('answer stays hidden until recall, then rating advances', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ActiveRecallPage()));

    final reference = activeRecallCards.first.reference;
    expect(find.text(reference), findsNothing);
    expect(find.text('TARJETA 1 DE 3'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('active-recall-answer')),
      'Revisar etiqueta, dosis, protección y condiciones.',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Revelar respuesta'));
    await tester.tap(find.text('Revelar respuesta'));
    await tester.pumpAndSettle();

    expect(find.text(reference), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('¿Qué tan bien lo recordaste?'), findsOneWidget);

    await tester.ensureVisible(find.text('Bien'));
    await tester.tap(find.text('Bien'));
    await tester.pumpAndSettle();

    expect(find.text('TARJETA 2 DE 3'), findsOneWidget);
    expect(find.text(reference), findsNothing);
  });
}
