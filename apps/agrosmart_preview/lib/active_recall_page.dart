import 'package:material_ui/material_ui.dart';

enum RecallRating { forgotten, remembered, easy }

sealed class ActiveRecallEvent {
  const ActiveRecallEvent();
}

final class RecallAnswerChanged extends ActiveRecallEvent {
  const RecallAnswerChanged(this.answer);

  final String answer;
}

final class RecallAnswerRevealed extends ActiveRecallEvent {
  const RecallAnswerRevealed();
}

final class RecallRated extends ActiveRecallEvent {
  const RecallRated(this.rating);

  final RecallRating rating;
}

final class RecallRestarted extends ActiveRecallEvent {
  const RecallRestarted();
}

final class ActiveRecallCard {
  const ActiveRecallCard({required this.question, required this.reference});

  final String question;
  final String reference;
}

const activeRecallCards = <ActiveRecallCard>[
  ActiveRecallCard(
    question:
        '¿Qué debes comprobar antes de aplicar un producto fitosanitario?',
    reference:
        'Lee y sigue la etiqueta y la normativa local: cultivo y objetivo autorizados, dosis, equipo de protección, condiciones de aplicación y periodos de reingreso o cosecha. Si falta información, detén la tarea y consulta a la persona responsable.',
  ),
  ActiveRecallCard(
    question: '¿Cómo usarías °Brix para valorar una fruta antes de cosechar?',
    reference:
        'Calibra el refractómetro, toma una muestra representativa y compara la lectura con la especificación del cultivo, variedad y destino. °Brix estima sólidos solubles; no existe un único umbral válido para todos los productos.',
  ),
  ActiveRecallCard(
    question: 'Ante una alerta de helada, ¿qué haces antes de intervenir?',
    reference:
        'Confirma el pronóstico, la etapa del cultivo y el protocolo local aprobado. Elige solo medidas adecuadas para esa parcela, registra lo observado y consulta a personal técnico si hay dudas; no improvises tratamientos.',
  ),
];

final class ActiveRecallState {
  ActiveRecallState({
    required this.index,
    required this.answer,
    required this.revealed,
    required List<RecallRating> ratings,
  }) : ratings = List.unmodifiable(ratings);

  factory ActiveRecallState.initial() => ActiveRecallState(
    index: 0,
    answer: '',
    revealed: false,
    ratings: const [],
  );

  final int index;
  final String answer;
  final bool revealed;
  final List<RecallRating> ratings;

  bool get complete => index >= activeRecallCards.length;
}

ActiveRecallState reduceActiveRecall(
  ActiveRecallState state,
  ActiveRecallEvent event,
) {
  if (event is RecallRestarted) return ActiveRecallState.initial();
  if (state.complete) return state;

  if (event is RecallAnswerChanged) {
    if (state.revealed) return state;
    return ActiveRecallState(
      index: state.index,
      answer: event.answer,
      revealed: false,
      ratings: state.ratings,
    );
  }

  if (event is RecallAnswerRevealed) {
    if (state.revealed || state.answer.trim().isEmpty) return state;
    return ActiveRecallState(
      index: state.index,
      answer: state.answer,
      revealed: true,
      ratings: state.ratings,
    );
  }

  if (event is RecallRated) {
    if (!state.revealed) return state;
    return ActiveRecallState(
      index: state.index + 1,
      answer: '',
      revealed: false,
      ratings: [...state.ratings, event.rating],
    );
  }

  return state;
}

class ActiveRecallPage extends StatefulWidget {
  const ActiveRecallPage({super.key});

  @override
  State<ActiveRecallPage> createState() => _ActiveRecallPageState();
}

class _ActiveRecallPageState extends State<ActiveRecallPage> {
  final _answer = TextEditingController();
  ActiveRecallState _state = ActiveRecallState.initial();

  void _dispatch(ActiveRecallEvent event) {
    setState(() => _state = reduceActiveRecall(_state, event));
  }

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = _state.complete ? null : activeRecallCards[_state.index];
    return Scaffold(
      appBar: AppBar(title: const Text('Aprendizaje de campo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Active Recall · protocolos agroindustriales',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Escribe lo que recuerdas antes de consultar la referencia. '
              'Tus respuestas no se guardan ni se sincronizan.',
            ),
            const SizedBox(height: 20),
            if (_state.complete) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Práctica completada',
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      Text('Olvidado: ${_count(RecallRating.forgotten)}'),
                      Text('Bien: ${_count(RecallRating.remembered)}'),
                      Text('Fácil: ${_count(RecallRating.easy)}'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  _answer.clear();
                  _dispatch(const RecallRestarted());
                },
                child: const Text('Repetir práctica'),
              ),
            ] else ...[
              Semantics(
                label:
                    'Tarjeta ${_state.index + 1} de ${activeRecallCards.length}',
                child: LinearProgressIndicator(
                  value: (_state.index + 1) / activeRecallCards.length,
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TARJETA ${_state.index + 1} DE ${activeRecallCards.length}',
                        style: theme.textTheme.labelLarge,
                      ),
                      const SizedBox(height: 12),
                      Text(card!.question, style: theme.textTheme.titleLarge),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('active-recall-answer'),
                controller: _answer,
                enabled: !_state.revealed,
                minLines: 3,
                maxLines: 5,
                maxLength: 400,
                decoration: const InputDecoration(
                  labelText: 'Tu recuerdo',
                  hintText: 'Escribe primero lo que recuerdas…',
                  alignLabelWithHint: true,
                ),
                onChanged: (value) => _dispatch(RecallAnswerChanged(value)),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _state.answer.trim().isEmpty || _state.revealed
                    ? null
                    : () => _dispatch(const RecallAnswerRevealed()),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Revelar respuesta'),
              ),
              if (_state.revealed) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Respuesta de referencia',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(card.reference),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '¿Qué tan bien lo recordaste?',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final rating in RecallRating.values)
                      OutlinedButton(
                        onPressed: () => _rate(rating),
                        child: Text(_label(rating)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              const Text(
                'Material educativo: confirma siempre los valores y '
                'procedimientos con la etiqueta vigente y el protocolo técnico local.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _rate(RecallRating rating) {
    _answer.clear();
    _dispatch(RecallRated(rating));
  }

  int _count(RecallRating rating) =>
      _state.ratings.where((value) => value == rating).length;

  String _label(RecallRating rating) => switch (rating) {
    RecallRating.forgotten => 'Olvidado',
    RecallRating.remembered => 'Bien',
    RecallRating.easy => 'Fácil',
  };
}
