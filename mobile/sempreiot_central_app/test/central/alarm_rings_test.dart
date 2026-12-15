import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/device_command_widgets.dart';

/// The red rings of a unit in alarm on Rede: seen at any zoom, and between
/// two sets of rings.
void main() {
  /// How many screen pixels are clearly red at [zoom], [t] into a set.
  Future<int> redPixels(double zoom, double t) async {
    const side = 200;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..translate(side / 2, side / 2)
      ..scale(zoom);
    paintAlarmRings(canvas, Offset.zero,
        inner: 19, outer: 52, t: t, px: 1 / zoom);
    final image = await recorder.endRecording().toImage(side, side);
    final data = (await image.toByteData())!;
    var red = 0;
    for (var i = 0; i < side * side; i++) {
      if (data.getUint8(i * 4) > 150) red++;
    }
    return red;
  }

  for (final zoom in [1.0, 0.5, 0.25, 0.1]) {
    testWidgets('a large red spot at zoom $zoom, rings out or at rest',
        (tester) async {
      await tester.runAsync(() async {
        for (final t in [0.0, 0.3, 0.7, 1.2]) {
          expect(await redPixels(zoom, t), greaterThan(300), reason: 't $t');
        }
      });
    });
  }
}
