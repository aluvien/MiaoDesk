import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_hbb/common/miao_download.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final url = Uri.parse(
      'https://github.com/aluvien/MiaoDesk/releases/download/v0.0.1-build.10/MiaoDesk-Android-arm64.apk');
  final bytes = [1, 2, 3, 4];
  final hash = sha256.convert(bytes).toString();
  late Directory dir;
  late File file;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('miaodesk-download-test-');
    file = File('${dir.path}/update.apk');
  });
  tearDown(() async => dir.delete(recursive: true));

  test('reports received bytes and verifies the saved package after redirect',
      () async {
    final client = MockClient((r) async => r.url == url
        ? http.Response('', 302, headers: {
            'location': 'https://release-assets.githubusercontent.com/asset'
          })
        : http.Response.bytes(bytes, 200));
    final progress = <int>[];
    await downloadMiaoPackage(client, url, file, 4, hash, progress.add);
    expect(progress.last, 4);
    expect(await file.readAsBytes(), bytes);
  });
  test('uses the official asset endpoint if the direct link times out',
      () async {
    final client = MockClient((request) async {
      if (request.url == url) throw TimeoutException('connect');
      expect(request.url.toString(),
          'https://api.github.com/repos/aluvien/MiaoDesk/releases/assets/42');
      expect(request.headers['Accept'], 'application/octet-stream');
      return http.Response.bytes(bytes, 200);
    });
    await downloadMiaoPackage(client, url, file, 4, hash, (_) {}, assetId: 42);
    expect(await file.readAsBytes(), bytes);
  });

  test('rejects truncation, tampering and external redirects', () async {
    for (final response in [
      http.Response.bytes([1, 2], 200),
      http.Response.bytes([1, 2, 3, 5], 200),
      http.Response('', 302,
          headers: {'location': 'https://example.org/asset'}),
    ]) {
      await expectLater(
          downloadMiaoPackage(
              MockClient((_) async => response), url, file, 4, hash, (_) {},
              assetId: 42),
          throwsFormatException);
    }
  });
  final payload = List.generate(262147, (i) => i % 251);
  final digest = sha256.convert(payload).toString();
  test('four ranges resume saved bytes after interruption', () async {
    final starts = <int>[];
    var offline = true;
    final client = MockClient((r) async {
      final range = r.headers['range']!.substring(6).split('-').map(int.parse);
      final start = range.first, end = range.last;
      starts.add(start);
      if (offline && start == 0) throw const SocketException('offline');
      return http.Response.bytes(payload.sublist(start, end + 1), 206,
          headers: {'content-range': 'bytes $start-$end/${payload.length}'});
    });
    final progress = <int>[];
    await expectLater(
        downloadMiaoPackage(
            client, url, file, payload.length, digest, progress.add),
        throwsA(isA<SocketException>()));
    expect(starts.length, 4);
    starts.clear();
    offline = false;
    await downloadMiaoPackage(
        client, url, file, payload.length, digest, progress.add);
    expect(starts, [0]);
    expect(progress.last, payload.length);
    expect(await file.readAsBytes(), payload);
  });

  test('ignoring Range restarts as one verified full request', () async {
    var full = 0;
    await downloadMiaoPackage(MockClient((r) async {
      if (!r.headers.containsKey('range')) full++;
      return http.Response.bytes(payload, 200);
    }), url, file, payload.length, digest, (_) {});
    expect(full, 1);
    expect(await file.readAsBytes(), payload);
  });

  test('invalid range offsets never produce an installer', () async {
    await expectLater(
        downloadMiaoPackage(
            MockClient((r) async => http.Response.bytes(bytes, 206,
                headers: {'content-range': 'bytes 0-3/4'})),
            url,
            file,
            payload.length,
            digest,
            (_) {}),
        throwsFormatException);
    expect(await file.exists(), isFalse);
  });
}
