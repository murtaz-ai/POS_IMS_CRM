import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_provider.dart';
import '../../core/widgets/app_widgets.dart';
import '../../domain/services/auth_service.dart';
import '../../domain/services/backup_service.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  Future<void> _createQuickBackup() async {
    final svc = ref.read(backupServiceProvider);
    final folder = await svc.defaultBackupDirectory();
    final rec = await svc.createBackup(
      targetDirectory: folder,
      backupType: 'manual',
      userId: ref.read(authControllerProvider)?.id,
    );
    if (mounted) {
      setState(() {});
      showAppSnack(context, 'Quick backup saved: ${rec.filePath}');
    }
  }

  Future<void> _createManualBackup() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Select Backup Destination Folder',
    );
    if (uri == null) return;
    final folder = uri.toFilePath();
    final rec = await ref.read(backupServiceProvider).createBackup(
          targetDirectory: folder,
          backupType: 'manual',
          userId: ref.read(authControllerProvider)?.id,
        );
    if (mounted) {
      setState(() {});
      showAppSnack(context, 'Backup created: ${rec.filePath}');
    }
  }

  Future<void> _validateAndRestore() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Select Backup (.db) File to Restore',
      type: FileType.custom,
      allowedExtensions: ['db'],
    );
    if (files.isEmpty || files.first.path == null) return;
    final srcPath = files.first.path!;
    final valid = await ref.read(backupServiceProvider).validateBackupFile(srcPath);
    if (!valid) {
      if (mounted) {
        showAppSnack(context, 'Invalid or corrupted SQLite backup file.', isError: true);
      }
      return;
    }

    if (!mounted) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Confirm Database Restore',
      message:
          'A pre-restore safety backup will be created first, then the selected backup will be staged for next launch. Continue?',
      confirmLabel: 'Restore Backup',
      destructive: true,
    );
    if (!confirmed) return;

    final dbPath = ref.read(appDatabaseProvider).dbPath;
    if (dbPath == null) return;

    final preRestoreDir = File(dbPath).parent.path;
    await ref.read(backupServiceProvider).createBackup(
          targetDirectory: preRestoreDir,
          backupType: 'pre_restore',
          userId: ref.read(authControllerProvider)?.id,
        );
    await File(srcPath).copy('$dbPath.pending_restore');
    if (mounted) {
      showAppSnack(
        context,
        'Backup validated and staged. Restart the application to complete restore.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final backups = ref.watch(backupServiceProvider).listBackups();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Backup & Restore',
          subtitle: 'Hot SQLite backups with SHA-256 verification and safe pre-restore protection',
          actions: [
            OutlinedButton.icon(
              onPressed: _validateAndRestore,
              icon: const Icon(Icons.restore_rounded, size: 17),
              label: const Text('Validate & Restore'),
            ),
            OutlinedButton.icon(
              onPressed: _createManualBackup,
              icon: const Icon(Icons.folder_open_rounded, size: 17),
              label: const Text('Backup to Folder...'),
            ),
            ElevatedButton.icon(
              onPressed: _createQuickBackup,
              icon: const Icon(Icons.backup_rounded, size: 17),
              label: const Text('Quick Backup Now'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Card(
            child: backups.isEmpty
                ? const EmptyStateCard(
                    icon: Icons.backup_outlined,
                    title: 'No Backups Yet',
                    message: 'Create a manual backup to safeguard your business database.',
                  )
                : SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Date (UTC)')),
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('File Path')),
                        DataColumn(label: Text('Size')),
                        DataColumn(label: Text('SHA-256')),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: backups
                          .map(
                            (b) => DataRow(
                              cells: [
                                DataCell(Text(b.createdAt.substring(0, 19))),
                                DataCell(Text(b.backupType.toUpperCase())),
                                DataCell(Text(b.filePath)),
                                DataCell(Text('${(b.fileSizeBytes / 1024).toStringAsFixed(1)} KB')),
                                DataCell(Text('${b.checksumSha256.substring(0, 14)}...')),
                                DataCell(StatusPill.fromStatus(b.status)),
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
