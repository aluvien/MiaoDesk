import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/generated_bridge.dart' show RustdeskImpl;
import 'package:flutter_hbb/mobile/privacy_screen.dart';
import 'package:flutter_hbb/mobile/privacy_screen_image.dart';
import 'package:flutter_hbb/mobile/widgets/privacy_screen_editor.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetAppNameSync({dynamic hint}) => 'MiaoDesk';
}

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xff336699), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return Uint8List.sublistView(data!);
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('preset and preview explain that the remote display is unchanged',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: PrivacyScreenEditor()));
    final notice = find.text('Local preview only · Remote display unchanged');
    expect(notice, findsOneWidget);
    await tester.tap(notice);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('Local preview'), findsOneWidget);
    expect(notice, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Use'))
            .enabled,
        isFalse);
  });

  test(
      'saved cover is scoped, survives reopening and stops auto-start when disabled',
      () async {
    final dir = await Directory.systemTemp.createTemp('privacy-screen');
    addTearDown(() => dir.delete(recursive: true));
    final image = await _png(1920, 1080);
    await PrivacyScreen(image, enabled: true).save('mac', directory: dir);
    final saved = await PrivacyScreen.read('mac', directory: dir);
    expect(saved.enabled, isTrue);
    expect(saved.request, startsWith('$macScreenKey:iVBOR'));
    expect(saved.requestFor(shared: true),
        saved.request.replaceFirst(macScreenKey, 'miaodesk_shared_screen_v1'));
    expect(const PrivacyScreen(null).requestFor(shared: true),
        'miaodesk_shared_screen_v1');
    expect(
        (await PrivacyScreen.read('other', directory: dir)).enabled, isFalse);
    await PrivacyScreen(saved.image).save('mac', directory: dir);
    final off = await PrivacyScreen.read('mac', directory: dir);
    expect(off.enabled, isFalse);
    expect(off.image, image);
  });

  testWidgets('Use returns the chosen cover, preview alone never activates it',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    final selections = <Uint8List?>[];
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => PrivacyScreenEditor(
                            onUse: selections.add))),
                child: const Text('Open')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(selections, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use'));
    await tester.pumpAndSettle();
    expect(selections.single, isNull);
    expect(find.text('Open'), findsOneWidget);
  });

  test('privacy preview accepts full HD and rejects an oversized file',
      () async {
    final bytes = await _png(1920, 1080);
    final preview = await decodePrivacyScreen(bytes);
    addTearDown(() => preview?.dispose());
    expect(preview?.width, 1920);
    expect(preview?.height, 1080);
    final oversized = Uint8List(maxPrivacyScreenBytes + 1)..setAll(0, bytes);
    expect(await decodePrivacyScreen(oversized), isNull);
  });

  test('privacy preview scales the longer edge proportionally', () async {
    final preview = await decodePrivacyScreen(await _png(1920, 2560));
    addTearDown(() => preview?.dispose());
    expect(preview?.width, 1440);
    expect(preview?.height, 1920);
  });

  test('privacy preview rejects undersized and corrupt images', () async {
    expect(await decodePrivacyScreen(await _png(1919, 1080)), isNull);
    expect(await decodePrivacyScreen(await _png(1920, 1079)), isNull);
    final corrupt = Uint8List.fromList([0xff, 0xd8, 0xff, 0, 0, 0, 0, 0]);
    expect(await decodePrivacyScreen(corrupt), isNull);
  });
}
