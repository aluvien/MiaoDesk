import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../consts.dart';
import 'privacy_screen_image.dart';

const macScreenKey = 'miaodesk_mac_screen_v1';

bool isPrivacyScreenKey(String key) =>
    key == macScreenKey || key == kSharedScreen;

class PrivacyScreen {
  const PrivacyScreen(this.image, {this.enabled = false});

  // An empty selection is the built-in cover. A missing file is disabled.
  final Uint8List? image;
  final bool enabled;

  String get request => requestFor(macScreenKey);

  String requestFor(String key) =>
      image == null ? key : '$key:${base64Encode(image!)}';

  static Future<File> _file(String scope, Directory? directory) async {
    final root = directory ?? await getApplicationSupportDirectory();
    final key = const Uuid().v5(Uuid.NAMESPACE_URL, scope);
    return File('${root.path}/privacy-screens/$key');
  }

  static Future<PrivacyScreen> read(String scope,
      {Directory? directory}) async {
    final file = await _file(scope, directory);
    if (!await file.exists()) return const PrivacyScreen(null);
    final data = await file.readAsBytes();
    if (data.isEmpty ||
        data.first > 1 ||
        data.length > maxPrivacyScreenBytes + 1) {
      throw const FormatException('Invalid privacy screen');
    }
    return PrivacyScreen(
        data.length == 1 ? null : Uint8List.sublistView(data, 1),
        enabled: data.first == 1);
  }

  Future<void> save(String scope, {Directory? directory}) async {
    final file = await _file(scope, directory);
    await file.parent.create(recursive: true);
    final bytes = BytesBuilder(copy: false)..addByte(enabled ? 1 : 0);
    if (image != null) bytes.add(image!);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(bytes.takeBytes(), flush: true);
    await temp.rename(file.path);
  }
}
