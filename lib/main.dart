import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/database/database_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Apply any staged database restore before opening SQLite.
  final dir = await getApplicationSupportDirectory();
  final dbPath = p.join(dir.path, 'pos_ims_crm.db');
  final pendingRestore = File('$dbPath.pending_restore');
  if (await pendingRestore.exists()) {
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$dbPath$suffix');
      if (await f.exists()) {
        await f.delete();
      }
    }
    await pendingRestore.copy(dbPath);
    await pendingRestore.delete();
  }

  final db = await AppDatabase.openDefault(customPath: dbPath);

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
      ],
      child: const PosImsCrmApp(),
    ),
  );
}
