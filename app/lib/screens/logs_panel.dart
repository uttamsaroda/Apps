import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/github_service.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/file_preview_dialog.dart';

class LogsPanel extends StatefulWidget {
  final AppSettings settings;
  final String userId;
  final EmailQueue queue;
  final List<SendLogEntry> history;
  final List<Map<String, dynamic>> workflowRuns;
  final Future<void> Function() onRefresh;
  final ValueChanged<List<SendLogEntry>>? onHistoryUpdated;
  final ValueChanged<EmailQueue>? onQueueUpdated;

  const LogsPanel({
    super.key,
    required this.settings,
    required this.userId,
    required this.queue,
    required this.history,
    required this.workflowRuns,
    required this.onRefresh,
    this.onHistoryUpdated,
    this.onQueueUpdated,
  });

  @override
  State<LogsPanel> createState() => _LogsPanelState();
}

class _LogsPanelState extends State<LogsPanel> {
  bool _retrying = false;
  String? _downloadingKey;
  double _downloadProgress = 0;
  final Map<String, MailOpenStatus> _openMap = {};

  @override
  void initState() {
    super.initState();
    _loadOpenStatuses();
  }

  @override
  void didUpdateWidget(covariant LogsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.history != widget.history) {
      _loadOpenStatuses();
    }
  }

  Future<void> _loadOpenStatuses() async {
    final r2 = R2Service(userId: widget.userId);
    final ids = widget.history
        .where((e) => e.trackId.isNotEmpty)
        .map((e) => e.trackId)
        .take(15)
        .toList();
    if (ids.isEmpty) return;
    final results = await Future.wait(ids.map((id) => r2.fetchOpenStatus(id)));
    if (!mounted) return;
    setState(() {
      for (int i = 0; i < ids.length; i++) {
        final st = results[i];
        if (st != null) _openMap[ids[i]] = st;
      }
    });
  }

  Color _statusColor(BuildContext context, String status) {
    final cs = Theme.of(context).colorScheme;
    switch (status.toLowerCase()) {
      case 'success':
      case 'completed':
        return cs.secondary;
      case 'failed':
      case 'failure':
        return cs.error;
      default:
        return Colors.amber;
    }
  }

  Future<void> _deleteEntry(SendLogEntry entry) async {
    final r2 = R2Service(userId: widget.userId);
    for (final df in entry.deliveredFiles) {
      try {
        await r2.deleteFile(fileName: df.name, url: df.url);
      } catch (_) {}
    }
    final updated = List<SendLogEntry>.from(widget.history)..remove(entry);
    widget.onHistoryUpdated?.call(updated);
    try {
      await r2.saveHistory(updated);
      await widget.onRefresh();
      if (mounted) showMsg(context, 'Deleted log entry & files from Cloud Storage.');
    } catch (e) {
      if (mounted) showMsg(context, 'Delete failed: $e', error: true);
    }
  }

  Future<void> _downloadDeliveredFile(QueuedFile file) async {
    if (_downloadingKey != null) return;
    final displayName = file.name.contains('/') ? file.name.split('/').last : file.name;
    try {
      final dirPath = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Select folder to save $displayName',
      );
      if (dirPath == null || dirPath.trim().isEmpty) return;

      final savePath = dirPath.endsWith(Platform.pathSeparator)
          ? '$dirPath$displayName'
          : '$dirPath${Platform.pathSeparator}$displayName';

      setState(() {
        _downloadingKey = file.name;
        _downloadProgress = 0;
      });

      await R2Service(userId: widget.userId).downloadFile(
        file,
        savePath,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );

      if (mounted) {
        showMsg(context, 'Downloaded $displayName → $savePath');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'Download failed (file may already be deleted): $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _downloadingKey = null;
          _downloadProgress = 0;
        });
      }
    }
  }

  Future<void> _deleteDeliveredFile(SendLogEntry entry, QueuedFile file) async {
    final idx = widget.history.indexOf(entry);
    if (idx == -1) return;
    final shortName = file.name.contains('/') ? file.name.split('/').last : file.name;
    final r2 = R2Service(userId: widget.userId);
    try {
      await r2.deleteFile(fileName: file.name, url: file.url);
    } catch (_) {
      // Ignore 404 if file was already removed from Storage
    }

    final remainingDelivered = List<QueuedFile>.from(entry.deliveredFiles)
      ..removeWhere((f) => f.name == file.name);
    final remainingNames = List<String>.from(entry.filesSent)..remove(shortName);

    final updatedEntry = SendLogEntry(
      timestamp: entry.timestamp,
      status: entry.status,
      trigger: entry.trigger,
      subject: entry.subject,
      recipientsCount: entry.recipientsCount,
      filesSent: remainingNames,
      deliveredFiles: remainingDelivered,
      message: entry.message,
      trackId: entry.trackId,
    );
    final updated = List<SendLogEntry>.from(widget.history);
    updated[idx] = updatedEntry;
    widget.onHistoryUpdated?.call(updated);
    try {
      await r2.saveHistory(updated);
      if (mounted) showMsg(context, 'Deleted "$shortName" from Storage & Delivery Report.');
    } catch (e) {
      if (mounted) showMsg(context, 'Report update failed: $e', error: true);
    }
  }

  Future<void> _clearAllHistory() async {
    if (widget.history.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Logs & Delivered Files?'),
        content: const Text(
          'This will clear all Delivery Report log entries and permanently delete their delivered files from Storage.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final snapshot = List<SendLogEntry>.from(widget.history);
    widget.onHistoryUpdated?.call(<SendLogEntry>[]);
    final r2 = R2Service(userId: widget.userId);
    for (final entry in snapshot) {
      for (final df in entry.deliveredFiles) {
        try {
          await r2.deleteFile(fileName: df.name, url: df.url);
        } catch (_) {}
      }
    }
    try {
      await r2.saveHistory(<SendLogEntry>[]);
      await widget.onRefresh();
      if (mounted) showMsg(context, 'All logs & Cloud Storage files cleared.');
    } catch (e) {
      if (mounted) showMsg(context, 'Failed: $e', error: true);
    }
  }

  Future<void> _requeueDeliveredFile(QueuedFile file) async {
    final cleanName = cleanPreviewFileName(file.name);
    final existingIdx =
        widget.queue.files.indexWhere((f) => f.name == file.name);
    if (existingIdx != -1) {
      setState(() => widget.queue.files[existingIdx].selected = true);
      widget.onQueueUpdated?.call(widget.queue);
      try {
        await R2Service(userId: widget.userId).saveQueue(widget.queue);
        if (mounted) {
          showMsg(context, '$cleanName is already in File Queue (selected).');
        }
      } catch (e) {
        if (mounted) showMsg(context, 'Re-queue failed: $e', error: true);
      }
      return;
    }

    if (widget.queue.files.length >= 100) {
      showMsg(context, 'File Queue is full (max 100 files).', error: true);
      return;
    }

    final requeued = QueuedFile(
      name: file.name,
      url: file.url.trim().isNotEmpty
          ? file.url.trim()
          : R2Service.buildObjectUrl(file.name),
      sizeBytes: file.sizeBytes,
      uploadedAt: DateTime.now().toUtc().toIso8601String(),
      selected: true,
    );

    setState(() => widget.queue.files.add(requeued));
    widget.onQueueUpdated?.call(widget.queue);
    try {
      await R2Service(userId: widget.userId).saveQueue(widget.queue);
      if (mounted) {
        showMsg(context, 'Re-queued $cleanName back to File Queue!');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'Re-queue failed: $e', error: true);
    }
  }

  Future<void> _retrySend() async {
    if (!widget.settings.isGitHubConfigured) {
      showMsg(context, 'Connect & Verify GitHub Repo in Settings first.', error: true);
      return;
    }
    setState(() => _retrying = true);
    try {
      await GitHubService(widget.settings).triggerSendNow(userId: widget.userId);
      if (mounted) {
        showMsg(context, 'Retry triggered! GitHub Action is running now.');
      }
      await widget.onRefresh();
    } catch (e) {
      if (mounted) showMsg(context, 'Retry failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Widget _statCard({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required String label,
    required String value,
  }) {
    final night = Theme.of(context).brightness == Brightness.dark;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 11.5, color: muted)),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final night = Theme.of(context).brightness == Brightness.dark;
    final okColor = night ? AppColors.okDark : AppColors.okLight;

    final totalSuccess =
        widget.history.where((e) => e.status.toLowerCase() == 'success').length;
    final totalAttempted = widget.history
        .where((e) =>
            e.status.toLowerCase() == 'success' ||
            e.status.toLowerCase() == 'failed')
        .length;
    final ratePct = totalAttempted > 0
        ? '${((totalSuccess / totalAttempted) * 100).toStringAsFixed(0)}%'
        : '—';
    final lastTime = widget.history.isNotEmpty
        ? widget.history.first.timestamp.replaceFirst('T', ' ').split('.').first
        : 'Never';

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
        children: [
          // Delivery Analytics KPI Cards
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 680;
              final cards = [
                _statCard(
                  context: context,
                  icon: Icons.mark_email_read_outlined,
                  color: okColor,
                  label: 'Total Sent',
                  value: '$totalSuccess',
                ),
                _statCard(
                  context: context,
                  icon: Icons.trending_up_rounded,
                  color: cs.primary,
                  label: 'Success Rate',
                  value: ratePct,
                ),
                _statCard(
                  context: context,
                  icon: Icons.schedule_rounded,
                  color: Colors.amber,
                  label: 'Last Delivery (UTC)',
                  value: lastTime,
                ),
              ];
              if (isWide) {
                return Row(
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[1]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[2]),
                  ],
                );
              }
              return Column(
                children: [
                  cards[0],
                  const SizedBox(height: 10),
                  cards[1],
                  const SizedBox(height: 10),
                  cards[2],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Email Delivery History',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _retrying ? null : _retrySend,
                            icon: _retrying
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.replay_rounded, size: 17),
                            label: const Text('Retry Send'),
                          ),
                          if (widget.history.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: _clearAllHistory,
                              icon: Icon(Icons.delete_sweep_outlined,
                                  size: 17, color: Theme.of(context).colorScheme.error),
                              label: const Text('Clear Logs & Files'),
                            ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (widget.history.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('No email logs yet.', style: TextStyle(color: Colors.grey)),
                    )
                  else
                    ...widget.history.map((entry) {
                      final color = _statusColor(context, entry.status);
                      final isFailed = entry.status.toLowerCase() == 'failed' ||
                          entry.status.toLowerCase() == 'skipped';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Theme.of(context).colorScheme.outline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: color.withOpacity(0.16),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            entry.status.toUpperCase(),
                                            style: TextStyle(
                                              color: color,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                        if (entry.trackId.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: (_openMap[entry.trackId]?.opened == true
                                                      ? okColor
                                                      : Colors.grey)
                                                  .withOpacity(0.16),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              _openMap[entry.trackId]?.opened == true
                                                  ? 'SEEN (${_openMap[entry.trackId]!.openCount}x)'
                                                  : 'UNOPENED',
                                              style: TextStyle(
                                                color: _openMap[entry.trackId]?.opened == true
                                                    ? okColor
                                                    : Colors.grey,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 10.5,
                                              ),
                                            ),
                                          ),
                                        Text(
                                          entry.trigger,
                                          style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                                        ),
                                        Text(
                                          entry.timestamp.replaceFirst('T', ' ').split('.').first,
                                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    tooltip: 'Delete this report',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(Icons.delete_outline,
                                        size: 18, color: Theme.of(context).colorScheme.error),
                                    onPressed: () => _deleteEntry(entry),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                entry.subject.isEmpty ? '(No Subject)' : entry.subject,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              Text(entry.message, style: const TextStyle(fontSize: 13)),
                              if (entry.deliveredFiles.isNotEmpty || entry.filesSent.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                const Text(
                                  'Delivered Files (Download or Delete from Storage):',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 6),
                                ...(entry.deliveredFiles.isNotEmpty
                                        ? entry.deliveredFiles
                                        : entry.filesSent
                                            .map((fn) => QueuedFile(
                                                  name: fn,
                                                  sizeBytes: 0,
                                                  uploadedAt: entry.timestamp,
                                                ))
                                            .toList())
                                    .map((df) {
                                  final shortName = df.name.contains('/') ? df.name.split('/').last : df.name;
                                  final cleanName = shortName.replaceFirst(RegExp(r'^\d{10,14}_'), '');
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.surface,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: Theme.of(context).colorScheme.outline.withOpacity(0.5),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(Icons.insert_drive_file_outlined,
                                            size: 16, color: Theme.of(context).colorScheme.primary),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            df.sizeBytes > 0
                                                ? '$cleanName (${df.formattedSize})'
                                                : cleanName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                                          ),
                                        ),
                                        if (df.url.isNotEmpty || df.name.contains('/')) ...[
                                          IconButton(
                                            tooltip: 'Re-queue to File Queue',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                            icon: Icon(Icons.add_to_queue_rounded,
                                                size: 18, color: okColor),
                                            onPressed: () => _requeueDeliveredFile(df),
                                          ),
                                          const SizedBox(width: 8),
                                          IconButton(
                                            tooltip: 'Preview file',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(),
                                            icon: Icon(Icons.visibility_outlined,
                                                size: 18, color: Theme.of(context).colorScheme.primary),
                                            onPressed: () => showFilePreviewDialog(context, file: df),
                                          ),
                                          const SizedBox(width: 8),
                                          _downloadingKey == df.name
                                              ? Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                                  child: SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      value: _downloadProgress > 0 ? _downloadProgress : null,
                                                    ),
                                                  ),
                                                )
                                              : IconButton(
                                                  tooltip: 'Download to folder',
                                                  visualDensity: VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints: const BoxConstraints(),
                                                  icon: Icon(Icons.download_rounded,
                                                      size: 18, color: Theme.of(context).colorScheme.primary),
                                                  onPressed: _downloadingKey != null
                                                      ? null
                                                      : () => _downloadDeliveredFile(df),
                                                ),
                                        ],
                                        const SizedBox(width: 8),
                                        IconButton(
                                          tooltip: 'Delete file from Storage & Report',
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          icon: Icon(Icons.delete_outline,
                                              size: 18, color: Theme.of(context).colorScheme.error),
                                          onPressed: () => _deleteDeliveredFile(entry, df),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                              if (isFailed) ...[
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: _retrying ? null : _retrySend,
                                    icon: const Icon(Icons.replay_rounded, size: 16),
                                    label: const Text('Retry Now'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Recent GitHub Actions Runs (gmail-automation.yml)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  if (widget.workflowRuns.isEmpty)
                    const Text('No workflow runs fetched yet.',
                        style: TextStyle(color: Colors.grey))
                  else
                    ...widget.workflowRuns.map((run) {
                      final status =
                          (run['conclusion'] ?? run['status'] ?? 'queued').toString();
                      final color = _statusColor(context, status);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.play_circle_outline_rounded, color: color),
                        title: Text(
                          'Run #${run['run_number'] ?? '-'} • ${run['event'] ?? ''}',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        subtitle: Text(
                          (run['created_at'] ?? '').toString().replaceFirst('T', ' '),
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Text(
                          status.toUpperCase(),
                          style: TextStyle(
                              color: color, fontWeight: FontWeight.w700, fontSize: 12),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
