import 'package:flutter/material.dart';
import '../services/firebase_auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';

/// Team Drive-styled Authentication Screen (Sign In, Register, Forgot Password).
class AuthScreen extends StatefulWidget {
  final bool darkMode;
  final VoidCallback onToggleTheme;
  final ValueChanged<AuthUser> onAuthenticated;

  const AuthScreen({
    super.key,
    required this.darkMode,
    required this.onToggleTheme,
    required this.onAuthenticated,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _auth = FirebaseAuthService();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _isRegister = false;
  bool _persist = true;
  bool _obscure = true;
  bool _busy = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;

    if (email.isEmpty || !email.contains('@')) {
      showMsg(context, 'Enter a valid email address.', error: true);
      return;
    }
    if (pass.length < 6) {
      showMsg(context, 'Password must be at least 6 characters.', error: true);
      return;
    }
    if (_isRegister && pass != _confirmCtrl.text) {
      showMsg(context, 'Passwords do not match.', error: true);
      return;
    }

    setState(() => _busy = true);
    try {
      final user = _isRegister
          ? await _auth.signUp(email: email, password: pass, persist: _persist)
          : await _auth.signIn(email: email, password: pass, persist: _persist);
      if (!mounted) return;
      showMsg(
        context,
        _isRegister ? 'Account created! Welcome, ${user.email}' : 'Welcome back, ${user.email}',
      );
      widget.onAuthenticated(user);
    } on AuthException catch (e) {
      if (mounted) showMsg(context, e.message, error: true);
    } catch (e) {
      if (mounted) showMsg(context, 'Connection error: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetCtrl = TextEditingController(text: _emailCtrl.text.trim());
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        bool sending = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Reset Password'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter your registered email address. Firebase will send you a password reset link.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: resetCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email address',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: sending ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: sending
                    ? null
                    : () async {
                        final em = resetCtrl.text.trim();
                        if (em.isEmpty || !em.contains('@')) {
                          showMsg(context, 'Enter a valid email.', error: true);
                          return;
                        }
                        setDialogState(() => sending = true);
                        try {
                          await _auth.sendPasswordResetEmail(em);
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } on AuthException catch (e) {
                          setDialogState(() => sending = false);
                          if (mounted) showMsg(context, e.message, error: true);
                        } catch (e) {
                          setDialogState(() => sending = false);
                          if (mounted) showMsg(context, 'Failed: $e', error: true);
                        }
                      },
                child: sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Send Reset Link'),
              ),
            ],
          ),
        );
      },
    );
    resetCtrl.dispose();
    if (sent == true && mounted) {
      showMsg(context, 'Password reset email sent! Check your inbox or spam folder.');
    }
  }

  Widget _brandPoint(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: Colors.white60, size: 15),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Colors.white70, fontSize: 11.8, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandPanel() {
    return Container(
      width: 310,
      color: const Color(0xFF1B1B1E),
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              'assets/icon/app_logo.png',
              width: 46,
              height: 46,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Gmail Auto',
            style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Automated cloud mail & file delivery, one secure place.',
            style: TextStyle(color: Colors.white60, fontSize: 12.2, height: 1.45),
          ),
          const SizedBox(height: 24),
          _brandPoint(Icons.cloud_upload_outlined, 'Private Storage queue with live progress'),
          _brandPoint(Icons.add_to_drive_rounded, 'Auto Drive attachment chips (> 18 MB)'),
          _brandPoint(Icons.bolt_outlined, 'Instant Send & custom auto schedule'),
          _brandPoint(Icons.notifications_active_outlined, 'Bangla & English Telegram reports'),
          const SizedBox(height: 22),
          const Text(
            'Created by Meta Monjurul',
            style: TextStyle(color: Colors.white38, fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(bool night, Color brand) {
    final muted = night ? AppColors.nightMuted : AppColors.dayMuted;
    final trackBg = night ? AppColors.nightSide2 : AppColors.daySoft;
    final activePill = night ? AppColors.nightPanel : Colors.white;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (MediaQuery.of(context).size.width <= 900) ...[
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset('assets/icon/app_logo.png', width: 54, height: 54),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              _isRegister ? 'Create Account' : 'Welcome Back',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              _isRegister
                  ? 'Register with Firebase Auth to access your panel'
                  : 'Sign in to manage your Gmail automation',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
            const SizedBox(height: 20),
            // Segmented control (Team Drive style)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: trackBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _isRegister = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: !_isRegister ? activePill : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          'Sign In',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: !_isRegister ? FontWeight.w700 : FontWeight.w500,
                            color: !_isRegister ? brand : muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _isRegister = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _isRegister ? activePill : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text(
                          'Register',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _isRegister ? FontWeight.w700 : FontWeight.w500,
                            color: _isRegister ? brand : muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email Address',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passCtrl,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              onSubmitted: (_) {
                if (!_isRegister) _submit();
              },
            ),
            if (_isRegister) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _confirmCtrl,
                obscureText: _obscure,
                decoration: const InputDecoration(
                  labelText: 'Confirm Password',
                  prefixIcon: Icon(Icons.lock_reset_outlined),
                ),
                onSubmitted: (_) => _submit(),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Checkbox(
                  value: _persist,
                  onChanged: (v) => setState(() => _persist = v ?? true),
                  visualDensity: VisualDensity.compact,
                ),
                const Expanded(
                  child: Text('Keep me signed in', style: TextStyle(fontSize: 12.5)),
                ),
                if (!_isRegister)
                  TextButton(
                    onPressed: _showForgotPasswordDialog,
                    child: const Text('Forgot Password?', style: TextStyle(fontSize: 12.5)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 46,
              child: ElevatedButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        _isRegister ? 'Create Account' : 'Sign In',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Created by Meta Monjurul',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: muted, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final night = widget.darkMode;
    final isWide = MediaQuery.of(context).size.width > 900;
    final brand = night ? AppColors.brandDark : AppColors.brandLight;

    return Scaffold(
      backgroundColor: night ? AppColors.nightBg : AppColors.dayBg,
      body: SafeArea(
        child: Row(
          children: [
            if (isWide) _buildBrandPanel(),
            Expanded(
              child: Stack(
                children: [
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: _buildForm(night, brand),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 16,
                    right: 16,
                    child: Material(
                      color: night ? AppColors.nightSide2 : Colors.white,
                      shape: const CircleBorder(),
                      elevation: 1,
                      child: IconButton(
                        tooltip: night ? 'Day mode' : 'Night mode',
                        icon: Icon(
                          night ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                          color: night ? AppColors.nightText : AppColors.dayText,
                        ),
                        onPressed: widget.onToggleTheme,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
