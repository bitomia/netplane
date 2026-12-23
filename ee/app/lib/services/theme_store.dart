import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class ThemeStore {
  ThemeStore._();
  static final ThemeStore instance = ThemeStore._();

  static const _fileName = 'theme.json';

  final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<void> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return;
      
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return;
      
      final name = json['theme_mode'];
      if (name is! String) return;
      
      themeMode.value = ThemeMode.values.firstWhere(
        (mode) => mode.name == name,
        orElse: () => ThemeMode.system,
      );
    } catch (e) {
      if (kDebugMode) print('theme store: load failed: $e');
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (themeMode.value == mode) return;

    themeMode.value = mode;
    
    try {
      final file = await _file();
      
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'theme_mode': mode.name}));
    } catch (e) {
      if (kDebugMode) print('theme store: save failed: $e');
    }
  }
}
