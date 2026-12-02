import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import '../widgets/file_preview_dialog.dart';

class SchedulePanel extends StatefulWidget {
  final AppSettings settings;
  final String userId;
  final UserSchedule schedule;
  final List<SavedContact> contacts;
  final EmailQueue queue;
  final List<SavedCampaign> campaigns;
  final ValueChanged<UserSchedule> onScheduleUpdated;

  const SchedulePanel({
    super.key,
    required this.settings,
    required this.userId,
    required this.schedule,
    required this.contacts,
    required this.queue,
    required this.campaigns,
    required this.onScheduleUpdated,
  });

  @override
  State<SchedulePanel> createState() => _SchedulePanelState();
}

class _SchedulePanelState extends State<SchedulePanel> {
  bool _saving = false;
  Timer? _countdownTimer;
  DateTime _now = DateTime.now();

  static const _timezoneLabels = <String, String>{
    'Asia/Dhaka': 'Asia/Dhaka (Bangladesh · +06:00)',
    'UTC': 'UTC (+00:00)',
    'Asia/Kolkata': 'Asia/Kolkata (+05:30)',
    'Asia/Dubai': 'Asia/Dubai (+04:00)',
    'Europe/London': 'Europe/London',
    'America/New_York': 'America/New_York',
  };

  static const _dayLabels = <int, String>{
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
    7: 'Sun',
  };

