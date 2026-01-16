import 'package:flutter/material.dart';

class LanguageProvider extends ChangeNotifier {
  static final LanguageProvider _instance = LanguageProvider._internal();
  factory LanguageProvider() => _instance;
  LanguageProvider._internal();

  Locale _currentLocale = const Locale('en');

  Locale get currentLocale => _currentLocale;
  bool get isMalayalam => _currentLocale.languageCode == 'ml';

  void toggleLanguage() {
    if (_currentLocale.languageCode == 'en') {
      _currentLocale = const Locale('ml');
    } else {
      _currentLocale = const Locale('en');
    }
    notifyListeners();
  }
}
