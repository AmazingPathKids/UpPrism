import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upprism/core/theme/app_colors.dart';
import 'package:upprism/core/theme/app_theme.dart';

void main() {
  for (final (scheme, icons) in [
    (AppColors.sproutLight, Brightness.dark),
    (AppColors.sproutDark, Brightness.light),
  ]) {
    test('status bar is clear with ${icons.name} icons', () {
      for (final style in [
        systemBarStyle(scheme),
        buildTheme(scheme).appBarTheme.systemOverlayStyle!,
      ]) {
        expect(style.statusBarColor, Colors.transparent);
        expect(style.statusBarIconBrightness, icons);
      }
    });
  }
}
