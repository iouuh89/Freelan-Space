import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:growth_circle/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'language selection is restored and saved for notification sync',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({'user_language': 'ml'});
      await restoreUserLanguage();
      expect(language.value.languageCode, 'ml');
      language.value = const Locale('ta');
      await Future<void>.delayed(Duration.zero);
      expect(
        (await SharedPreferences.getInstance()).getString('user_language'),
        'ta',
      );
      language.value = const Locale('en');
    },
  );
}
