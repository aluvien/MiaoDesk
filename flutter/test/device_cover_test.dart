import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/mobile/device_cover.dart';
import 'package:flutter_hbb/mobile/pages/account_page.dart';
import 'package:image/image.dart' as image;

Future<ui.Image> makeFrame({int width = 640, int height = 360}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xff336699), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final frame = await picture.toImage(width, height);
  picture.dispose();
  return frame;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late String scope;
  late MobileDeviceCovers covers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('device_cover_test');
    scope = 'server-a/user-a';
    covers = MobileDeviceCovers(
      supportDirectory: () async => Directory('${dir.path}/support'),
      cacheDirectory: () async => Directory('${dir.path}/cache'),
      scope: () => scope,
    );
  });

  tearDown(() async {
    covers.dispose();
    await dir.delete(recursive: true);
  });

  test('persists opt-in and thumbnail, scoped to account and full target',
      () async {
    await covers.setEnabled('123 456@example', true);
    final frame = await makeFrame();
    await covers.save('123456@example', frame);
    frame.dispose();
    expect(await covers.coverFor('123456@example')!.file.exists(), isTrue);
    expect(covers.coverFor('123456@other'), isNull);
    scope = 'server-b/user-a';
    expect(covers.isEnabled('123456@example'), isFalse);
    expect(covers.coverFor('123456@example'), isNull);
    scope = 'server-a/user-a';
    final restored = MobileDeviceCovers(
      supportDirectory: () async => Directory('${dir.path}/support'),
      cacheDirectory: () async => Directory('${dir.path}/cache'),
      scope: () => scope,
    );
    await restored.load();
    expect(restored.isEnabled('123456@example'), isTrue);
    expect(await restored.coverFor('123456@example')!.file.exists(), isTrue);
    restored.dispose();
  });

  test('clear and disable invalidate a pending capture', () async {
    await covers.setEnabled('peer', true);
    final frame = await makeFrame();
    await covers.save('peer', frame);
    final pending = covers.save('peer', frame);
    final clear = covers.clear('peer');
    await Future.wait([pending, clear]);
    expect(covers.coverFor('peer'), isNull);
    final afterClear = MobileDeviceCovers(
      supportDirectory: () async => Directory('${dir.path}/support'),
      cacheDirectory: () async => Directory('${dir.path}/cache'),
      scope: () => scope,
    );
    await afterClear.load();
    expect(afterClear.isEnabled('peer'), isTrue);
    expect(afterClear.coverFor('peer'), isNull);
    afterClear.dispose();
    final second = covers.save('peer', frame);
    final disable = covers.setEnabled('peer', false);
    await Future.wait([second, disable]);
    frame.dispose();
    expect(covers.coverFor('peer'), isNull);
    expect(covers.isEnabled('peer'), isFalse);
    final restored = MobileDeviceCovers(
      supportDirectory: () async => Directory('${dir.path}/support'),
      cacheDirectory: () async => Directory('${dir.path}/cache'),
      scope: () => scope,
    );
    await restored.load();
    expect(restored.coverFor('peer'), isNull);
    expect(restored.isEnabled('peer'), isFalse);
    restored.dispose();
  });

  test('wallpaper replaces only wallpaper and survives restart within its scope',
      () async {
    MobileDeviceCovers wallpapers() => MobileDeviceCovers(
          supportDirectory: () async => Directory('${dir.path}/support'),
          cacheDirectory: () async => Directory('${dir.path}/cache'),
          scope: () => scope,
          wallpapersOnly: true,
        );
    final current = wallpapers();
    addTearDown(current.dispose);
    const id = '123456';
    await covers.setEnabled(id, true);
    final frame = await makeFrame();
    await covers.save(id, frame);
    await current.load();
    expect(current.coverFor(id), isNull);
    final key = current.scopeFor(id);
    final a = image.encodeJpg(image.Image(width: 40, height: 20));
    final b = image.encodeJpg(image.Image(width: 48, height: 24));
    await current.updateWallpaper(id, base64Encode(a), key);
    await current.save(id, frame);
    frame.dispose();
    expect(await current.coverFor(id)!.file.readAsBytes(), a);
    expect(current.coverFor('other'), isNull);
    scope = 'server-a/user-b';
    await current.updateWallpaper(id, base64Encode(b), key);
    expect(current.coverFor(id), isNull);
    scope = 'server-b/user-a';
    expect(current.coverFor(id), isNull);
    scope = 'server-a/user-a';
    await current.updateWallpaper(id, base64Encode(b), key);
    final restored = wallpapers();
    addTearDown(restored.dispose);
    await restored.load();
    expect(await restored.coverFor(id)!.file.readAsBytes(), b);
    await restored.updateWallpaper(id, '', key);
    expect(restored.coverFor(id), isNull);
    expect(await covers.coverFor(id)!.file.exists(), isTrue);
  });

  test('iOS profile masks mobile numbers and preserves display names', () {
    expect(iosAccountLabel('15812345691'), '158•••••91');
    expect(iosAccountLabel('+86 158 1234 5691'), '158•••••91');
    expect(iosAccountLabel('Studio 2026'), 'Studio 2026');
  });

  test('the legacy cover size preserves full portrait and landscape frames',
      () async {
    final iosCovers = MobileDeviceCovers(
      supportDirectory: () async => Directory('${dir.path}/support'),
      cacheDirectory: () async => Directory('${dir.path}/cache'),
      scope: () => scope,
      maxLongEdge: 960,
    );
    addTearDown(iosCovers.dispose);
    await iosCovers.setEnabled('peer', true);

    for (final (width, height) in [(800, 1600), (1600, 800), (300, 600)]) {
      final frame = await makeFrame(width: width, height: height);
      await iosCovers.save('peer', frame);
      frame.dispose();
      final bytes = await iosCovers.coverFor('peer')!.file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final thumbnail = (await codec.getNextFrame()).image;
      final (expectedWidth, expectedHeight) = switch ((width, height)) {
        (800, 1600) => (480, 960),
        (1600, 800) => (960, 480),
        _ => (300, 600),
      };
      expect(
          (thumbnail.width, thumbnail.height), (expectedWidth, expectedHeight));
      thumbnail.dispose();
      codec.dispose();
    }
  });
}
