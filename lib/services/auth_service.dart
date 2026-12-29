import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String envUrl = String.fromEnvironment('SUPABASE_URL');
  static const String envAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const String prefsUrlKey = 'supabase_url';
  static const String prefsAnonKeyKey = 'supabase_anon_key';

  final String url;
  final String anonKey;

  const SupabaseConfig({
    required this.url,
    required this.anonKey,
  });

  bool get isValid {
    final trimmedUrl = url.trim();
    final trimmedKey = anonKey.trim();
    if (trimmedUrl.isEmpty || trimmedKey.isEmpty) return false;
    final uri = Uri.tryParse(trimmedUrl);
    return uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  static Future<SupabaseConfig?> load() async {
    if (envUrl.trim().isNotEmpty && envAnonKey.trim().isNotEmpty) {
      final config = SupabaseConfig(
        url: envUrl.trim(),
        anonKey: envAnonKey.trim(),
      );
      if (config.isValid) return config;
    }

    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(prefsUrlKey)?.trim() ?? '';
    final savedKey = prefs.getString(prefsAnonKeyKey)?.trim() ?? '';
    if (savedUrl.isEmpty || savedKey.isEmpty) return null;

    final config = SupabaseConfig(url: savedUrl, anonKey: savedKey);
    return config.isValid ? config : null;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsUrlKey, url.trim());
    await prefs.setString(prefsAnonKeyKey, anonKey.trim());
  }

  static Future<void> clearSaved() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsUrlKey);
    await prefs.remove(prefsAnonKeyKey);
  }
}

class AuthFailure implements Exception {
  final String message;

  const AuthFailure(this.message);

  @override
  String toString() => message;
}

class AuthService {
  final SupabaseClient? _clientOverride;
  bool _initialized = false;
  SupabaseConfig? _config;

  AuthService({SupabaseClient? client}) : _clientOverride = client;

  SupabaseConfig? get config => _config;

  bool get isConfigured =>
      _clientOverride != null || (_initialized && _config != null);

  SupabaseClient? get client {
    if (_clientOverride != null) return _clientOverride;
    if (_initialized) {
      try {
        return Supabase.instance.client;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  User? get currentUser => client?.auth.currentUser;

  bool get isSignedIn => currentUser != null;

  Stream<AuthState> get authStateChanges =>
      client?.auth.onAuthStateChange ?? const Stream<AuthState>.empty();

  Future<bool> initializeFromSavedConfig() async {
    if (_clientOverride != null) return true;
    final loaded = await SupabaseConfig.load();
    if (loaded == null || !loaded.isValid) {
      return false;
    }
    await _initializeWithConfig(loaded);
    return true;
  }

  Future<void> configureAndInitialize(String url, String anonKey) async {
    final config = SupabaseConfig(url: url.trim(), anonKey: anonKey.trim());
    if (!config.isValid) {
      throw const AuthFailure(
        'Please enter a valid Supabase project URL and anon key.',
      );
    }
    await config.save();
    await _initializeWithConfig(config);
  }

  Future<void> _initializeWithConfig(SupabaseConfig config) async {
    _config = config;
    if (_clientOverride != null) {
      _initialized = true;
      return;
    }
    try {
      await Supabase.initialize(
        url: config.url,
        publishableKey: config.anonKey,
      );
      _initialized = true;
    } catch (e) {
      // If Supabase.instance is already initialized, reuse it if URL matches,
      // otherwise surface a clear error.
      try {
        Supabase.instance.client;
        _initialized = true;
      } catch (_) {
        throw AuthFailure(friendlyErrorMessage(e));
      }
    }
  }

  Future<User?> signInWithEmail(String email, String password) async {
    final activeClient = _requireClient();
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.isEmpty) {
      throw const AuthFailure('Please enter both email and password.');
    }
    try {
      final response = await activeClient.auth.signInWithPassword(
        email: trimmedEmail,
        password: password,
      );
      return response.user;
    } catch (e) {
      throw AuthFailure(friendlyErrorMessage(e));
    }
  }

  Future<User?> signUpWithEmail(String email, String password) async {
    final activeClient = _requireClient();
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.isEmpty) {
      throw const AuthFailure('Please enter both email and password.');
    }
    if (password.length < 6) {
      throw const AuthFailure('Password must be at least 6 characters.');
    }
    try {
      final response = await activeClient.auth.signUp(
        email: trimmedEmail,
        password: password,
      );
      return response.user;
    } catch (e) {
      throw AuthFailure(friendlyErrorMessage(e));
    }
  }

  Future<void> sendPasswordReset(String email) async {
    final activeClient = _requireClient();
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) {
      throw const AuthFailure('Please enter your email address.');
    }
    try {
      await activeClient.auth.resetPasswordForEmail(trimmedEmail);
    } catch (e) {
      throw AuthFailure(friendlyErrorMessage(e));
    }
  }

  Future<void> signOut() async {
    final activeClient = client;
    if (activeClient == null) return;
    try {
      await activeClient.auth.signOut();
    } catch (e) {
      throw AuthFailure(friendlyErrorMessage(e));
    }
  }

  SupabaseClient _requireClient() {
    final activeClient = client;
    if (activeClient == null) {
      throw const AuthFailure(
        'Cloud sync is not configured. Add Supabase URL and anon key first.',
      );
    }
    return activeClient;
  }

  static String friendlyErrorMessage(Object error) {
    if (error is AuthFailure) return error.message;
    if (error is SocketException) {
      return 'No internet connection. Please check your network and try again.';
    }
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('invalid login credentials')) {
        return 'Incorrect email or password.';
      }
      if (msg.contains('email not confirmed')) {
        return 'Please verify your email address before signing in.';
      }
      if (msg.contains('user already registered') ||
          msg.contains('already been registered')) {
        return 'An account with this email already exists.';
      }
      if (msg.contains('password should be at least')) {
        return 'Password must be at least 6 characters.';
      }
      if (msg.contains('rate limit') || msg.contains('too many requests')) {
        return 'Too many attempts. Please wait a moment and try again.';
      }
      if (msg.contains('invalid email') || msg.contains('unable to validate email')) {
        return 'Please enter a valid email address.';
      }
      return error.message;
    }
    final raw = error.toString();
    if (raw.toLowerCase().contains('socketexception') ||
        raw.toLowerCase().contains('failed host lookup')) {
      return 'Network error. Please check your internet connection.';
    }
    return 'Authentication failed. Please try again.';
  }
}
