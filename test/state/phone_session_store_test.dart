import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/state/phone_session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The app installed anew: its preferences are empty. The iOS keychain is
  /// not, because it outlives the app.
  void reinstall() => SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    reinstall();
  });

  test('keeps a session between runs, and lets go of it', () async {
    expect(await PhoneSessionStore().read(), isNull);
    final kept = session(1);
    await PhoneSessionStore().write(kept);
    final again = await PhoneSessionStore().read();
    expect(again!.refreshToken, 'refresh-1');
    expect(again.email, 'ana@example.com');
    expect(again.expiresAt.isAtSameMomentAs(kept.expiresAt), isTrue);
    await PhoneSessionStore().clear();
    expect(await PhoneSessionStore().read(), isNull);
  });

  test('a new install does not sign in the last one\'s person', () async {
    await PhoneSessionStore().read();
    await PhoneSessionStore().write(session(1));
    reinstall();
    expect(await PhoneSessionStore().read(), isNull);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test(
    'someone who signs in before anything was read stays signed in',
    () async {
      await PhoneSessionStore().write(session(1));
      expect(await PhoneSessionStore().read(), isNotNull);
    },
  );

  test('what cannot be read as a session is none', () async {
    await PhoneSessionStore().write(session(1));
    final keys = (await const FlutterSecureStorage().readAll()).keys;
    for (final junk in ['{', '{}', '[]']) {
      await const FlutterSecureStorage().write(key: keys.single, value: junk);
      expect(await PhoneSessionStore().read(), isNull, reason: junk);
    }
  });

  test('nothing about the person is in the plain preferences', () async {
    await PhoneSessionStore().write(session(1));
    final plain = await SharedPreferencesAsync().getAll();
    expect(plain.values, everyElement(isA<bool>()));
  });
}
