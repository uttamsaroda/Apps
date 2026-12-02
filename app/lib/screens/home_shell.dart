import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/firebase_auth_service.dart';
import '../services/github_service.dart';
import '../services/r2_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'compose_panel.dart';
import 'contacts_panel.dart';
import 'file_queue_panel.dart';
import 'logs_panel.dart';
import 'schedule_panel.dart';
import 'settings_panel.dart';

class HomeShell extends StatefulWidget {
  final AppSettings settings;
  final AuthUser user;
  final Future<void> Function(AppSettings) onSettingsChanged;
  final Future<void> Function() onSignOut;

  const HomeShell({
    super.key,
    required this.settings,
    required this.user,
    required this.onSettingsChanged,
    required this.onSignOut,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  bool _syncing = false;
  EmailQueue _queue = EmailQueue();
  UserSchedule _schedule = UserSchedule();
  R2StorageStats _storageStats = const R2StorageStats(usedBytes: 0);
  List<SavedContact> _contacts = [];
  List<SavedCampaign> _campaigns = [];
  List<SendLogEntry> _history = [];
  List<Map<String, dynamic>> _workflowRuns = [];
  String? _syncError;

  static const _navItems = [
    (label: 'Compose Mail', icon: Icons.mail_outline_rounded, section: 'AUTOMATION'),
    (label: 'File Queue', icon: Icons.cloud_upload_outlined, section: 'AUTOMATION'),
    (label: 'Schedule', icon: Icons.schedule_rounded, section: 'AUTOMATION'),
    (label: 'Contacts', icon: Icons.group_outlined, section: 'DIRECTORY'),
    (label: 'Delivery Report', icon: Icons.history_outlined, section: 'DIRECTORY'),
    (label: 'Settings', icon: Icons.settings_outlined, section: 'SYSTEM'),
  ];

  @override
  void initState() {
    super.initState();
    _syncFromGitHub();
  }

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final repoChanged = oldWidget.settings.githubOwner != widget.settings.githubOwner ||
        oldWidget.settings.githubRepo != widget.settings.githubRepo ||
        oldWidget.settings.githubToken != widget.settings.githubToken;
    if (repoChanged && widget.settings.isGitHubConfigured) {
      _syncFromGitHub();
    }
  }

  int _calcQueueBytes(EmailQueue q) =>
      q.files.fold<int>(0, (sum, f) => sum + f.sizeBytes);

  Future<void> _syncFromGitHub() async {
    setState(() {
      _syncing = true;
      _syncError = null;
    });
    try {
      final r2 = R2Service(userId: widget.user.uid);
      final ghRunsFuture = widget.settings.isGitHubConfigured
          ? GitHubService(widget.settings)
              .fetchWorkflowRuns()
              .catchError((_) => <Map<String, dynamic>>[])
          : Future.value(<Map<String, dynamic>>[]);
      final results = await Future.wait([
        r2.fetchQueue(),
        r2.fetchSchedule(),
        r2.fetchContacts(),
        r2.fetchCampaigns(),
        r2.fetchHistory(),
        ghRunsFuture,
        r2.fetchUserSettings().catchError((_) => null),
      ]);
      final loadedQueue = results[0] as EmailQueue;
      final cloudSettings = results[6] as AppSettings?;
      var activeSettings = widget.settings;
      if (cloudSettings != null) {
        final merged = widget.settings.copyWith(
          githubOwner: cloudSettings.githubOwner.isNotEmpty
              ? cloudSettings.githubOwner
              : widget.settings.githubOwner,
          githubRepo: cloudSettings.githubRepo.isNotEmpty
              ? cloudSettings.githubRepo
              : widget.settings.githubRepo,
          githubBranch: cloudSettings.githubBranch.isNotEmpty
              ? cloudSettings.githubBranch
              : widget.settings.githubBranch,
          githubToken: cloudSettings.githubToken.isNotEmpty
              ? cloudSettings.githubToken
              : widget.settings.githubToken,
          reportLang: cloudSettings.reportLang.isNotEmpty
              ? cloudSettings.reportLang
              : widget.settings.reportLang,
          geminiApiKey: cloudSettings.geminiApiKey.isNotEmpty
              ? cloudSettings.geminiApiKey
              : widget.settings.geminiApiKey,
        );
        final changed = merged.githubOwner != widget.settings.githubOwner ||
            merged.githubRepo != widget.settings.githubRepo ||
            merged.githubBranch != widget.settings.githubBranch ||
            merged.githubToken != widget.settings.githubToken ||
            merged.reportLang != widget.settings.reportLang ||
            merged.geminiApiKey != widget.settings.geminiApiKey;
        if (changed) {
          activeSettings = merged;
          await widget.onSettingsChanged(merged);
        }
      } else if (widget.settings.isGitHubConfigured) {
        try {
          await r2.saveUserSettings(widget.settings);
        } catch (_) {}
      }
      var loadedRuns = results[5] as List<Map<String, dynamic>>;
      if (loadedRuns.isEmpty && activeSettings.isGitHubConfigured && !widget.settings.isGitHubConfigured) {
        try {
          loadedRuns = await GitHubService(activeSettings).fetchWorkflowRuns();
        } catch (_) {}
      }
      final stats = await r2.fetchStorageStats(
        fallbackUsedBytes: _calcQueueBytes(loadedQueue),
        fallbackCount: loadedQueue.files.length,
      );
      if (!mounted) return;
      setState(() {
        _queue = loadedQueue;
        _schedule = results[1] as UserSchedule;
        _storageStats = stats;
        _contacts = results[2] as List<SavedContact>;
        _campaigns = results[3] as List<SavedCampaign>;
        _history = results[4] as List<SendLogEntry>;
        _workflowRuns = loadedRuns;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncError = e.toString());
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _onQueueChanged(EmailQueue q) {
    setState(() {
      _queue = q;
      if (!_storageStats.exactBucket) {
        _storageStats = R2StorageStats(
          usedBytes: _calcQueueBytes(q),
          objectCount: q.files.length,
          exactBucket: false,
        );
      }
    });
  }

  Widget _buildSidebar(BuildContext context, bool night, {bool inDrawer = false}) {
    final brand = night ? AppColors.brandDark : AppColors.brandLight;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;

    Widget sectionLabel(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text(
            t,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: muted,
            ),
          ),
        );

    Widget navTile(int i) {
      final item = _navItems[i];
      final active = i == _selectedIndex;
      final pillBg = active
          ? (night ? AppColors.nightBrandTint : AppColors.dayBrandTint)
          : Colors.transparent;
      final fg = active
          ? brand
          : (night ? AppColors.nightSideText : AppColors.daySideText);

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: pillBg,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () {
              setState(() => _selectedIndex = i);
              if (inDrawer) Navigator.pop(context);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Container(
                    width: 31,
                    height: 31,
                    decoration: BoxDecoration(
                      color: active
                          ? Colors.transparent
                          : (night ? AppColors.nightSide2 : AppColors.daySoft),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(item.icon, size: 15, color: fg),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        color: fg,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  if (i == 1 && _queue.files.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: brand,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_queue.files.length}',
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 260,
      color: night ? AppColors.nightSide : AppColors.daySide,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Image.asset(
                      'assets/icon/app_logo.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gmail Auto',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'Automated mail manager',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: () {
                    setState(() => _selectedIndex = 1);
                    if (inDrawer) Navigator.pop(context);
                  },
                  icon: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.22),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.add, size: 16),
                  ),
                  label: const Text('Upload Files',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: brand,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  sectionLabel('AUTOMATION'),
                  navTile(0),
                  navTile(1),
                  navTile(2),
                  sectionLabel('DIRECTORY'),
                  navTile(3),
                  navTile(4),
                  sectionLabel('SYSTEM'),
                  navTile(5),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: QueueStatusCard(
                queuedCount: _queue.files.length,
                maxCount: 100,
                storageStats: _storageStats,
                onTap: () {
                  setState(() => _selectedIndex = 1);
                  if (inDrawer) Navigator.pop(context);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                children: [
                  Text(
                    'Signed in as ${widget.user.email}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Created by Meta Monjurul',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopbar(BuildContext context, bool night) {
    final wide = MediaQuery.of(context).size.width >= 900;
    final narrow = MediaQuery.of(context).size.width < 600;
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;
    final brand = night ? AppColors.brandDark : AppColors.brandLight;

    return SafeArea(
      bottom: false,
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: night ? AppColors.nightPanel : Colors.white,
          border: Border(
            bottom: BorderSide(color: night ? AppColors.nightLine : AppColors.dayLine),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            if (!wide)
              Builder(
                builder: (c) => IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(c).openDrawer(),
                ),
              ),
            Expanded(
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: night ? AppColors.nightSide2 : AppColors.daySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(_navItems[_selectedIndex].icon, size: 18, color: brand),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _navItems[_selectedIndex].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                    ),
                    if (!narrow)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: night ? AppColors.nightHover : Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: night ? AppColors.nightLine : AppColors.dayLine,
                          ),
                        ),
                        child: Text(
                          _storageStats.freeLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: night ? AppColors.okDark : AppColors.okLight,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: night ? 'Day mode' : 'Night mode',
              icon: Icon(night ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              onPressed: () => widget.onSettingsChanged(
                widget.settings.copyWith(darkMode: !widget.settings.darkMode),
              ),
            ),
            if (_syncing)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_outlined),
                onPressed: _syncFromGitHub,
              ),
            if (!narrow) ...[
              Container(
                width: 1,
                height: 26,
                color: night ? AppColors.nightLine : AppColors.dayLine,
                margin: const EdgeInsets.symmetric(horizontal: 8),
              ),
              PopupMenuButton<String>(
                tooltip: 'Account',
                offset: const Offset(0, 46),
                onSelected: (v) async {
                  if (v == 'settings') {
                    setState(() => _selectedIndex = 5);
                  } else if (v == 'logout') {
                    await widget.onSignOut();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'settings',
                    child: ListTile(
                      leading: Icon(Icons.settings_outlined),
                      title: Text('Settings'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'logout',
                    child: ListTile(
                      leading: Icon(Icons.logout_outlined),
                      title: Text('Sign out'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
                  decoration: BoxDecoration(
                    color: night ? AppColors.nightSide2 : AppColors.daySoft,
                    border: Border.all(
                      color: night ? AppColors.nightLine : AppColors.dayLine,
                    ),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: brand.withOpacity(0.16),
                        child: Text(
                          widget.user.email.isNotEmpty
                              ? widget.user.email[0].toUpperCase()
                              : 'U',
                          style: TextStyle(
                            color: brand,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.user.email.split('@').first,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                          Text(
                            'Sign out',
                            style: TextStyle(fontSize: 10, color: muted),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.expand_more, size: 16, color: muted),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActivePanel() {
    switch (_selectedIndex) {
      case 0:
        return ComposePanel(
          settings: widget.settings,
          userId: widget.user.uid,
          queue: _queue,
          schedule: _schedule,
          contacts: _contacts,
          campaigns: _campaigns,
          onCampaignsUpdated: (c) => setState(() => _campaigns = c),
          onQueueUpdated: _onQueueChanged,
          onScheduleUpdated: (s) => setState(() => _schedule = s),
          onRefreshRequested: _syncFromGitHub,
          onOpenFileQueue: () => setState(() => _selectedIndex = 1),
          onOpenSchedule: () => setState(() => _selectedIndex = 2),
        );
      case 1:
        return FileQueuePanel(
          settings: widget.settings,
          userId: widget.user.uid,
          queue: _queue,
          storageStats: _storageStats,
          onQueueUpdated: _onQueueChanged,
          onRefreshRequested: _syncFromGitHub,
        );
      case 2:
        return SchedulePanel(
          settings: widget.settings,
          userId: widget.user.uid,
          schedule: _schedule,
          contacts: _contacts,
          queue: _queue,
          campaigns: _campaigns,
          onScheduleUpdated: (s) => setState(() => _schedule = s),
        );
      case 3:
        return ContactsPanel(
          settings: widget.settings,
          userId: widget.user.uid,
          contacts: _contacts,
          onContactsUpdated: (c) => setState(() => _contacts = c),
        );
      case 4:
        return LogsPanel(
          settings: widget.settings,
          userId: widget.user.uid,
          queue: _queue,
          history: _history,
          workflowRuns: _workflowRuns,
          onRefresh: _syncFromGitHub,
          onHistoryUpdated: (h) => setState(() => _history = h),
          onQueueUpdated: _onQueueChanged,
        );
      default:
        return SettingsPanel(
          settings: widget.settings,
          onSave: (updated) async {
            await widget.onSettingsChanged(updated);
            final r2 = R2Service(userId: widget.user.uid);
            try {
              await r2.saveUserSettings(updated);
            } catch (_) {}
            if (_queue.reportLang != updated.reportLang) {
              _queue.reportLang = updated.reportLang;
              try {
                await r2.saveQueue(_queue);
              } catch (_) {}
            }
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final night = Theme.of(context).brightness == Brightness.dark;
    final wide = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      drawer: wide
          ? null
          : Drawer(child: _buildSidebar(context, night, inDrawer: true)),
      floatingActionButton: wide
          ? null
          : FloatingActionButton(
              onPressed: () => setState(() => _selectedIndex = 1),
              child: const Icon(Icons.cloud_upload_outlined),
            ),
      body: Row(
        children: [
          if (wide) _buildSidebar(context, night),
          Expanded(
            child: Column(
              children: [
                _buildTopbar(context, night),
                if (_syncError != null)
                  Container(
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.error.withOpacity(0.14),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline,
                            color: Theme.of(context).colorScheme.error, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _syncError!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error, fontSize: 13),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () => setState(() => _syncError = null),
                        ),
                      ],
                    ),
                  ),
                Expanded(child: _buildActivePanel()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
