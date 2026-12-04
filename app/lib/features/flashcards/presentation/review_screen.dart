import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/algorithms/spaced_repetition_engine.dart';
import '../data/card_repository.dart';
import 'widgets/card_back_markdown.dart';

/// Study review session screen for due cards in a deck.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key, required this.deckId});

  final String deckId;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  bool _revealed = false;
  bool _submitting = false;

  Future<void> _rate(String cardId, Rating rating) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(cardRepositoryProvider)
          .reviewCard(cardId: cardId, rating: rating);
      if (mounted) {
        setState(() => _revealed = false);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dueAsync = ref.watch(dueCardsForDeckStreamProvider(widget.deckId));

    return Scaffold(
      appBar: AppBar(title: const Text('Review')),
      body: dueAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (dueCards) {
          if (dueCards.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_outline, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      'All caught up!',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text('No more cards due in this deck.'),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () => context.pop(),
                      child: const Text('Back to Deck'),
                    ),
                  ],
                ),
              ),
            );
          }

          final card = dueCards.first;
          final tags = decodeTagsJson(card.tagsJson);

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${dueCards.length} due',
                  style: Theme.of(context).textTheme.labelLarge,
                  textAlign: TextAlign.end,
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Front is ALWAYS plain text, never Markdown.
                            Text(
                              card.front,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            if (_revealed) ...[
                              const Divider(height: 32),
                              CardBackMarkdown(data: card.back),
                              if (tags.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Wrap(
                                  spacing: 6,
                                  children: tags
                                      .map((t) => Chip(label: Text(t)))
                                      .toList(growable: false),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (!_revealed)
                  FilledButton(
                    onPressed: () => setState(() => _revealed = true),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('Show Answer'),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _submitting
                              ? null
                              : () => _rate(card.id, Rating.again),
                          child: const Text('Again'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _submitting
                              ? null
                              : () => _rate(card.id, Rating.hard),
                          child: const Text('Hard'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonal(
                          onPressed: _submitting
                              ? null
                              : () => _rate(card.id, Rating.good),
                          child: const Text('Good'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: _submitting
                              ? null
                              : () => _rate(card.id, Rating.easy),
                          child: const Text('Easy'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
