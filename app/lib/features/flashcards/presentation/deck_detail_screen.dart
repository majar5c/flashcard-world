import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../decks/data/deck_repository.dart';
import '../data/card_repository.dart';

/// Displays a deck's cards and lets the user launch a study session or add cards.
class DeckDetailScreen extends ConsumerWidget {
  const DeckDetailScreen({super.key, required this.deckId});

  final String deckId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deckAsync = ref.watch(deckStreamProvider(deckId));
    final cardsAsync = ref.watch(cardsForDeckStreamProvider(deckId));
    final dueCountAsync = ref.watch(dueCountForDeckStreamProvider(deckId));

    final deckName = deckAsync.value?.name ?? 'Deck';
    final dueCount = dueCountAsync.value ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(deckName),
        actions: [
          if (dueCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                onPressed: () => context.push('/decks/$deckId/review'),
                icon: const Icon(Icons.play_arrow),
                label: Text('Study ($dueCount)'),
              ),
            ),
        ],
      ),
      body: cardsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (cards) {
          if (cards.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('No cards in this deck yet. Tap + to add one.'),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: cards.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final card = cards[index];
              final tags = decodeTagsJson(card.tagsJson);
              return Card(
                child: ListTile(
                  // Card front is always plain text, never Markdown.
                  title: Text(
                    card.front,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: tags.isNotEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 6,
                            children: tags
                                .map(
                                  (t) => Chip(
                                    label: Text(t),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        )
                      : null,
                  onTap: () => context.push('/decks/$deckId/cards/${card.id}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete card',
                    onPressed: () => ref
                        .read(cardRepositoryProvider)
                        .softDeleteCard(card.id),
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/decks/$deckId/cards/new'),
        tooltip: 'Add card',
        child: const Icon(Icons.add),
      ),
    );
  }
}
