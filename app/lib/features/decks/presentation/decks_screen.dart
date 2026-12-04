import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../flashcards/data/card_repository.dart';
import '../data/deck_repository.dart';

/// Home screen listing all non-deleted flashcard decks.
class DecksScreen extends ConsumerWidget {
  const DecksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final decksAsync = ref.watch(decksStreamProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Flashcards')),
      body: decksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Failed to load decks: $error'),
          ),
        ),
        data: (decks) {
          if (decks.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.style_outlined, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      'No decks yet',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Create your first deck to start studying offline.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: decks.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              return _DeckTile(deck: decks[index]);
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showDeckDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New Deck'),
      ),
    );
  }

  Future<void> _showDeckDialog(
    BuildContext context,
    WidgetRef ref, {
    Deck? existing,
  }) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final descController = TextEditingController(
      text: existing?.description ?? '',
    );
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'New Deck' : 'Edit Deck'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameController,
                decoration: const InputDecoration(labelText: 'Deck name'),
                autofocus: true,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a deck name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: descController,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(context).pop(true);
              }
            },
            child: Text(existing == null ? 'Create' : 'Save'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final repo = ref.read(deckRepositoryProvider);
    if (existing == null) {
      await repo.createDeck(
        name: nameController.text,
        description: descController.text,
      );
    } else {
      await repo.updateDeck(
        id: existing.id,
        name: nameController.text,
        description: descController.text,
      );
    }
  }
}

class _DeckTile extends ConsumerWidget {
  const _DeckTile({required this.deck});

  final Deck deck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dueCountAsync = ref.watch(dueCountForDeckStreamProvider(deck.id));
    final dueCount = dueCountAsync.value ?? 0;

    return Card(
      child: ListTile(
        title: Text(deck.name),
        subtitle: deck.description != null ? Text(deck.description!) : null,
        onTap: () => context.push('/decks/${deck.id}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.tonal(
              onPressed: dueCount > 0
                  ? () => context.push('/decks/${deck.id}/review')
                  : null,
              child: Text(dueCount > 0 ? 'Study ($dueCount)' : 'Done'),
            ),
            PopupMenuButton<_DeckAction>(
              onSelected: (action) async {
                switch (action) {
                  case _DeckAction.edit:
                    await const DecksScreen()._showDeckDialog(
                      context,
                      ref,
                      existing: deck,
                    );
                  case _DeckAction.delete:
                    final ok = await _confirmDelete(context, deck.name);
                    if (ok) {
                      await ref
                          .read(deckRepositoryProvider)
                          .softDeleteDeck(deck.id);
                    }
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: _DeckAction.edit, child: Text('Edit')),
                PopupMenuItem(value: _DeckAction.delete, child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmDelete(BuildContext context, String name) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Deck'),
        content: Text('Delete "$name" and all of its cards?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

enum _DeckAction { edit, delete }
