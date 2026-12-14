import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_hbb/utils/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reusing the native pixels after the copy preserves the displayed frame',
      () async {
    final pixels = Uint8List.fromList([12, 34, 56, 255]);
    var releases = 0;
    final frame = await img.decodeImageFromPixels(
      pixels,
      1,
      1,
      ui.PixelFormat.rgba8888,
      onPixelsCopied: () {
        releases++;
        pixels.fillRange(0, pixels.length, 0);
      },
    );
    expect(releases, 1);
    expect(frame, isNotNull);
    addTearDown(frame!.dispose);
    final bytes = await frame.toByteData();
    expect(bytes!.buffer.asUint8List(), [12, 34, 56, 255]);
  });
}
