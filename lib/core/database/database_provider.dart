import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Global Riverpod provider for the initialized [AppDatabase].
/// Overridden in `main.dart` at startup and in tests with `AppDatabase.inMemory()`.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError(
    'appDatabaseProvider must be overridden with an initialized AppDatabase.',
  );
});
