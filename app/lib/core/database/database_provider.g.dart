// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Provides the singleton [AppDatabase] instance and closes it on dispose.

@ProviderFor(appDatabase)
final appDatabaseProvider = AppDatabaseProvider._();

/// Provides the singleton [AppDatabase] instance and closes it on dispose.

final class AppDatabaseProvider
    extends $FunctionalProvider<AppDatabase, AppDatabase, AppDatabase>
    with $Provider<AppDatabase> {
  /// Provides the singleton [AppDatabase] instance and closes it on dispose.
  AppDatabaseProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appDatabaseProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appDatabaseHash();

  @$internal
  @override
  $ProviderElement<AppDatabase> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppDatabase create(Ref ref) {
    return appDatabase(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppDatabase value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppDatabase>(value),
    );
  }
}

String _$appDatabaseHash() => r'59cce38d45eeaba199eddd097d8e149d66f9f3e1';

/// Provides the active [SpacedRepetitionEngine] (SM-2 for MVP).

@ProviderFor(spacedRepetitionEngine)
final spacedRepetitionEngineProvider = SpacedRepetitionEngineProvider._();

/// Provides the active [SpacedRepetitionEngine] (SM-2 for MVP).

final class SpacedRepetitionEngineProvider
    extends
        $FunctionalProvider<
          SpacedRepetitionEngine,
          SpacedRepetitionEngine,
          SpacedRepetitionEngine
        >
    with $Provider<SpacedRepetitionEngine> {
  /// Provides the active [SpacedRepetitionEngine] (SM-2 for MVP).
  SpacedRepetitionEngineProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'spacedRepetitionEngineProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$spacedRepetitionEngineHash();

  @$internal
  @override
  $ProviderElement<SpacedRepetitionEngine> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  SpacedRepetitionEngine create(Ref ref) {
    return spacedRepetitionEngine(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SpacedRepetitionEngine value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SpacedRepetitionEngine>(value),
    );
  }
}

String _$spacedRepetitionEngineHash() =>
    r'759ef8e03671b2bf266081ec3dc54c065df1a14c';

/// Injectable UTC clock for repositories and controllers.

@ProviderFor(utcClock)
final utcClockProvider = UtcClockProvider._();

/// Injectable UTC clock for repositories and controllers.

final class UtcClockProvider
    extends
        $FunctionalProvider<
          DateTime Function(),
          DateTime Function(),
          DateTime Function()
        >
    with $Provider<DateTime Function()> {
  /// Injectable UTC clock for repositories and controllers.
  UtcClockProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'utcClockProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$utcClockHash();

  @$internal
  @override
  $ProviderElement<DateTime Function()> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  DateTime Function() create(Ref ref) {
    return utcClock(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(DateTime Function() value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<DateTime Function()>(value),
    );
  }
}

String _$utcClockHash() => r'fc91db17781fbe7c85a93c1d9c12ebf1cedd77ad';
