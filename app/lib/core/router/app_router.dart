import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/decks/presentation/decks_screen.dart';
import '../../features/flashcards/presentation/card_editor_screen.dart';
import '../../features/flashcards/presentation/deck_detail_screen.dart';
import '../../features/flashcards/presentation/review_screen.dart';

part 'app_router.g.dart';

@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const DecksScreen()),
      GoRoute(
        path: '/decks/:deckId',
        builder: (context, state) =>
            DeckDetailScreen(deckId: state.pathParameters['deckId']!),
        routes: [
          GoRoute(
            path: 'review',
            builder: (context, state) =>
                ReviewScreen(deckId: state.pathParameters['deckId']!),
          ),
          GoRoute(
            path: 'cards/new',
            builder: (context, state) =>
                CardEditorScreen(deckId: state.pathParameters['deckId']!),
          ),
          GoRoute(
            path: 'cards/:cardId',
            builder: (context, state) => CardEditorScreen(
              deckId: state.pathParameters['deckId']!,
              cardId: state.pathParameters['cardId'],
            ),
          ),
        ],
      ),
    ],
  );
}