  @override
  void initState() {
    super.initState();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  List<QueuedFile> _resolveSlotFiles(
      String slot, List<String> effectiveTargets) {
    final explicitKeys = widget.schedule.slotFiles[slot] ?? const <String>[];
    if (explicitKeys.isNotEmpty) {
      final byKey = {for (final f in widget.queue.files) f.name: f};
      return explicitKeys
          .map(
              (k) => byKey[k] ?? QueuedFile(name: k, sizeBytes: 0, uploadedAt: ''))
          .toList();
    }
    return widget.queue.files.where((f) {
      if (!f.selected) return false;
      if (f.targetEmails.isEmpty || effectiveTargets.isEmpty) return true;
      return f.targetEmails.any((t) => effectiveTargets.contains(t));
    }).toList();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _cleanFileName(String raw) => cleanPreviewFileName(raw);

  String _formatDiff(Duration diff) {
    final d = diff.inDays;
    final hh = (diff.inHours % 24).toString().padLeft(2, '0');
    final mm = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final ss = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return d > 0 ? '${d}d ${hh}h ${mm}m ${ss}s' : '${hh}h ${mm}m ${ss}s';
  }

  String _slotCountdown(String slot) {
    if (!widget.schedule.enabled) return 'OFF';
    if (widget.schedule.days.isEmpty) return 'No days';
    final parts = slot.split(':');
    if (parts.length != 2) return '--:--';
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final now = _now;
    for (int offset = 0; offset <= 7; offset++) {
      final day = DateTime(now.year, now.month, now.day)
          .add(Duration(days: offset));
      if (!widget.schedule.days.contains(day.weekday)) continue;
      final cand = DateTime(day.year, day.month, day.day, h, m);
      if (cand.isAfter(now)) {
        return _formatDiff(cand.difference(now));
      }
    }
    return '--:--';
  }

  String _oneTimeCountdown(OneTimeSchedule ot) {
    if (ot.sent) return 'Sent';
    if (!widget.schedule.enabled) return 'OFF';
    final dParts = ot.date.split('-');
    final tParts = ot.time.split(':');
    if (dParts.length != 3 || tParts.length != 2) return '--:--';
    final dt = DateTime(
      int.parse(dParts[0]),
      int.parse(dParts[1]),
      int.parse(dParts[2]),
      int.parse(tParts[0]),
      int.parse(tParts[1]),
    );
    if (!dt.isAfter(_now)) return 'Due now';
    return _formatDiff(dt.difference(_now));
  }

  Widget _glassCountdownPill({
    required String timeLabel,
    required String countdownLabel,
    required Color accent,
    required bool active,
    required bool night,
  }) {
    final bgStart = active
        ? accent.withOpacity(night ? 0.24 : 0.16)
        : (night ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05));
    final bgEnd = active
        ? accent.withOpacity(night ? 0.10 : 0.06)
        : (night ? Colors.white.withOpacity(0.03) : Colors.black.withOpacity(0.02));
    final borderCol = active
        ? accent.withOpacity(night ? 0.50 : 0.42)
        : (night ? Colors.white.withOpacity(0.16) : Colors.black.withOpacity(0.12));

    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [bgStart, bgEnd],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderCol, width: 1.1),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: accent.withOpacity(night ? 0.20 : 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.access_time_filled_rounded,
                size: 14,
                color: active ? accent : (night ? AppColors.nightMuted : AppColors.dayMuted),
              ),
              const SizedBox(width: 6),
              Text(
                timeLabel,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  color: active ? accent : (night ? AppColors.nightMuted : AppColors.dayMuted),
                ),
              ),
              Container(
                width: 1,
                height: 13,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: borderCol,
              ),
              Icon(
                Icons.hourglass_bottom_rounded,
                size: 13,
                color: active ? accent : (night ? AppColors.nightMuted : AppColors.dayMuted),
              ),
              const SizedBox(width: 4),
              Text(
                countdownLabel,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                  color: active ? accent : (night ? AppColors.nightMuted : AppColors.dayMuted),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _persistScheduleChange({String? toastMessage}) async {
    widget.onScheduleUpdated(widget.schedule);
    if (widget.settings.isGitHubConfigured) {
      widget.schedule.githubOwner = widget.settings.githubOwner.trim();
      widget.schedule.githubRepo = widget.settings.githubRepo.trim();
      widget.schedule.githubBranch = widget.settings.githubBranch.trim();
      widget.schedule.githubToken = widget.settings.githubToken.trim();
    }
    try {
      await R2Service(userId: widget.userId).saveSchedule(widget.schedule);
      if (toastMessage != null && mounted) {
        showMsg(context, toastMessage);
      }
    } catch (e) {
      if (mounted) showMsg(context, 'Auto-save failed: $e', error: true);
    }
  }

  Future<void> _addTimeSlot() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null) return;
    final slot =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    if (widget.schedule.times.contains(slot)) {
      if (mounted) showMsg(context, '$slot already exists.');
      return;
    }
    setState(() {
      widget.schedule.times.add(slot);
      widget.schedule.times.sort();
    });
    _persistScheduleChange();
  }

  void _removeTimeSlot(String slot) {
    if (widget.schedule.times.length <= 1) {
      showMsg(context, 'Keep at least 1 slot (or turn Schedule OFF).',
          error: true);
      return;
    }
    setState(() {
      widget.schedule.times.remove(slot);
      widget.schedule.slotTargets.remove(slot);
      widget.schedule.slotMessages.remove(slot);
      widget.schedule.slotFiles.remove(slot);
    });
    _persistScheduleChange();
  }

  Future<void> _editSlotConfig(String slot) async {
    final existingEmails =
        widget.schedule.slotTargets[slot] ?? const <String>[];
    final existingMsg =
        widget.schedule.slotMessages[slot] ?? const SlotMessage();
    final existingFiles =
        Set<String>.from(widget.schedule.slotFiles[slot] ?? const <String>[]);
    final emailCtrl = TextEditingController(text: existingEmails.join(', '));
    final subjCtrl = TextEditingController(text: existingMsg.subject);
    final bodyCtrl = TextEditingController(text: existingMsg.body);

    final applied = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Slot $slot Settings',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.campaigns.isNotEmpty) ...[
                    const Text('Load Preset',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.campaigns.map((c) {
                        return ActionChip(
                          label: Text(c.name,
                              style: const TextStyle(fontSize: 11.5)),
                          onPressed: () {
                            setDlg(() {
                              if (c.to.isNotEmpty) {
                                emailCtrl.text = c.to.join(', ');
                              }
                              if (c.subject.isNotEmpty) {
                                subjCtrl.text = c.subject;
                              }
                              if (c.body.isNotEmpty) bodyCtrl.text = c.body;
                              existingFiles
                                ..clear()
                                ..addAll(c.fileNames);
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: emailCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'To email(s) (blank = default To)',
                      hintText: 'client1@gmail.com, client2@gmail.com',
                    ),
                  ),
                  if (widget.contacts.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: widget.contacts.take(12).map((ct) {
                        final curList = emailCtrl.text
                            .split(RegExp(r'[,;\n]+'))
                            .map((e) => e.trim())
                            .where((e) => e.isNotEmpty)
                            .toList();
                        final picked = curList.contains(ct.email);
                        return FilterChip(
                          label: Text(
                            ct.name.isNotEmpty ? ct.name : ct.email,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: picked,
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) {
                            setDlg(() {
                              if (v && !curList.contains(ct.email)) {
                                curList.add(ct.email);
                              } else if (!v) {
                                curList.remove(ct.email);
                              }
                              emailCtrl.text = curList.join(', ');
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: subjCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Custom Subject (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: bodyCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Custom Message (optional)',
                    ),
                  ),
                  if (widget.queue.files.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      existingFiles.isEmpty
                          ? 'Files: Default selected queue files'
                          : 'Files (${existingFiles.length} chosen)',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.queue.files.map((f) {
                        final fname = _cleanFileName(f.name);
                        final sel = existingFiles.contains(f.name);
                        return FilterChip(
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 200),
                            child: Text(
                              fname,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          selected: sel,
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) {
                            setDlg(() {
                              if (v) {
                                existingFiles.add(f.name);
                              } else {
                                existingFiles.remove(f.name);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (applied == true && mounted) {
      final list = emailCtrl.text
          .split(RegExp(r'[,;\n]+'))
          .map((e) => e.trim())
          .where((e) => e.contains('@'))
          .toList();
      final msg = SlotMessage(
        subject: subjCtrl.text.trim(),
        body: bodyCtrl.text.trim(),
      );
      setState(() {
        if (list.isEmpty) {
          widget.schedule.slotTargets.remove(slot);
        } else {
          widget.schedule.slotTargets[slot] = list;
        }
        if (msg.isNotEmpty) {
          widget.schedule.slotMessages[slot] = msg;
        } else {
          widget.schedule.slotMessages.remove(slot);
        }
        if (existingFiles.isEmpty) {
          widget.schedule.slotFiles.remove(slot);
        } else {
          widget.schedule.slotFiles[slot] = existingFiles.toList();
        }
      });
      _persistScheduleChange();
    }
    emailCtrl.dispose();
    subjCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _addOneTimeSchedule() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 3),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 30))),
    );
    if (pickedTime == null || !mounted) return;

    final dateStr =
        '${pickedDate.year.toString().padLeft(4, '0')}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}';
    final timeStr =
        '${pickedTime.hour.toString().padLeft(2, '0')}:${pickedTime.minute.toString().padLeft(2, '0')}';

    final emailCtrl = TextEditingController();
    final subjCtrl = TextEditingController();
    final bodyCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('One-Time ($dateStr · $timeStr)',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'To email(s) (optional)',
                    hintText: 'Blank = default To list',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: subjCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Custom Subject (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Custom Message (optional)',
                  ),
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
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final recips = emailCtrl.text
          .split(RegExp(r'[,;\n]+'))
          .map((e) => e.trim())
          .where((e) => e.contains('@'))
          .toList();
      setState(() {
        widget.schedule.oneTimeSchedules.add(
          OneTimeSchedule(
            id: '${dateStr}_${timeStr}_${DateTime.now().millisecondsSinceEpoch}',
            date: dateStr,
            time: timeStr,
            recipients: recips,
            subject: subjCtrl.text.trim(),
            body: bodyCtrl.text.trim(),
          ),
        );
        widget.schedule.oneTimeSchedules.sort(
          (a, b) => '${a.date} ${a.time}'.compareTo('${b.date} ${b.time}'),
        );
      });
      _persistScheduleChange();
    }
    emailCtrl.dispose();
    subjCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _saveSchedule() async {
    if (!widget.settings.isGitHubConfigured) {
      showMsg(context, 'Connect GitHub Repo in Settings first.', error: true);
      return;
    }
    if (widget.schedule.times.isEmpty &&
        widget.schedule.oneTimeSchedules.isEmpty) {
      showMsg(context, 'Add at least one send time.', error: true);
      return;
    }

    widget.schedule.githubOwner = widget.settings.githubOwner.trim();
    widget.schedule.githubRepo = widget.settings.githubRepo.trim();
    widget.schedule.githubBranch = widget.settings.githubBranch.trim();
    widget.schedule.githubToken = widget.settings.githubToken.trim();

    setState(() => _saving = true);
    try {
      await R2Service(userId: widget.userId).saveSchedule(widget.schedule);
      widget.onScheduleUpdated(widget.schedule);
      if (mounted) {
        showMsg(context, 'Schedule synced!');
      }
    } catch (e) {
      if (mounted) showMsg(context, 'Save failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _miniTag(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.32)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final night = Theme.of(context).brightness == Brightness.dark;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;
    final okColor = night ? AppColors.okDark : AppColors.okLight;
    final tzValue = _timezoneLabels.containsKey(widget.schedule.timezone)
        ? widget.schedule.timezone
        : 'Asia/Dhaka';

    final Color statusColor = widget.schedule.enabled ? okColor : muted;
    final String statusLabel = widget.schedule.enabled ? 'ACTIVE' : 'OFF';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. CLEAN STATUS BAR + LIVE COUNTDOWN
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Auto-Send Schedule',
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(width: 8),
                              _miniTag(statusLabel, statusColor),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: widget.schedule.enabled,
                                onChanged: (v) {
                                  setState(() => widget.schedule.enabled = v);
                                  _persistScheduleChange(
                                    toastMessage: v
                                        ? 'Auto Schedule ON'
                                        : 'Auto Schedule OFF',
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton(
                                onPressed: _saving ? null : _saveSchedule,
                                child: _saving
                                    ? const SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white),
                                      )
                                    : const Text('Save'),
                              ),
                            ],
                          ),
                        ],
                      ),

                    ],
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // 2. DAILY TIME SLOTS + DAYS + TIMEZONE
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Daily Send Times (${widget.schedule.times.length})',
                            style: const TextStyle(
                                fontSize: 14.5, fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          OutlinedButton.icon(
                            onPressed: _addTimeSlot,
                            icon: const Icon(Icons.add_alarm_rounded, size: 16),
                            label: const Text('Add Time'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Column(
                        children: widget.schedule.times.map((slot) {
                          final targets = widget.schedule.slotTargets[slot] ??
                              const <String>[];
                          final effectiveTargets = targets.isNotEmpty
                              ? targets
                              : widget.queue.to;
                          final recipientText = effectiveTargets.isEmpty
                              ? 'Default "To" list'
                              : effectiveTargets.join(', ');
                          final customMsg = widget.schedule.slotMessages[slot];
                          final effectiveSubject =
                              (customMsg != null && customMsg.subject.isNotEmpty)
                                  ? customMsg.subject
                                  : (widget.queue.subject.isNotEmpty
                                      ? widget.queue.subject
                                      : '(No subject)');
                          final resolvedFiles =
                              _resolveSlotFiles(slot, effectiveTargets);
                          final totalBytes = resolvedFiles.fold<int>(
                              0, (sum, f) => sum + f.sizeBytes);
                          final modeLabel = resolvedFiles.isEmpty
                              ? 'Text Only'
                              : (totalBytes > 18 * 1024 * 1024
                                  ? 'Drive Link · ${_formatBytes(totalBytes)}'
                                  : 'Gmail Attach · ${_formatBytes(totalBytes)}');
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color:
                                  cs.surfaceContainerHighest.withOpacity(0.45),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: cs.outline.withOpacity(0.4)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          _glassCountdownPill(
                                            timeLabel: slot,
                                            countdownLabel:
                                                _slotCountdown(slot),
                                            accent: cs.primary,
                                            active: widget.schedule.enabled,
                                            night: night,
                                          ),
                                          _miniTag(
                                            modeLabel,
                                            resolvedFiles.isEmpty
                                                ? muted
                                                : okColor,
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Customize $slot',
                                      icon: Icon(Icons.tune_rounded,
                                          size: 18, color: cs.primary),
                                      onPressed: () => _editSlotConfig(slot),
                                    ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Remove slot',
                                      icon: Icon(Icons.close_rounded,
                                          size: 18, color: cs.error),
                                      onPressed: () => _removeTimeSlot(slot),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'To: $recipientText',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Subject: $effectiveSubject',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: muted),
                                ),
                                if (resolvedFiles.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: resolvedFiles.map((f) {
                                      final clean = _cleanFileName(f.name);
                                      final ext = fileExtensionOf(f.name)
                                          .toUpperCase();
                                      return ActionChip(
                                        avatar: Icon(fileTypeIcon(f.name),
                                            size: 14, color: cs.primary),
                                        label: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                              maxWidth: 210),
                                          child: Text(
                                            ext.isNotEmpty
                                                ? '[$ext] $clean (${f.formattedSize})'
                                                : '$clean (${f.formattedSize})',
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                const TextStyle(fontSize: 11.5),
                                          ),
                                        ),
                                        tooltip: 'Preview $clean',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => showFilePreviewDialog(
                                          context,
                                          file: f,
                                          recipientSummary: recipientText,
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                      const Divider(height: 22),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 560;
                          final daysBlock = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Active Days',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5)),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: _dayLabels.entries.map((entry) {
                                  final selected =
                                      widget.schedule.days.contains(entry.key);
                                  return FilterChip(
                                    label: Text(entry.value,
                                        style: const TextStyle(fontSize: 11.5)),
                                    selected: selected,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (v) {
                                      setState(() {
                                        if (v &&
                                            !widget.schedule.days
                                                .contains(entry.key)) {
                                          widget.schedule.days.add(entry.key);
                                          widget.schedule.days.sort();
                                        } else if (!v) {
                                          widget.schedule.days
                                              .remove(entry.key);
                                        }
                                      });
                                      _persistScheduleChange();
                                    },
                                  );
                                }).toList(),
                              ),
                            ],
                          );

                          final tzBlock = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Timezone',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5)),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                value: tzValue,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 9),
                                ),
                                items: _timezoneLabels.entries
                                    .map((e) => DropdownMenuItem(
                                          value: e.key,
                                          child: Text(
                                            e.value,
                                            overflow: TextOverflow.ellipsis,
                                            style:
                                                const TextStyle(fontSize: 12.5),
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(
                                      () => widget.schedule.timezone = v);
                                  _persistScheduleChange();
                                },
                              ),
                            ],
                          );

                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 6, child: daysBlock),
                                const SizedBox(width: 18),
                                Expanded(flex: 5, child: tzBlock),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              daysBlock,
                              const SizedBox(height: 14),
                              tzBlock,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // 3. ONE-TIME DATES CARD
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'One-Time Dates (${widget.schedule.oneTimeSchedules.length})',
                            style: const TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                          const Spacer(),
                          OutlinedButton.icon(
                            onPressed: _addOneTimeSchedule,
                            icon: const Icon(Icons.event_rounded, size: 16),
                            label: const Text('Add Date'),
                          ),
                        ],
                      ),
                      if (widget.schedule.oneTimeSchedules.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Column(
                          children: widget.schedule.oneTimeSchedules.map((ot) {
                            final byKey = {
                              for (final f in widget.queue.files) f.name: f
                            };
                            final otFiles = ot.files
                                .map((k) =>
                                    byKey[k] ??
                                    QueuedFile(
                                        name: k, sizeBytes: 0, uploadedAt: ''))
                                .toList();
                            final recips = ot.recipients.isEmpty
                                ? 'Default "To" list'
                                : ot.recipients.join(', ');
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerHighest
                                    .withOpacity(0.4),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: cs.outline.withOpacity(0.35)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            _glassCountdownPill(
                                              timeLabel:
                                                  '${ot.date} · ${ot.time}',
                                              countdownLabel:
                                                  _oneTimeCountdown(ot),
                                              accent: ot.sent
                                                  ? okColor
                                                  : cs.primary,
                                              active: ot.sent ||
                                                  widget.schedule.enabled,
                                              night: night,
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(Icons.close_rounded,
                                            size: 16, color: cs.error),
                                        onPressed: () {
                                          setState(() => widget
                                              .schedule.oneTimeSchedules
                                              .remove(ot));
                                          _persistScheduleChange();
                                        },
                                      ),
                                    ],
                                  ),
                                  Text(
                                    'To: $recips',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  if (ot.subject.isNotEmpty)
                                    Text(
                                      'Subject: ${ot.subject}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          TextStyle(fontSize: 11.5, color: muted),
                                    ),
                                  if (otFiles.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: otFiles.map((f) {
                                        final clean = _cleanFileName(f.name);
                                        final ext = fileExtensionOf(f.name)
                                            .toUpperCase();
                                        return ActionChip(
                                          avatar: Icon(fileTypeIcon(f.name),
                                              size: 14, color: cs.primary),
                                          label: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                                maxWidth: 200),
                                            child: Text(
                                              ext.isNotEmpty
                                                  ? '[$ext] $clean'
                                                  : clean,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontSize: 11),
                                            ),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () =>
                                              showFilePreviewDialog(
                                            context,
                                            file: f,
                                            recipientSummary: recips,
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ],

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
