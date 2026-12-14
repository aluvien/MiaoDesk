import 'dart:typed_data';
import 'dart:ui' as ui;

const maxPrivacyScreenBytes = 5 * 1024 * 1024;

/// The caller owns the returned preview and must dispose it.
Future<ui.Image?> decodePrivacyScreen(Uint8List bytes) async {
  if (bytes.length < 8 || bytes.length > maxPrivacyScreenBytes) return null;
  final header = ByteData.sublistView(bytes);
  final png =
      header.getUint32(0) == 0x89504e47 && header.getUint32(4) == 0x0d0a1a0a;
  final jpeg = header.getUint16(0) == 0xffd8 && bytes[2] == 0xff;
  if (!png && !jpeg) return null;

  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    if (width < 1920 || height < 1080) return null;
    final longest = width > height ? width : height;
    codec = await descriptor.instantiateCodec(
      targetWidth: (width * 1920 / longest).round().clamp(1, 1920).toInt(),
      targetHeight: (height * 1920 / longest).round().clamp(1, 1920).toInt(),
    );
    return (await codec.getNextFrame()).image;
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
