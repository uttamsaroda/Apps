import 'dart:io';
import 'dart:typed_data';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/github_service.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/file_preview_dialog.dart';

class FileQueuePanel extends StatefulWidget {
  final AppSettings settings;
  final String userId;
  final EmailQueue queue;
  final R2StorageStats storageStats;
  final ValueChanged<EmailQueue> onQueueUpdated;
  final Future<void> Function() onRefreshRequested;

  const FileQueuePanel({
    super.key,
    required this.settings,
    required this.userId,
    required this.queue,
    required this.storageStats,
    required this.onQueueUpdated,
    required this.onRefreshRequested,
  });

  @override
  State<FileQueuePanel> createState() => _FileQueuePanelState();
}

class _FileQueuePanelState extends State<FileQueuePanel> {
  static const int maxFiles = 100;
  R2Service get _r2 => R2Service(userId: widget.userId);

  bool _uploading = false;
  String? _downloadingKey;
  String? _sendingSingleKey;
  late final TextEditingController _zipPassCtrl;
  double _downloadProgress = 0;
  bool _dragging = false;
  bool _saving = false;
  bool _clearingAll = false;
  bool _sendingInstant = false;

  String _uploadingName = '';
  double _uploadFraction = 0.0;
  String _uploadBytesLabel = '';
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _zipPassCtrl = TextEditingController(text: widget.queue.zipPassword);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _zipPassCtrl.dispose();
    super.dispose();
  }

  String _fmtMB(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  Future<void> _uploadItems(List<(String name, Uint8List bytes)> items) async {
    final remaining = maxFiles - widget.queue.files.length;
    if (remaining <= 0) {
      showMsg(context, 'Queue limit reached (max $maxFiles files).', error: true);
      return;
    }

    final batch = items.take(remaining).toList();
    if (batch.isEmpty) return;

    setState(() {
      _uploading = true;
      _uploadFraction = 0;
      _uploadingName = '';
      _uploadBytesLabel = '';
    });

    int runningUsedBytes = widget.storageStats.usedBytes;
    const int userLimitBytes = R2StorageStats.defaultQuotaBytes;

    try {
      for (final item in batch) {
        final (origName, bytes) = item;
        // Duplicate File Guard (matches base filename ignoring timestamp prefix)
        final alreadyExists = widget.queue.files.any((f) {
          final base = f.name.split('/').last.replaceFirst(RegExp(r'^\d+_'), '');
          return base.toLowerCase() == origName.toLowerCase();
        });
        if (alreadyExists && mounted) {
          final proceed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Duplicate File Detected'),
              content: Text('"$origName" is already in your file queue. Upload anyway?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Skip'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Upload Anyway'),
                ),
              ],
            ),
          );
          if (proceed != true) continue;
        }
        if (runningUsedBytes + bytes.length > userLimitBytes) {
          if (mounted) {
            showMsg(
              context,
              'Storage limit exceeded! Delete old files before uploading $origName.',
              error: true,
            );
          }
          break;
        }
        if (!mounted) return;
        setState(() {
          _uploadingName = origName;
          _uploadFraction = 0;
          _uploadBytesLabel = '0.0 MB / ${_fmtMB(bytes.length)}';
        });

        final cleanName = '${DateTime.now().millisecondsSinceEpoch}_$origName';
        final uploaded = await _r2.uploadFile(
          fileName: cleanName,
          bytes: bytes,
          onProgress: (sent, total) {
            if (!mounted) return;
            final denom = total > 0 ? total : bytes.length;
            setState(() {
              _uploadFraction = denom > 0 ? (sent / denom).clamp(0.0, 1.0) : 0.0;
              _uploadBytesLabel = '${_fmtMB(sent)} / ${_fmtMB(denom)}';
            });
          },
        );
        runningUsedBytes += bytes.length;
        widget.queue.files.add(
          QueuedFile(
            name: uploaded.key,
            url: uploaded.url,
            sizeBytes: bytes.length,
            uploadedAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );
      }
      await _r2.saveQueue(widget.queue);
      widget.onQueueUpdated(widget.queue);
      if (mounted) {
        showMsg(context, 'Uploaded ${batch.length} file(s) to gmail/ folder.');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'Upload error: $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadingName = '';
          _uploadFraction = 0;
        });
      }
    }
  }

  Future<void> _pickAndUploadFiles() async {
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    final items = <(String, Uint8List)>[];
    for (final file in result.files) {
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes != null) items.add((file.name, bytes));
    }
    await _uploadItems(items);
  }

  Future<void> _handleDrop(DropDoneDetails details) async {
    setState(() => _dragging = false);
    if (_uploading || details.files.isEmpty) return;

    final items = <(String, Uint8List)>[];
    for (final xfile in details.files) {
      final f = File(xfile.path);
      if (await f.exists()) {
        final bytes = await f.readAsBytes();
        items.add((xfile.name, bytes));
      }
    }
    await _uploadItems(items);
  }

  Future<void> _setAllSelected(bool value) async {
    setState(() {
      for (final f in widget.queue.files) {
        f.selected = value;
      }
    });
    widget.onQueueUpdated(widget.queue);
    try {
      await R2Service(userId: widget.userId).saveQueue(widget.queue);
    } catch (_) {}
  }

  Future<void> _sendSingleFileNow(QueuedFile file) async {
    if (_sendingSingleKey != null) return;
    if (!widget.settings.isGitHubConfigured) {
      showMsg(context, 'Configure & verify GitHub Repo in Settings first.', error: true);
      return;
    }
    final recipients =
        file.targetEmails.isNotEmpty ? file.targetEmails : widget.queue.to;
    if (recipients.isEmpty) {
      showMsg(
        context,
        'Add at least one "To" email in Compose Mail (or tag a recipient on this file) first.',
        error: true,
      );
      return;
    }
    final cleanName = cleanPreviewFileName(file.name);
    setState(() => _sendingSingleKey = file.name);
    try {
      await R2Service(userId: widget.userId).saveQueue(widget.queue);
      await GitHubService(widget.settings).triggerSendNow(
        userId: widget.userId,
        overrideFiles: [file.name],
        overrideTo: file.targetEmails,
        keepFiles: true,
      );
      if (mounted) {
        showMsg(
          context,
          'Instant Send triggered for $cleanName → ${recipients.join(", ")}!',
        );
      }
      await widget.onRefreshRequested();
    } catch (e) {
      if (mounted) showMsg(context, 'Instant Send failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _sendingSingleKey = null);
    }
  }

  Future<void> _downloadFile(QueuedFile file) async {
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
      if (mounted) showMsg(context, 'Download failed: $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _downloadingKey = null;
          _downloadProgress = 0;
        });
      }
    }
  }

    Future<void> _removeFile(QueuedFile file) async {
    try {
      await _r2.deleteFile(fileName: file.name, url: file.url);
      setState(() => widget.queue.files.remove(file));
      await _r2.saveQueue(widget.queue);
      widget.onQueueUpdated(widget.queue);
      await widget.onRefreshRequested();
      if (mounted) showMsg(context, 'Deleted permanently from Cloud Storage & Queue.');
    } catch (e) {
      if (mounted) showMsg(context, 'Delete failed: $e', error: true);
    }
  }

  Future<void> _clearAllFiles() async {
    if (widget.queue.files.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Queued Files?'),
        content: Text(
          'This will permanently delete all ${widget.queue.files.length} file(s) from Storage and clear the queue.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _clearingAll = true);
    int deleted = 0;
    try {
      final copy = List<QueuedFile>.from(widget.queue.files);
      for (final file in copy) {
        try {
          await _r2.deleteFile(fileName: file.name, url: file.url);
          widget.queue.files.remove(file);
          deleted++;
        } catch (_) {}
      }
      await _r2.saveQueue(widget.queue);
      widget.onQueueUpdated(widget.queue);
      if (mounted) showMsg(context, 'Cleared $deleted file(s) from Storage.');
    } catch (e) {
      if (mounted) showMsg(context, 'Clear all failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _clearingAll = false);
    }
  }

  Future<bool> _saveQueue() async {
    setState(() => _saving = true);
    try {
      await _r2.saveQueue(widget.queue);
      if (mounted) showMsg(context, 'File queue saved to Cloud Storage.');
      return true;
    } catch (e) {
      if (mounted) showMsg(context, 'Save failed: $e', error: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _instantSendNow() async {
    if (!widget.settings.isGitHubConfigured) {
      showMsg(context, 'Connect & Verify GitHub Repo in Settings first.', error: true);
      return;
    }
    if (widget.queue.to.isEmpty) {
      showMsg(context, 'Add at least one "To" email in Compose Mail first.', error: true);
      return;
    }
    final saved = await _saveQueue();
    if (!saved) return;

    setState(() => _sendingInstant = true);
    try {
      await GitHubService(widget.settings).triggerSendNow(userId: widget.userId);
      if (mounted) {
        showMsg(context, 'Instant mail triggered! Files will send in ~30–60s.');
      }
      await widget.onRefreshRequested();
    } catch (e) {
      if (mounted) showMsg(context, 'Instant send failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _sendingInstant = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final night = Theme.of(context).brightness == Brightness.dark;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;
    final okColor = night ? AppColors.okDark : AppColors.okLight;
    final totalBytes = widget.queue.files.fold<int>(0, (s, f) => s + f.sizeBytes);
    final totalMB = (totalBytes / (1024 * 1024)).toStringAsFixed(2);
    final driveCount = widget.queue.files.where((f) => f.isDriveLink).length;
    final attachCount = widget.queue.files.length - driveCount;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            children: [
              // Drag & Drop + Progress Upload Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Cloud Storage File Queue',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Drag & drop files (Windows) or tap to pick. ≤ 18 MB Gmail attach · > 18 MB Google Drive link.',
                                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Chip(
                            label: Text(
                              '${widget.queue.files.length} / $maxFiles',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          Chip(label: Text('Queue Size: $totalMB MB')),
                          Chip(label: Text('Gmail Attach: $attachCount')),
                          Chip(label: Text('Drive Link: $driveCount')),
                        ],
                      ),
                      const SizedBox(height: 18),
                      DropTarget(
                        onDragEntered: (_) => setState(() => _dragging = true),
                        onDragExited: (_) => setState(() => _dragging = false),
                        onDragDone: _handleDrop,
                        child: InkWell(
                          onTap: _uploading ? null : _pickAndUploadFiles,
                          borderRadius: BorderRadius.circular(12),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                            decoration: BoxDecoration(
                              color: _dragging
                                  ? cs.primary.withOpacity(0.12)
                                  : cs.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _dragging ? cs.primary : cs.outline,
                                width: _dragging ? 2 : 1,
                              ),
                            ),
                            child: _uploading
                                ? Column(
                                    children: [
                                      Text(
                                        'Uploading $_uploadingName',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600, fontSize: 13.5),
                                      ),
                                      const SizedBox(height: 12),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: LinearProgressIndicator(
                                          value: _uploadFraction > 0 ? _uploadFraction : null,
                                          minHeight: 8,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        '${(_uploadFraction * 100).toStringAsFixed(0)}% · $_uploadBytesLabel',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: cs.primary),
                                      ),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      Icon(
                                        _dragging
                                            ? Icons.file_download_outlined
                                            : Icons.cloud_upload_outlined,
                                        size: 36,
                                        color: cs.primary,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _dragging
                                            ? 'Drop files to upload now'
                                            : 'Drag & Drop or Tap to Upload Files',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600, fontSize: 14),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Up to $maxFiles files stored • Check only the files you want to send',
                                        style: TextStyle(fontSize: 12, color: muted),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Queued Files + Clear All + Instant Send Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          const Text(
                            'Queued Files',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (widget.queue.files.isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: (_clearingAll || _sendingInstant)
                                      ? null
                                      : _clearAllFiles,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: cs.error,
                                    side: BorderSide(color: cs.error.withOpacity(0.5)),
                                  ),
                                  icon: _clearingAll
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.delete_sweep_outlined, size: 17),
                                  label: const Text('Clear All'),
                                ),
                              OutlinedButton.icon(
                                onPressed: (_saving || _sendingInstant) ? null : _saveQueue,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.save_outlined, size: 17),
                                label: const Text('Sync Queue'),
                              ),
                              ElevatedButton.icon(
                                onPressed:
                                    (_saving || _sendingInstant) ? null : _instantSendNow,
                                icon: _sendingInstant
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(Icons.flash_on_rounded, size: 18),
                                label: const Text('Instant Send Mail'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withOpacity(0.45),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cs.outline.withOpacity(0.5)),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        secondary: Icon(Icons.lock_outline_rounded, color: cs.primary, size: 20),
                        title: const Text('Password-Protected ZIP Mode',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          'Bundle queued files into an AES-256 encrypted ZIP before sending',
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                        value: widget.queue.zipProtectEnabled,
                        onChanged: (v) async {
                          setState(() => widget.queue.zipProtectEnabled = v);
                          widget.onQueueUpdated(widget.queue);
                          try {
                            await R2Service(userId: widget.userId).saveQueue(widget.queue);
                          } catch (_) {}
                        },
                      ),
                      if (widget.queue.zipProtectEnabled) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _zipPassCtrl,
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'ZIP Password',
                                  hintText: 'Enter secret password for AES-256 ZIP',
                                  prefixIcon: Icon(Icons.vpn_key_outlined, size: 18),
                                ),
                                onChanged: (v) {
                                  widget.queue.zipPassword = v.trim();
                                  widget.onQueueUpdated(widget.queue);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () async {
                                widget.queue.zipPassword = _zipPassCtrl.text.trim();
                                widget.onQueueUpdated(widget.queue);
                                try {
                                  await R2Service(userId: widget.userId).saveQueue(widget.queue);
                                  if (mounted) showMsg(context, 'ZIP password saved.');
                                } catch (e) {
                                  if (mounted) showMsg(context, 'Save failed: $e', error: true);
                                }
                              },
                              child: const Text('Save'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],
                    ],
                  ),
                ),

                if (widget.queue.files.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Selected to send: ${widget.queue.files.where((f) => f.selected).length} / ${widget.queue.files.length}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.primary),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _setAllSelected(true),
                        child: const Text('Select All', style: TextStyle(fontSize: 12)),
                      ),
                      TextButton(
                        onPressed: () => _setAllSelected(false),
                        child: const Text('Deselect All', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                        TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: 'Search queued files...',
                            prefixIcon: const Icon(Icons.search, size: 19),
                            isDense: true,
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close, size: 17),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (widget.queue.files.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: Text(
                              'No files queued yet. Drag & drop or pick files above.',
                              style: TextStyle(color: muted),
                            ),
                          ),
                        )
                      else
                        ...widget.queue.files.where((f) => _searchQuery.isEmpty || f.name.toLowerCase().contains(_searchQuery)).map((f) {
                          final badgeColor = f.isDriveLink ? okColor : cs.primary;
                          final displayName = f.name.split('/').last;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: cs.outline),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Checkbox(
                                      value: f.selected,
                                      visualDensity: VisualDensity.compact,
                                      onChanged: (v) async {
                                        setState(() => f.selected = v ?? true);
                                        widget.onQueueUpdated(widget.queue);
                                        try {
                                          await R2Service(userId: widget.userId).saveQueue(widget.queue);
                                        } catch (_) {}
                                      },
                                    ),
                                    const SizedBox(width: 4),
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: badgeColor.withOpacity(0.14),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        f.isDriveLink
                                            ? Icons.add_to_drive_rounded
                                            : Icons.attach_file_rounded,
                                        size: 20,
                                        color: badgeColor,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(6),
                                        onTap: () => showFilePreviewDialog(
                                          context,
                                          file: f,
                                          recipientSummary: f.targetEmails.isEmpty
                                              ? (widget.queue.to.isEmpty
                                                  ? 'Default To'
                                                  : widget.queue.to.join(', '))
                                              : f.targetEmails.join(', '),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              cleanPreviewFileName(f.name),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                          Text(
                                            '${f.formattedSize} · ${f.isDriveLink ? "Google Drive Link" : "Gmail Attachment"} · Tap to preview',
                                            style: TextStyle(fontSize: 11.5, color: muted),
                                          ),
                                        ],
                                      ),
                                      ),
                                    ),
                                    _sendingSingleKey == f.name
                                        ? const Padding(
                                            padding: EdgeInsets.symmetric(horizontal: 10),
                                            child: SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            ),
                                          )
                                        : IconButton(
                                            tooltip: 'Instant Send this file',
                                            icon: Icon(Icons.bolt_rounded, color: okColor, size: 21),
                                            onPressed: _sendingSingleKey != null
                                                ? null
                                                : () => _sendSingleFileNow(f),
                                          ),
                                    IconButton(
                                      tooltip: 'Preview file',
                                      icon: Icon(Icons.visibility_outlined, color: cs.primary, size: 20),
                                      onPressed: () => showFilePreviewDialog(
                                        context,
                                        file: f,
                                        recipientSummary: f.targetEmails.isEmpty
                                            ? (widget.queue.to.isEmpty ? 'Default To' : widget.queue.to.join(', '))
                                            : f.targetEmails.join(', '),
                                      ),
                                    ),
                                    _downloadingKey == f.name
                                        ? Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 10),
                                            child: SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.2,
                                                value: _downloadProgress > 0 ? _downloadProgress : null,
                                              ),
                                            ),
                                          )
                                        : IconButton(
                                            tooltip: 'Download to folder',
                                            icon: Icon(Icons.download_rounded, color: cs.primary, size: 20),
                                            onPressed: _downloadingKey != null ? null : () => _downloadFile(f),
                                          ),
                                    IconButton(
                                      tooltip: 'Remove from storage',
                                      icon: Icon(Icons.delete_outline, color: cs.error, size: 20),
                                      onPressed: () => _removeFile(f),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                if (widget.queue.to.isEmpty)
                                  Text(
                                    'Add "To" emails in Compose Mail to assign this file per recipient',
                                    style: TextStyle(fontSize: 11, color: muted),
                                  )
                                else
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      FilterChip(
                                        label: const Text('All Mail', style: TextStyle(fontSize: 11)),
                                        selected: f.targetEmails.isEmpty,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (_) {
                                          setState(() => f.targetEmails.clear());
                                          widget.onQueueUpdated(widget.queue);
                                        },
                                      ),
                                      ...widget.queue.to.map((email) {
                                        final selected = f.targetEmails.contains(email);
                                        return FilterChip(
                                          label: Text(email, style: const TextStyle(fontSize: 11)),
                                          selected: selected,
                                          visualDensity: VisualDensity.compact,
                                          onSelected: (v) {
                                            setState(() {
                                              if (v) {
                                                if (!f.targetEmails.contains(email)) {
                                                  f.targetEmails.add(email);
                                                }
                                              } else {
                                                f.targetEmails.remove(email);
                                              }
                                            });
                                            widget.onQueueUpdated(widget.queue);
                                          },
                                        );
                                      }),
                                    ],
                                  ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
