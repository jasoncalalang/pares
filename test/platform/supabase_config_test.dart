import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/state/account_controller.dart';

/// The app waits for as many digits as the service emails, and offers the
/// code step for as long as the code works.
void main() {
  final config = File('server/supabase/config.jsonc').readAsStringSync();
  int setting(String name) =>
      int.parse(RegExp('"$name": (\\d+)').firstMatch(config)!.group(1)!);

  test('the length and life of a code are the service\'s', () {
    expect(AccountController.codeDigits, setting('otp_length'));
    expect(AccountController.codeLasts.inSeconds, setting('otp_expiry'));
  });
}
