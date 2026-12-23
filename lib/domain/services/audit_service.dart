import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/database/database_provider.dart';

class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    this.userId,
    this.username,
    required this.action,
    required this.entityType,
    this.entityId,
    required this.summary,
    this.oldValuesJson,
    this.newValuesJson,
    required this.createdAt,
  });

  final int id;
  final int? userId;
  final String? username;
  final String action;
  final String entityType;
  final int? entityId;
  final String summary;
  final String? oldValuesJson;
  final String? newValuesJson;
  final String createdAt;
}

class AuditService {
  AuditService(this._db);

  final AppDatabase _db;

  /// Records an immutable audit log entry. Can be called inside an existing
  /// transaction or standalone.
  void log({
    int? userId,
    required String action,
    required String entityType,
    int? entityId,
    required String summary,
    Map<String, dynamic>? oldValues,
    Map<String, dynamic>? newValues,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.db.execute(
      '''
      INSERT INTO audit_logs (user_id, action, entity_type, entity_id, summary, old_values_json, new_values_json, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        userId,
        action,
        entityType,
        entityId,
        summary,
        oldValues != null ? jsonEncode(oldValues) : null,
        newValues != null ? jsonEncode(newValues) : null,
        now,
      ],
    );
  }

  List<AuditLogEntry> listLogs({
    String? query,
    String? entityType,
    String? fromIso,
    String? toIso,
    int limit = 200,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (query != null && query.trim().isNotEmpty) {
      where.add('(a.summary LIKE ? OR a.action LIKE ? OR a.entity_type LIKE ?)');
      final pattern = '%${query.trim()}%';
      args.addAll([pattern, pattern, pattern]);
    }
    if (entityType != null && entityType.isNotEmpty) {
      where.add('a.entity_type = ?');
      args.add(entityType);
    }
    if (fromIso != null) {
      where.add('a.created_at >= ?');
      args.add(fromIso);
    }
    if (toIso != null) {
      where.add('a.created_at <= ?');
      args.add(toIso);
    }

    final whereClause = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    args.add(limit);

    final rows = _db.db.select('''
      SELECT a.*, u.username
      FROM audit_logs a
      LEFT JOIN users u ON u.id = a.user_id
      $whereClause
      ORDER BY a.id DESC
      LIMIT ?
      ''', args);

    return rows
        .map(
          (r) => AuditLogEntry(
            id: r['id'] as int,
            userId: r['user_id'] as int?,
            username: r['username'] as String?,
            action: r['action'] as String,
            entityType: r['entity_type'] as String,
            entityId: r['entity_id'] as int?,
            summary: r['summary'] as String,
            oldValuesJson: r['old_values_json'] as String?,
            newValuesJson: r['new_values_json'] as String?,
            createdAt: r['created_at'] as String,
          ),
        )
        .toList();
  }
}

final auditServiceProvider = Provider<AuditService>((ref) {
  return AuditService(ref.watch(appDatabaseProvider));
});
