import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/ai_writer_service.dart';
import '../services/github_service.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/file_preview_dialog.dart';

class ComposePanel extends StatefulWidget {
  final AppSettings settings;
  final String userId;
  final EmailQueue queue;
  final UserSchedule schedule;
  final List<SavedContact> contacts;
  final List<SavedCampaign> campaigns;
  final ValueChanged<List<SavedCampaign>> onCampaignsUpdated;
  final ValueChanged<EmailQueue> onQueueUpdated;
  final ValueChanged<UserSchedule> onScheduleUpdated;
  final Future<void> Function() onRefreshRequested;
  final VoidCallback onOpenFileQueue;
  final VoidCallback onOpenSchedule;

  const ComposePanel({
    super.key,
    required this.settings,
    required this.userId,
    required this.queue,
    required this.schedule,
    required this.contacts,
    required this.campaigns,
    required this.onCampaignsUpdated,
    required this.onQueueUpdated,
    required this.onScheduleUpdated,
    required this.onRefreshRequested,
    required this.onOpenFileQueue,
    required this.onOpenSchedule,
  });

  @override
  State<ComposePanel> createState() => _ComposePanelState();
}

class _ComposePanelState extends State<ComposePanel> {
  late TextEditingController _senderNameCtrl;
  late TextEditingController _subjectCtrl;
  late TextEditingController _bodyCtrl;
  late TextEditingController _sigCtrl;
  final TextEditingController _toCtrl = TextEditingController();
  final TextEditingController _ccCtrl = TextEditingController();
  final TextEditingController _bccCtrl = TextEditingController();

  bool _saving = false;
  bool _sendingNow = false;

  @override
  void initState() {
    super.initState();
    _senderNameCtrl = TextEditingController(text: widget.queue.senderName);
    _subjectCtrl = TextEditingController(text: widget.queue.subject);
    _bodyCtrl = TextEditingController(text: widget.queue.body);
    _sigCtrl = TextEditingController(text: widget.queue.signature);
  }

