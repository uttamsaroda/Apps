import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/github_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';

class SettingsPanel extends StatefulWidget {
  final AppSettings settings;
  final Future<void> Function(AppSettings) onSave;

  const SettingsPanel({
    super.key,
    required this.settings,
    required this.onSave,
  });

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late TextEditingController _ownerCtrl;
  late TextEditingController _repoCtrl;
  late TextEditingController _branchCtrl;
  late TextEditingController _tokenCtrl;
  late TextEditingController _geminiKeyCtrl;
  late bool _darkMode;
  late String _reportLang;
  bool _obscureToken = true;
  bool _obscureGemini = true;
  bool _verifying = false;
  GitHubVerifyResult? _verifyResult;

  @override
  void initState() {
    super.initState();
    _ownerCtrl = TextEditingController(text: widget.settings.githubOwner);
    _repoCtrl = TextEditingController(text: widget.settings.githubRepo);
    _branchCtrl = TextEditingController(text: widget.settings.githubBranch);
    _tokenCtrl = TextEditingController(text: widget.settings.githubToken);
    _geminiKeyCtrl = TextEditingController(text: widget.settings.geminiApiKey);
    _darkMode = widget.settings.darkMode;
    _reportLang = widget.settings.reportLang;
  }

  @override
  void didUpdateWidget(covariant SettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      if (_ownerCtrl.text != widget.settings.githubOwner) {
        _ownerCtrl.text = widget.settings.githubOwner;
      }
      if (_repoCtrl.text != widget.settings.githubRepo) {
        _repoCtrl.text = widget.settings.githubRepo;
      }
      if (_branchCtrl.text != widget.settings.githubBranch) {
        _branchCtrl.text = widget.settings.githubBranch;
      }
      if (_tokenCtrl.text != widget.settings.githubToken) {
        _tokenCtrl.text = widget.settings.githubToken;
      }
      if (_geminiKeyCtrl.text != widget.settings.geminiApiKey) {
        _geminiKeyCtrl.text = widget.settings.geminiApiKey;
      }
      _darkMode = widget.settings.darkMode;
      _reportLang = widget.settings.reportLang;
    }
  }

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _repoCtrl.dispose();
    _branchCtrl.dispose();
    _tokenCtrl.dispose();
    _geminiKeyCtrl.dispose();
    super.dispose();
  }

  AppSettings _draftSettings() => widget.settings.copyWith(
        githubOwner: _ownerCtrl.text.trim(),
        githubRepo: _repoCtrl.text.trim(),
        githubBranch:
            _branchCtrl.text.trim().isEmpty ? 'main' : _branchCtrl.text.trim(),
        githubToken: _tokenCtrl.text.trim(),
        darkMode: _darkMode,
        reportLang: _reportLang,
        geminiApiKey: _geminiKeyCtrl.text.trim(),
      );

  Future<void> _save() async {
    await widget.onSave(_draftSettings());
    if (!mounted) return;
    showMsg(context, 'Settings saved & synced across your devices.');
  }

  Future<void> _verifyRepo() async {
    setState(() {
      _verifying = true;
      _verifyResult = null;
    });
    final res = await GitHubService(_draftSettings()).verifyRepoConnection();
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _verifyResult = res;
    });
    showMsg(context, res.message, error: !res.ok);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final night = Theme.of(context).brightness == Brightness.dark;
    final okColor = night ? AppColors.okDark : AppColors.okLight;
    final errColor = cs.error;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'GitHub Repository Connection',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ownerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'GitHub Username / Owner',
                      hintText: 'e.g. your-username',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _repoCtrl,
                    decoration: const InputDecoration(
                      labelText: 'GitHub Repository Name',
                      hintText: 'e.g. gmail-automation',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _branchCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Branch',
                      hintText: 'main',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tokenCtrl,
                    obscureText: _obscureToken,
                    decoration: InputDecoration(
                      labelText:
                          'GitHub Personal Access Token (repo + workflow scope)',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureToken
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureToken = !_obscureToken),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_verifyResult != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: (_verifyResult!.ok ? okColor : errColor)
                            .withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _verifyResult!.ok ? okColor : errColor,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            _verifyResult!.ok
                                ? Icons.verified_rounded
                                : Icons.error_outline_rounded,
                            color: _verifyResult!.ok ? okColor : errColor,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _verifyResult!.ok
                                      ? '${_verifyResult!.fullName} (${_verifyResult!.isPrivate ? "Private" : "Public"})'
                                      : 'Verification Failed',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: _verifyResult!.ok ? okColor : errColor,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _verifyResult!.message,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.lock_outline_rounded,
                            size: 18, color: okColor),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Storage Gateway: Connected & Locked',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'AI Email Writer (Optional)',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _geminiKeyCtrl,
                    obscureText: _obscureGemini,
                    decoration: InputDecoration(
                      labelText: 'Gemini API Key (Optional — leave blank for built-in AI)',
                      hintText: 'AIza...',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureGemini
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setState(() => _obscureGemini = !_obscureGemini),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Telegram Report Language',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choose Bangla, English, or Both for Telegram delivery reports',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'bn', label: Text('বাংলা')),
                      ButtonSegment(value: 'en', label: Text('English')),
                      ButtonSegment(value: 'both', label: Text('Both (BN+EN)')),
                    ],
                    selected: {_reportLang},
                    onSelectionChanged: (s) => setState(() => _reportLang = s.first),
                  ),
                  const SizedBox(height: 14),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Night Mode (Dark Gray)'),
                    subtitle: const Text(
                        'Toggle between Night (#161616) and Day (#ECEAE2) theme'),
                    value: _darkMode,
                    onChanged: (v) => setState(() => _darkMode = v),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _verifying ? null : _verifyRepo,
                          icon: _verifying
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.verified_user_outlined),
                          label: const Text('Verify Repo'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _save,
                          icon: const Icon(Icons.check_circle_outline_rounded),
                          label: const Text('Save Settings'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
