import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_typography.dart';

/// The child's initial in a circle, for the Profile tab of the system tab
/// bar. That bar can't take a Flutter widget, only an image file, so the
/// monogram is drawn to PNGs: (unselected, selected), keyed by
/// (letter, fill, ink, selected fill, selected ink).
final monogramTabIconProvider = FutureProvider.autoDispose
    .family<(String, String), (String, Color, Color, Color, Color)>((
      ref,
      key,
    ) async {
      final (letter, fill, ink, selFill, selInk) = key;
      final dir = await Directory.systemTemp.createTemp('tab_monogram');
      ref.onDispose(() => dir.delete(recursive: true).ignore());
      Future<String> draw(String name, Color bg, Color fg) async {
        final file = File('${dir.path}/$name.png');
        await file.writeAsBytes(await _monogramPng(letter, bg, fg));
        return file.path;
      }

      return (
        await draw('profile', fill, ink),
        await draw('profile_selected', selFill, selInk),
      );
    });

/// 78px: 26pt at 3x. The bar clips it to a circle.
Future<List<int>> _monogramPng(String letter, Color bg, Color fg) async {
  const px = 78.0;
  const scale = px / 26;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawCircle(const Offset(px / 2, px / 2), px / 2, Paint()..color = bg);
  final text = TextPainter(
    text: TextSpan(
      text: letter,
      style: AppTypography.typeMonogram.copyWith(
        color: fg,
        fontSize: 13 * scale,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, Offset((px - text.width) / 2, (px - text.height) / 2));
  final image = await recorder.endRecording().toImage(px.toInt(), px.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}
