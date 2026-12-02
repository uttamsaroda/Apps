import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AuthUser {
  final String uid;
  final String email;
  final String idToken;
  final String refreshToken;

  const AuthUser({
    required this.uid,
    required this.email,
    required this.idToken,
    required this.refreshToken,
  });
}

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

/// Firebase Authentication via official Identity Toolkit REST API.
/// Works identically on Android Release APK and Windows Setup EXE with zero native SDK/CMake errors.
/// Set FIREBASE_API_KEY in GitHub Secrets (injected via --dart-define=FIREBASE_API_KEY=...)
/// or replace the fallback string below before building.
class FirebaseAuthService {
  static const String _envApiKey = String.fromEnvironment('FIREBASE_API_KEY', defaultValue: '');
  static const String _fallbackApiKey = 'AIzaSyA2fleTrPVIBz3plQcqg8gwCjYTeC8uSNc';

  static String get apiKey => _envApiKey.isNotEmpty ? _envApiKey : _fallbackApiKey;
  static bool get isConfigured => apiKey.isNotEmpty && apiKey != 'YOUR_FIREBASE_WEB_API_KEY';

  static const _kUid = 'fb_auth_uid';
  static const _kEmail = 'fb_auth_email';
  static const _kIdToken = 'fb_auth_id_token';
  static const _kRefreshToken = 'fb_auth_refresh_token';

  static String _friendlyError(String code) {
    switch (code) {
      case 'EMAIL_EXISTS':
        return 'This email is already registered. Please sign in.';
      case 'INVALID_EMAIL':
        return 'Please enter a valid email address.';
      case 'WEAK_PASSWORD':
      case 'WEAK_PASSWORD : Password should be at least 6 characters':
        return 'Password must be at least 6 characters.';
      case 'EMAIL_NOT_FOUND':
      case 'USER_NOT_FOUND':
      case 'INVALID_PASSWORD':
      case 'INVALID_LOGIN_CREDENTIALS':
        return 'Wrong email or password.';
      case 'USER_DISABLED':
        return 'This account has been disabled.';
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return 'Too many attempts. Please try again later.';
      case 'OPERATION_NOT_ALLOWED':
        return 'Email/Password sign-in is not enabled in Firebase Console.';
      default:
        return code.replaceAll('_', ' ');
    }
  }

  static void _ensureConfigured() {
    if (!isConfigured) {
      throw const AuthException(
        'Firebase Web API Key is missing. Add FIREBASE_API_KEY in GitHub Secrets and rebuild.',
      );
    }
  }

  Future<AuthUser> signUp({
    required String email,
    required String password,
    bool persist = true,
  }) async {
    _ensureConfigured();
    final uri = Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$apiKey',
    );
    final resp = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'returnSecureToken': true,
      }),
    );
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode != 200) {
      final errCode = data['error']?['message']?.toString() ?? 'Registration failed';
      throw AuthException(_friendlyError(errCode));
    }
    final user = AuthUser(
      uid: data['localId'].toString(),
      email: data['email'].toString(),
      idToken: data['idToken'].toString(),
      refreshToken: data['refreshToken'].toString(),
    );
    if (persist) await _saveSession(user);
    return user;
  }

  Future<AuthUser> signIn({
    required String email,
    required String password,
    bool persist = true,
  }) async {
    _ensureConfigured();
    final uri = Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$apiKey',
    );
    final resp = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'returnSecureToken': true,
      }),
    );
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode != 200) {
      final errCode = data['error']?['message']?.toString() ?? 'Login failed';
      throw AuthException(_friendlyError(errCode));
    }
    final user = AuthUser(
      uid: data['localId'].toString(),
      email: data['email'].toString(),
      idToken: data['idToken'].toString(),
      refreshToken: data['refreshToken'].toString(),
    );
    if (persist) await _saveSession(user);
    return user;
  }

  /// Sends official Firebase Password Reset email.
  Future<void> sendPasswordResetEmail(String email) async {
    _ensureConfigured();
    final uri = Uri.parse(
      'https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$apiKey',
    );
    final resp = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'requestType': 'PASSWORD_RESET',
        'email': email.trim(),
      }),
    );
    if (resp.statusCode != 200) {
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final errCode = data['error']?['message']?.toString() ?? 'Reset email failed';
      throw AuthException(_friendlyError(errCode));
    }
  }

  Future<AuthUser?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final refreshToken = prefs.getString(_kRefreshToken);
    final email = prefs.getString(_kEmail);
    final uid = prefs.getString(_kUid);
    if (refreshToken == null || refreshToken.isEmpty || email == null || uid == null) {
      return null;
    }

    if (!isConfigured) {
      return AuthUser(
        uid: uid,
        email: email,
        idToken: prefs.getString(_kIdToken) ?? '',
        refreshToken: refreshToken,
      );
    }

    try {
      final resp = await http.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token?key=$apiKey'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
        },
      );
      if (resp.statusCode != 200) {
        await signOut();
        return null;
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final refreshed = AuthUser(
        uid: data['user_id']?.toString() ?? uid,
        email: email,
        idToken: data['id_token']?.toString() ?? '',
        refreshToken: data['refresh_token']?.toString() ?? refreshToken,
      );
      await _saveSession(refreshed);
      return refreshed;
    } catch (_) {
      // Offline fallback to cached session
      return AuthUser(
        uid: uid,
        email: email,
        idToken: prefs.getString(_kIdToken) ?? '',
        refreshToken: refreshToken,
      );
    }
  }

  Future<void> _saveSession(AuthUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUid, user.uid);
    await prefs.setString(_kEmail, user.email);
    await prefs.setString(_kIdToken, user.idToken);
    await prefs.setString(_kRefreshToken, user.refreshToken);
  }

  Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUid);
    await prefs.remove(_kEmail);
    await prefs.remove(_kIdToken);
    await prefs.remove(_kRefreshToken);
  }
}
