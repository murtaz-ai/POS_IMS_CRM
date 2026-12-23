import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/app_widgets.dart';
import '../../domain/services/audit_service.dart';

class AuditScreen extends ConsumerStatefulWidget {
  const AuditScreen({super.key});

  @override
  ConsumerState<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends ConsumerState<AuditScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logs = ref.watch(auditServiceProvider).listLogs(query: _searchCtrl.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Security & Audit Logs',
          subtitle: 'Immutable trail of logins, price edits, stock adjustments, voids, and settings changes',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _searchCtrl,
          decoration: const InputDecoration(
            hintText: 'Filter audit logs by action, entity, or summary...',
            prefixIcon: Icon(Icons.search_rounded, size: 18),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: logs.isEmpty
                ? const EmptyStateCard(
                    icon: Icons.security_outlined,
                    title: 'No Audit Logs',
                    message: 'System actions will be recorded here automatically.',
                  )
                : SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Timestamp (UTC)')),
                        DataColumn(label: Text('User')),
                        DataColumn(label: Text('Action')),
                        DataColumn(label: Text('Entity')),
                        DataColumn(label: Text('Summary')),
                      ],
                      rows: logs
                          .map(
                            (l) => DataRow(
                              cells: [
                                DataCell(Text(l.createdAt.substring(0, 19))),
                                DataCell(Text(l.username ?? 'System')),
                                DataCell(StatusPill.fromStatus(l.action)),
                                DataCell(Text('${l.entityType}${l.entityId != null ? ' #${l.entityId}' : ''}')),
                                DataCell(Text(l.summary)),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