  @override
  void didUpdateWidget(covariant ComposePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.queue != widget.queue) {
      _senderNameCtrl.text = widget.queue.senderName;
      _subjectCtrl.text = widget.queue.subject;
      _bodyCtrl.text = widget.queue.body;
      _sigCtrl.text = widget.queue.signature;
    }
  }

  @override
  void dispose() {
    _senderNameCtrl.dispose();
    _subjectCtrl.dispose();
    _bodyCtrl.dispose();
    _sigCtrl.dispose();
    _toCtrl.dispose();
    _ccCtrl.dispose();
    _bccCtrl.dispose();
    super.dispose();
  }

  String _cleanQueueFileName(String raw) {
    final base = raw.split('/').last;
    return base.replaceFirst(RegExp(r'^\d{10,}_'), '');
  }

  String _formatSelectedBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<void> _setAllQueueFilesSelected(bool value) async {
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

  Future<void> _toggleQueueFileSelected(QueuedFile f, bool value) async {
    setState(() => f.selected = value);
    widget.onQueueUpdated(widget.queue);
    try {
      await R2Service(userId: widget.userId).saveQueue(widget.queue);
    } catch (_) {}
  }

  void _addEmail(List<String> target, TextEditingController ctrl) {
    final val = ctrl.text.trim();
    if (val.isEmpty || !val.contains('@')) return;
    if (!target.contains(val)) {
      setState(() => target.add(val));
      widget.onQueueUpdated(widget.queue);
    }
    ctrl.clear();
  }

  Future<void> _pickContactFor(List<String> target, String label) async {
    if (widget.contacts.isEmpty) {
      showMsg(context, 'No saved contacts yet. Add some in the Contacts tab.');
      return;
    }
    final groups = widget.contacts
        .map((c) => c.group.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Add Saved Contact or Group to $label',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (groups.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: groups.map((g) {
                    final members = widget.contacts
                        .where((c) => c.group.trim() == g)
                        .toList();
                    return ActionChip(
                      avatar: const Icon(Icons.groups_outlined, size: 16),
                      label: Text('+ $g (${members.length})',
                          style: const TextStyle(fontSize: 12)),
                      onPressed: () {
                        int added = 0;
                        setState(() {
                          for (final c in members) {
                            if (!target.contains(c.email)) {
                              target.add(c.email);
                              added++;
                            }
                          }
                        });
                        widget.onQueueUpdated(widget.queue);
                        Navigator.pop(ctx);
                        showMsg(context, 'Added $added contact(s) from "$g" to $label.');
                      },
                    );
                  }).toList(),
                ),
              ),
            ],
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.contacts.length,
                itemBuilder: (_, i) {
                  final c = widget.contacts[i];
                  final already = target.contains(c.email);
                  return ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(c.name.isEmpty ? c.email : c.name),
                    subtitle: Text(c.email),
                    trailing: already
                        ? const Icon(Icons.check, color: Colors.green)
                        : const Icon(Icons.add),
                    onTap: () {
                      if (!already) {
                        setState(() => target.add(c.email));
                        widget.onQueueUpdated(widget.queue);
                      }
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _saveQueueToGitHub() async {
    widget.queue.senderName = _senderNameCtrl.text.trim();
    widget.queue.subject = _subjectCtrl.text.trim();
    widget.queue.body = _bodyCtrl.text;
    widget.queue.signature = _sigCtrl.text;

    setState(() => _saving = true);
    try {
      await R2Service(userId: widget.userId).saveQueue(widget.queue);
      if (mounted) showMsg(context, 'Email draft saved to Cloud Storage.');
      return true;
    } catch (e) {
      if (mounted) showMsg(context, 'Save failed: $e', error: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendNow() async {
    if (!widget.settings.isGitHubConfigured) {
      showMsg(context, 'Configure GitHub Repo & Token in Settings first.', error: true);
      return;
    }
    final saved = await _saveQueueToGitHub();
    if (!saved) return;

    setState(() => _sendingNow = true);
    try {
      await GitHubService(widget.settings).triggerSendNow(userId: widget.userId);
      if (mounted) {
        showMsg(context, 'GitHub Action triggered! Mail will send in ~30–60s.');
      }
      await widget.onRefreshRequested();
    } catch (e) {
      if (mounted) showMsg(context, 'Trigger failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _sendingNow = false);
    }
  }

  void _showEmailPreview() {
    final subject = _subjectCtrl.text.trim().isEmpty
        ? 'Daily Automated Delivery'
        : _subjectCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    final sig = _sigCtrl.text.trim();
    final isHtml = widget.queue.useHtmlEmail;
    final themeKey = widget.queue.emailTheme;
    final isDarkTheme = themeKey == 'dark';
    final isCorpTheme = themeKey == 'corporate';
    final cardBg = isDarkTheme ? const Color(0xFF181A20) : Colors.white;
    final cardBorder = isDarkTheme ? const Color(0xFF2D313D) : const Color(0xFFE5E7EB);
    final headerBg = isDarkTheme
        ? const Color(0xFF232734)
        : (isCorpTheme ? Colors.white : const Color(0xFF4A5FD0));
    final headerFg = isCorpTheme ? const Color(0xFF0F172A) : Colors.white;
    final bodyFg = isDarkTheme ? const Color(0xFFE5E7EB) : const Color(0xFF1F2937);
    final sigFg = isDarkTheme ? const Color(0xFF9CA3AF) : const Color(0xFF4B5563);
    final accentColor = isDarkTheme
        ? const Color(0xFF5B7CFA)
        : (isCorpTheme ? const Color(0xFF0F172A) : const Color(0xFF4A5FD0));
    final driveCardBg = isDarkTheme
        ? const Color(0xFF222530)
        : (isCorpTheme ? const Color(0xFFF8FAFC) : const Color(0xFFF4F6FF));
    final driveCardBorder = isDarkTheme
        ? const Color(0xFF323746)
        : (isCorpTheme ? const Color(0xFFE2E8F0) : const Color(0xFFDBE2FF));

    // Simulate the exact 18 MB cumulative Gmail attachment budget used by gmail-automation.yml
    const maxAttachBytes = 18 * 1024 * 1024;
    int runningBytes = 0;
    final directAttachments = <QueuedFile>[];
    final driveFiles = <QueuedFile>[];
    for (final f in widget.queue.files) {
      if (f.sizeBytes <= maxAttachBytes && (runningBytes + f.sizeBytes) <= maxAttachBytes) {
        directAttachments.add(f);
        runningBytes += f.sizeBytes;
      } else {
        driveFiles.add(f);
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 720),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Modal Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    const Icon(Icons.visibility_outlined, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isHtml ? 'Live HTML Email Preview' : 'Plain Text Email Preview',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Recipient Metadata Strip
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_senderNameCtrl.text.trim().isNotEmpty)
                      Text('From: ${_senderNameCtrl.text.trim()}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(
                      'To: ${widget.queue.to.isEmpty ? "(No recipient added)" : widget.queue.to.join(", ")}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    if (widget.queue.cc.isNotEmpty)
                      Text('CC: ${widget.queue.cc.join(", ")}',
                          style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                    if (widget.queue.bcc.isNotEmpty)
                      Text('BCC: ${widget.queue.bcc.join(", ")}',
                          style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Email Client Canvas
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: isHtml
                      ? Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: cardBorder),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: headerBg,
                                  border: isCorpTheme ? Border(top: BorderSide(color: accentColor, width: 4), bottom: BorderSide(color: cardBorder)) : null,
                                ),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 14),
                                child: Text(
                                  subject,
                                  style: TextStyle(
                                    color: headerFg,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      body.isEmpty ? '(Empty email body)' : body,
                                      style: TextStyle(
                                        color: bodyFg,
                                        fontSize: 14,
                                        height: 1.6,
                                      ),
                                    ),
                                    if (driveFiles.isNotEmpty) ...[
                                      const SizedBox(height: 20),
                                      Text(
                                        'GMAIL ATTACHMENT CHIPS (>18 MB DIRECT DOWNLOAD)',
                                        style: TextStyle(
                                          color: accentColor,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      ...driveFiles.map((f) {
                                        final clean = f.name.split('/').last;
                                        return Container(
                                          margin: const EdgeInsets.only(bottom: 8),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 10),
                                          decoration: BoxDecoration(
                                            color: driveCardBg,
                                            borderRadius: BorderRadius.circular(8),
                                            border: Border.all(color: driveCardBorder),
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '$clean (${f.formattedSize})',
                                                  style: TextStyle(
                                                    color: bodyFg,
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 10, vertical: 5),
                                                decoration: BoxDecoration(
                                                  color: accentColor,
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: const Text(
                                                  'Download',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      }),
                                    ],
                                    if (sig.isNotEmpty) ...[
                                      const SizedBox(height: 20),
                                      Divider(color: cardBorder),
                                      const SizedBox(height: 10),
                                      Text(
                                        sig,
                                        style: TextStyle(
                                          color: sigFg,
                                          fontSize: 12.5,
                                          height: 1.55,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      : Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: Theme.of(ctx).colorScheme.outline),
                          ),
                          child: Text(
                            '$body${driveFiles.isNotEmpty ? "\n\n--- Large Files (Google Drive Links) ---\n${driveFiles.map((f) => "- ${f.name.split('/').last} (${f.formattedSize}): https://drive.google.com/...").join("\n")}" : ""}${sig.isNotEmpty ? "\n\n--\n$sig" : ""}',
                            style: const TextStyle(fontSize: 13.5, height: 1.55),
                          ),
                        ),
                ),
              ),
              if (directAttachments.isNotEmpty) ...[
                const Divider(height: 1),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Direct Gmail Attachments (${directAttachments.length})',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: directAttachments
                            .map((f) => Chip(
                                  avatar: const Icon(Icons.attach_file, size: 14),
                                  label: Text(
                                    '${f.name.split('/').last} (${f.formattedSize})',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _recipientField({
    required String label,
    required List<String> list,
    required TextEditingController ctrl,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _pickContactFor(list, label),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
              label: const Text('Contacts', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (list.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: list
                .map(
                  (email) => InputChip(
                    label: Text(email, style: const TextStyle(fontSize: 12)),
                    onDeleted: () {
                      setState(() => list.remove(email));
                      widget.onQueueUpdated(widget.queue);
                    },
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: ctrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  hintText: 'Add $label email...',
                  isDense: true,
                ),
                onSubmitted: (_) => _addEmail(list, ctrl),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _addEmail(list, ctrl),
              child: const Text('Add'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _scheduleThisMail() async {
    _syncToQueue();
    if (widget.queue.to.isEmpty) {
      showMsg(context, 'Add at least one "To" email first.', error: true);
      return;
    }
    if (!widget.settings.isGitHubConfigured) {
      showMsg(context, 'Connect GitHub Repo in Settings first.', error: true);
      return;
    }

    final selectedFiles = widget.queue.files.where((f) => f.selected).toList();
    final now = DateTime.now();
    bool isOneTime = false;
    DateTime pickedDate = DateTime(now.year, now.month, now.day);
    TimeOfDay pickedTime = TimeOfDay.fromDateTime(now.add(const Duration(minutes: 30)));

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final dateStr =
              '${pickedDate.year.toString().padLeft(4, '0')}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}';
          final timeStr =
              '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}';
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.schedule_send_rounded, size: 20),
                SizedBox(width: 8),
                Text('Schedule This Mail',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: cs.outline.withOpacity(0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'To: ${widget.queue.to.join(", ")}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Subject: ${widget.queue.subject.isEmpty ? "(No subject)" : widget.queue.subject}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            selectedFiles.isEmpty
                                ? 'Files: Text only (no files selected)'
                                : 'Files (${selectedFiles.length}): ${selectedFiles.map((f) => _cleanQueueFileName(f.name)).join(", ")}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: cs.primary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Daily Time'),
                          selected: !isOneTime,
                          onSelected: (_) => setDlg(() => isOneTime = false),
                        ),
                        ChoiceChip(
                          label: const Text('One-Time Date'),
                          selected: isOneTime,
                          onSelected: (_) => setDlg(() => isOneTime = true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (isOneTime)
                          OutlinedButton.icon(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: pickedDate,
                                firstDate: DateTime(now.year, now.month, now.day),
                                lastDate: DateTime(now.year + 3),
                              );
                              if (d != null) setDlg(() => pickedDate = d);
                            },
                            icon: const Icon(Icons.event_rounded, size: 17),
                            label: Text(dateStr),
                          ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final t = await showTimePicker(
                              context: ctx,
                              initialTime: pickedTime,
                            );
                            if (t != null) setDlg(() => pickedTime = t);
                          },
                          icon: const Icon(Icons.access_time_rounded, size: 17),
                          label: Text('$timeStr (${widget.schedule.timezone})'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Save to Schedule'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;

    final dateStr =
        '${pickedDate.year.toString().padLeft(4, '0')}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}';
    final timeStr =
        '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}';
    final fileKeys = selectedFiles.map((f) => f.name).toList();

    setState(() => _saving = true);
    try {
      widget.schedule.enabled = true;
      widget.schedule.githubOwner = widget.settings.githubOwner.trim();
      widget.schedule.githubRepo = widget.settings.githubRepo.trim();
      widget.schedule.githubBranch = widget.settings.githubBranch.trim();
      widget.schedule.githubToken = widget.settings.githubToken.trim();

      if (isOneTime) {
        widget.schedule.oneTimeSchedules.add(
          OneTimeSchedule(
            id: '${dateStr}_${timeStr}_${DateTime.now().millisecondsSinceEpoch}',
            date: dateStr,
            time: timeStr,
            recipients: List<String>.from(widget.queue.to),
            subject: widget.queue.subject,
            body: widget.queue.body,
            files: fileKeys,
          ),
        );
        widget.schedule.oneTimeSchedules.sort(
          (a, b) => '${a.date} ${a.time}'.compareTo('${b.date} ${b.time}'),
        );
      } else {
        if (!widget.schedule.times.contains(timeStr)) {
          widget.schedule.times.add(timeStr);
          widget.schedule.times.sort();
        }
        widget.schedule.slotTargets[timeStr] = List<String>.from(widget.queue.to);
        widget.schedule.slotMessages[timeStr] = SlotMessage(
          subject: widget.queue.subject,
          body: widget.queue.body,
        );
        if (fileKeys.isNotEmpty) {
          widget.schedule.slotFiles[timeStr] = fileKeys;
        } else {
          widget.schedule.slotFiles.remove(timeStr);
        }
      }

      final r2 = R2Service(userId: widget.userId);
      await r2.saveQueue(widget.queue);
      await r2.saveSchedule(widget.schedule);
      widget.onQueueUpdated(widget.queue);
      widget.onScheduleUpdated(widget.schedule);

      if (mounted) {
        showMsg(
          context,
          isOneTime
              ? 'Scheduled for $dateStr · $timeStr! Opening Schedule tab...'
              : 'Scheduled daily at $timeStr! Opening Schedule tab...',
        );
        widget.onOpenSchedule();
      }
    } catch (e) {
      if (mounted) showMsg(context, 'Schedule failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _syncToQueue() {
    widget.queue.senderName = _senderNameCtrl.text.trim();
    widget.queue.subject = _subjectCtrl.text.trim();
    widget.queue.body = _bodyCtrl.text;
    widget.queue.signature = _sigCtrl.text;
    widget.queue.deleteR2AfterSend = false;
  }

  Future<void> _saveAsPreset() async {
    _syncToQueue();
    final nameCtrl = TextEditingController();
    final selectedFiles = widget.queue.files.where((f) => f.selected).map((f) => f.name).toList();
    final presetName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Mail Preset', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saves your HTML theme, subject, body, ${widget.queue.to.length} recipient(s), and ${selectedFiles.length} selected file(s) so you can load or schedule them anytime.',
              style: const TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Preset Name',
                hintText: 'e.g. Client A Monthly HTML',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              final n = nameCtrl.text.trim();
              if (n.isNotEmpty) Navigator.pop(ctx, n);
            },
            child: const Text('Save Preset'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (presetName == null || !mounted) return;

    final item = SavedCampaign(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: presetName,
      senderName: widget.queue.senderName,
      subject: widget.queue.subject,
      body: widget.queue.body,
      signature: widget.queue.signature,
      useHtmlEmail: widget.queue.useHtmlEmail,
      emailTheme: widget.queue.emailTheme,
      to: List<String>.from(widget.queue.to),
      cc: List<String>.from(widget.queue.cc),
      bcc: List<String>.from(widget.queue.bcc),
      fileNames: selectedFiles,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );

    final updated = [item, ...widget.campaigns];
    widget.onCampaignsUpdated(updated);
    try {
      await R2Service(userId: widget.userId).saveCampaigns(updated);
      if (mounted) showMsg(context, 'Saved preset "$presetName"!');
    } catch (e) {
      if (mounted) showMsg(context, 'Preset save failed: $e', error: true);
    }
  }

  Future<void> _applyPreset(SavedCampaign c) async {
    setState(() {
      _senderNameCtrl.text = c.senderName;
      _subjectCtrl.text = c.subject;
      _bodyCtrl.text = c.body;
      _sigCtrl.text = c.signature;
      widget.queue.senderName = c.senderName;
      widget.queue.subject = c.subject;
      widget.queue.body = c.body;
      widget.queue.signature = c.signature;
      widget.queue.useHtmlEmail = c.useHtmlEmail;
      widget.queue.emailTheme = c.emailTheme;
      widget.queue.to = List<String>.from(c.to);
      widget.queue.cc = List<String>.from(c.cc);
      widget.queue.bcc = List<String>.from(c.bcc);
      if (c.fileNames.isNotEmpty) {
        final targetSet = c.fileNames.toSet();
        for (final f in widget.queue.files) {
          f.selected = targetSet.contains(f.name);
        }
      }
    });
    widget.onQueueUpdated(widget.queue);
    try {
      await R2Service(userId: widget.userId).saveQueue(widget.queue);
      if (mounted) showMsg(context, 'Loaded "${c.name}" (HTML, Contacts & Selected Files)!');
    } catch (_) {}
  }

  Future<void> _showAiWriterDialog() async {
    final topicCtrl = TextEditingController();
    String lang = widget.settings.reportLang == 'en' ? 'en' : 'bn';
    String tone = 'Professional';
    bool polishMode = _bodyCtrl.text.trim().isNotEmpty;
    bool generating = false;
    String? errorMsg;

    final result = await showDialog<AiDraftResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 20),
              SizedBox(width: 8),
              Text('Write with AI', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ],
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: topicCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: polishMode
                          ? 'Optional instructions (e.g. make it shorter)'
                          : 'What should this email say?',
                      hintText: lang == 'bn'
                          ? 'যেমন: ক্লায়েন্টকে এই মাসের রিপোর্ট ফাইল পাঠানো'
                          : 'e.g. Send monthly design deliverables to client politely',
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Language', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'en', label: Text('English')),
                      ButtonSegment(value: 'bn', label: Text('বাংলা')),
                    ],
                    selected: {lang},
                    onSelectionChanged: (s) => setDlg(() => lang = s.first),
                  ),
                  const SizedBox(height: 14),
                  const Text('Tone', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: ['Professional', 'Friendly', 'Formal', 'Short'].map((t) {
                      return ChoiceChip(
                        label: Text(t, style: const TextStyle(fontSize: 12)),
                        selected: tone == t,
                        onSelected: (_) => setDlg(() => tone = t),
                      );
                    }).toList(),
                  ),
                  if (_bodyCtrl.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Polish current draft', style: TextStyle(fontSize: 13)),
                      value: polishMode,
                      onChanged: (v) => setDlg(() => polishMode = v),
                    ),
                  ],
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMsg!,
                      style: TextStyle(
                        color: Theme.of(ctx).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: generating ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: generating
                  ? null
                  : () async {
                      if (!polishMode && topicCtrl.text.trim().isEmpty) {
                        setDlg(() => errorMsg = 'Please enter a short topic first.');
                        return;
                      }
                      setDlg(() {
                        generating = true;
                        errorMsg = null;
                      });
                      try {
                        final res = await AiWriterService().generateEmail(
                          topic: topicCtrl.text,
                          language: lang,
                          tone: tone,
                          existingDraft: _bodyCtrl.text,
                          polishMode: polishMode,
                          userApiKey: widget.settings.geminiApiKey,
                        );
                        if (ctx.mounted) Navigator.pop(ctx, res);
                      } catch (e) {
                        setDlg(() {
                          generating = false;
                          errorMsg = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              icon: generating
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 16),
              label: Text(generating ? 'Writing...' : 'Generate'),
            ),
          ],
        ),
      ),
    );
    topicCtrl.dispose();

    if (result != null && mounted) {
      setState(() {
        if (result.subject.isNotEmpty) _subjectCtrl.text = result.subject;
        if (result.body.isNotEmpty) _bodyCtrl.text = result.body;
      });
      showMsg(context, 'AI draft applied to Subject & Body!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final night = Theme.of(context).brightness == Brightness.dark;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Email Details & Recipients',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _saveAsPreset,
                              icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                              label: const Text('Save HTML + Contacts + Files Preset', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                          if (widget.campaigns.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            PopupMenuButton<SavedCampaign>(
                              tooltip: 'Load Saved Preset',
                              onSelected: _applyPreset,
                              itemBuilder: (_) => widget.campaigns
                                  .map((c) => PopupMenuItem(
                                        value: c,
                                        child: Text('${c.name} (${c.to.length} mail · ${c.fileNames.length} files)',
                                            style: const TextStyle(fontSize: 12.5)),
                                      ))
                                  .toList(),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Theme.of(context).colorScheme.outline),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.folder_special_outlined, size: 17),
                                    SizedBox(width: 6),
                                    Text('Load Preset', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                      _recipientField(label: 'To', list: widget.queue.to, ctrl: _toCtrl),
                      const SizedBox(height: 12),
                      _recipientField(label: 'CC', list: widget.queue.cc, ctrl: _ccCtrl),
                      const SizedBox(height: 12),
                      _recipientField(label: 'BCC', list: widget.queue.bcc, ctrl: _bccCtrl),
                      const SizedBox(height: 18),
                      const Text('Sender Display Name',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _senderNameCtrl,
                        decoration: const InputDecoration(hintText: 'e.g. Meta Monjurul'),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Subject',
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          FilledButton.tonalIcon(
                            onPressed: _showAiWriterDialog,
                            icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                            label: const Text('Write with AI', style: TextStyle(fontSize: 12)),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _subjectCtrl,
                        decoration: const InputDecoration(hintText: 'Daily Automated Delivery'),
                      ),
                      const SizedBox(height: 14),
                      const Text('Message Body',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _bodyCtrl,
                        maxLines: 5,
                        decoration: const InputDecoration(hintText: 'Write your email body...'),
                      ),
                      const SizedBox(height: 14),
                      const Text('Email Signature',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _sigCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: 'Best regards,\nMeta Monjurul',
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Send as Formatted HTML Email',
                            style: TextStyle(fontSize: 13.5)),
                        subtitle: const Text(
                            'Includes clean HTML card layout, styled Drive buttons & signature',
                            style: TextStyle(fontSize: 11.5)),
                        value: widget.queue.useHtmlEmail,
                        onChanged: (v) {
                          setState(() => widget.queue.useHtmlEmail = v);
                          widget.onQueueUpdated(widget.queue);
                        },
                      ),
                      if (widget.queue.useHtmlEmail) ...[
                        const SizedBox(height: 4),
                        const Text('HTML Email Theme',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Indigo Modern', style: TextStyle(fontSize: 12)),
                              selected: widget.queue.emailTheme == 'indigo',
                              onSelected: (_) {
                                setState(() => widget.queue.emailTheme = 'indigo');
                                widget.onQueueUpdated(widget.queue);
                              },
                            ),
                            ChoiceChip(
                              label: const Text('Minimal Corporate', style: TextStyle(fontSize: 12)),
                              selected: widget.queue.emailTheme == 'corporate',
                              onSelected: (_) {
                                setState(() => widget.queue.emailTheme = 'corporate');
                                widget.onQueueUpdated(widget.queue);
                              },
                            ),
                            ChoiceChip(
                              label: const Text('Dark Creative', style: TextStyle(fontSize: 12)),
                              selected: widget.queue.emailTheme == 'dark',
                              onSelected: (_) {
                                setState(() => widget.queue.emailTheme = 'dark');
                                widget.onQueueUpdated(widget.queue);
                              },
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final totalFiles = widget.queue.files.length;
                          final selectedFiles =
                              widget.queue.files.where((f) => f.selected).toList();
                          final selectedBytes = selectedFiles.fold<int>(
                              0, (sum, f) => sum + f.sizeBytes);
                          final allSelected =
                              totalFiles > 0 && selectedFiles.length == totalFiles;
                          final String modeSubtitle;
                          if (totalFiles == 0) {
                            modeSubtitle =
                                'No files in queue yet · Tap Open Queue to upload';
                          } else if (selectedFiles.isEmpty) {
                            modeSubtitle =
                                'No files selected · Email will send without attachments';
                          } else {
                            final mode = selectedBytes > 18 * 1024 * 1024
                                ? 'Google Drive Link'
                                : 'Gmail Attach';
                            modeSubtitle =
                                'Selected: ${_formatSelectedBytes(selectedBytes)} · $mode';
                          }
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: cs.outline),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Icon(Icons.attach_file_rounded,
                                          color: cs.primary, size: 20),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Attach from File Queue (${selectedFiles.length} / $totalFiles)',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            modeSubtitle,
                                            style: TextStyle(
                                                fontSize: 11.5, color: muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    if (totalFiles > 0)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () =>
                                            _setAllQueueFilesSelected(
                                                !allSelected),
                                        child: Text(allSelected
                                            ? 'Deselect All'
                                            : 'Select All'),
                                      ),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 4),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: widget.onOpenFileQueue,
                                      child: const Text('Open Queue'),
                                    ),
                                  ],
                                ),
                                if (totalFiles > 0) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: widget.queue.files.map((f) {
                                      final cleanName =
                                          _cleanQueueFileName(f.name);
                                      return InputChip(
                                        selected: f.selected,
                                        showCheckmark: true,
                                        avatar: f.selected
                                            ? null
                                            : Icon(
                                                fileTypeIcon(f.name),
                                                size: 15,
                                                color: muted,
                                              ),
                                        label: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                              maxWidth: 200),
                                          child: Text(
                                            '$cleanName (${f.formattedSize})',
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                const TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        deleteIcon: Icon(
                                          Icons.visibility_outlined,
                                          size: 16,
                                          color: cs.primary,
                                        ),
                                        deleteButtonTooltipMessage:
                                            'Preview $cleanName',
                                        onDeleted: () => showFilePreviewDialog(
                                          context,
                                          file: f,
                                          recipientSummary: widget.queue.to.isEmpty
                                              ? null
                                              : widget.queue.to.join(', '),
                                        ),
                                        onSelected: (v) =>
                                            _toggleQueueFileSelected(f, v),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Anti-Spam Drip Delay (Bulk Safe Mode)',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          widget.queue.dripDelayEnabled
                              ? 'Adds ~${widget.queue.dripDelaySeconds}s random delay between individual emails to protect deliverability'
                              : 'Send immediately without delay between recipients',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: widget.queue.dripDelayEnabled,
                        onChanged: (v) {
                          setState(() => widget.queue.dripDelayEnabled = v);
                          widget.onQueueUpdated(widget.queue);
                        },
                      ),
                      if (widget.queue.dripDelayEnabled)
                        Row(
                          children: [
                            const SizedBox(width: 4),
                            Text('Delay: ${widget.queue.dripDelaySeconds}s',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            Expanded(
                              child: Slider(
                                value: widget.queue.dripDelaySeconds.clamp(3, 15).toDouble(),
                                min: 3,
                                max: 15,
                                divisions: 12,
                                label: '${widget.queue.dripDelaySeconds}s',
                                onChanged: (v) {
                                  setState(() => widget.queue.dripDelaySeconds = v.round());
                                  widget.onQueueUpdated(widget.queue);
                                },
                              ),
                            ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Clear file queue after send',
                            style: TextStyle(fontSize: 13.5)),
                        value: widget.queue.clearQueueAfterSend,
                        onChanged: (v) {
                          setState(() => widget.queue.clearQueueAfterSend = v);
                          widget.onQueueUpdated(widget.queue);
                        },
                      ),

                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _showEmailPreview,
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Preview Email'),
                  ),
                  OutlinedButton.icon(
                    onPressed: (_saving || _sendingNow) ? null : _saveQueueToGitHub,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: const Text('Save Draft'),
                  ),
                  OutlinedButton.icon(
                    onPressed: (_saving || _sendingNow) ? null : _scheduleThisMail,
                    icon: const Icon(Icons.schedule_send_rounded),
                    label: const Text('Schedule Send'),
                  ),
                  ElevatedButton.icon(
                    onPressed: (_saving || _sendingNow) ? null : _sendNow,
                    icon: _sendingNow
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded),
                    label: const Text('Send Now'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
