import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mealpal_ph.dart';

/// Keeps the session in the phone's own secret store: the keychain on iOS,
/// a file encrypted with a Keystore key on Android.
class PhoneSessionStore implements SessionStore {
  // This device only: a refresh token works once, so a second phone restored
  // from a backup would sign both of them out.
  static const _secrets = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static const _key = 'session';

  /// Set once this install has touched the store. The iOS keychain outlives
  /// the app, so without it whatever is there was left by an earlier install.
  static const _ownsStore = 'session_store_is_ours';

  late final SharedPreferencesAsync _preferences = SharedPreferencesAsync();

  @override
  Future<AuthSession?> read() async {
    if (await _preferences.getBool(_ownsStore) != true) {
      await clear();
      await _preferences.setBool(_ownsStore, true);
      return null;
    }
    final kept = await _secrets.read(key: _key);
    if (kept == null) return null;
    try {
      return AuthSession.fromJson(jsonDecode(kept));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(AuthSession session) async {
    await _secrets.write(key: _key, value: jsonEncode(session.toJson()));
    await _preferences.setBool(_ownsStore, true);
  }

  @override
  Future<void> clear() => _secrets.delete(key: _key);
}
