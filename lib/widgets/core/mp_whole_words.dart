import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Text shrunk just enough that its longest word fits the width it is given,
/// so that at large text sizes no word breaks in two.
class MpWholeWords extends StatelessWidget {
  const MpWholeWords(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  /// The least it may shrink to, as a share of the person's text size.
  static const double minScale = 0.6;

  /// The widest word of [text] at [scaler], in pixels.
  static double _widest(String text, TextStyle style, TextScaler scaler) {
    var widest = 0.0;
    for (final word in text.split(' ')) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  @override
  Widget build(BuildContext context) {
    // What the Text really draws: its style on top of the inherited one
    // (the theme adds letter spacing), so the measure matches the paint.
    final drawn = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final wanted = scaler.scale(1);
        final floor = wanted * minScale;
        var scale = wanted;
        var widest = _widest(text, drawn, scaler);
        // Glyph advances do not scale exactly with the size, so measure at
        // each step, with the clamped scaler the text will use, instead of
        // trusting the ratio; a few steps converge.
        for (var i = 0; i < 8 && widest > box.maxWidth && scale > floor; i++) {
          scale = math.max(floor, scale * box.maxWidth / widest * 0.98);
          widest = _widest(text, drawn, scaler.clamp(maxScaleFactor: scale));
        }
        final child = Text(text, style: style);
        if (scale >= wanted) return child;
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: scale,
          child: child,
        );
      },
    );
  }
}
