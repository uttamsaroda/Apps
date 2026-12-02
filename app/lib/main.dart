import 'package:flutter/material.dart';
import 'models/models.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';
import 'services/firebase_auth_service.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const GmailAutomationApp());
}

class GmailAutomationApp extends StatefulWidget {
  const GmailAutomationApp({super.key});

  @override
  State<GmailAutomationApp> createState() => _GmailAutomationAppState();
}

class _GmailAutomationAppState extends State<GmailAutomationApp> {
  final StorageService _storage = StorageService();
  final FirebaseAuthService _auth = FirebaseAuthService();
  AppSettings _settings = AppSettings();
  AuthUser? _user;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final loaded = await _storage.loadSettings();
    final restoredUser = await _auth.restoreSession();
    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _user = restoredUser;
      _loaded = true;
    });
  }

  Future<void> _updateSettings(AppSettings updated) async {
    await _storage.saveSettings(updated);
    if (!mounted) return;
    setState(() => _settings = updated);
  }

  Future<void> _signOut() async {
    await _auth.signOut();
    if (!mounted) return;
    setState(() => _user = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gmail Auto',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.day(),
      darkTheme: AppTheme.night(),
      themeMode: _settings.darkMode ? ThemeMode.dark : ThemeMode.light,
      home: !_loaded
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : _user == null
              ? AuthScreen(
                  darkMode: _settings.darkMode,
                  onToggleTheme: () => _updateSettings(
                    _settings.copyWith(darkMode: !_settings.darkMode),
                  ),
                  onAuthenticated: (u) => setState(() => _user = u),
                )
              : HomeShell(
                  settings: _settings,
                  user: _user!,
                  onSettingsChanged: _updateSettings,
                  onSignOut: _signOut,
                ),
    );
  }
}
