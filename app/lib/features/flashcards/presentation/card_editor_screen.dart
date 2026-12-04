import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/card_repository.dart';
import 'widgets/card_back_markdown.dart';

/// Screen for creating or editing a flashcard.
class CardEditorScreen extends ConsumerStatefulWidget {
  const CardEditorScreen({super.key, required this.deckId, this.cardId});

  final String deckId;
  final String? cardId;

  @override
  ConsumerState<CardEditorScreen> createState() => _CardEditorScreenState();
}

class _CardEditorScreenState extends ConsumerState<CardEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _frontController = TextEditingController();
  final _backController = TextEditingController();
  final _tagsController = TextEditingController();
  bool _previewBack = false;
  bool _loading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.cardId != null) {
      _loadCard(widget.cardId!);
    }
  }

  Future<void> _loadCard(String cardId) async {
    setState(() => _loading = true);
    final card = await ref.read(cardRepositoryProvider).getCardById(cardId);
    if (!mounted) return;
    if (card != null) {
      _frontController.text = card.front;
      _backController.text = card.back;
      _tagsController.text = decodeTagsJson(card.tagsJson).join(', ');
    }
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _frontController.dispose();
    _backController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  List<String> _parseTags() {
    return _tagsController.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);

    try {
      final repo = ref.read(cardRepositoryProvider);
      final tags = _parseTags();

      if (widget.cardId == null) {
        await repo.createCard(
          deckId: widget.deckId,
          front: _frontController.text,
          back: _backController.text,
          tags: tags,
        );
      } else {
        await repo.updateCard(
          id: widget.cardId!,
          front: _frontController.text,
          back: _backController.text,
          tags: tags,
        );
      }

      if (mounted) {
        context.pop();
      }
    } on ArgumentError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message?.toString() ?? 'Invalid input')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.cardId != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Card' : 'New Card'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextFormField(
                    controller: _frontController,
                    decoration: const InputDecoration(
                      labelText: 'Front (plain text)',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 3,
                    maxLength: CardLimits.maxFrontLength,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Front cannot be empty';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Back (Markdown + LaTeX)',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Edit')),
                          ButtonSegment(value: true, label: Text('Preview')),
                        ],
                        selected: <bool>{_previewBack},
                        onSelectionChanged: (selected) {
                          setState(() => _previewBack = selected.first);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_previewBack)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      constraints: const BoxConstraints(minHeight: 140),
                      child: CardBackMarkdown(data: _backController.text),
                    )
                  else
                    TextFormField(
                      controller: _backController,
                      decoration: const InputDecoration(
                        hintText: 'Markdown answer...',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 8,
                      maxLength: CardLimits.maxBackLength,
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _tagsController,
                    decoration: const InputDecoration(
                      labelText: 'Tags (comma-separated)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (_) {
                      final tags = _parseTags();
                      if (tags.length > CardLimits.maxTags) {
                        return 'Maximum ${CardLimits.maxTags} tags allowed';
                      }
                      for (final tag in tags) {
                        if (tag.length > CardLimits.maxTagLength) {
                          return 'Each tag must be ≤ ${CardLimits.maxTagLength} chars';
                        }
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
    );
  }
}
