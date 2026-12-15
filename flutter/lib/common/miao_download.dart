import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

const _host = String.fromEnvironment('MIAODESK_SERVER');
const miaoMirror = _host == '' ? '' : 'https://$_host/downloads';

Uri? miaoMirrorFor(Uri github) {
  if (miaoMirror.isEmpty ||
      !RegExp(r'^/aluvien/MiaoDesk/releases/download/v\d+\.\d+\.\d+-build\.\d+/MiaoDesk-(macOS-(arm64|x64)\.dmg|Android-arm64\.apk|Windows-x64\.exe)$')
          .hasMatch(github.path)) return null;
  return Uri.parse('$miaoMirror/${github.pathSegments.skip(4).join('/')}');
}

Future<void> downloadMiaoPackage(http.Client client, Uri uri, File target,
    int size, String digest, void Function(int) progress,
    {int? assetId, Directory? cache, bool Function()? cancelled}) async {
  if (uri.origin != 'https://github.com' ||
      !uri.path.startsWith('/aluvien/MiaoDesk/releases/download/') ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      size <= 0 ||
      size > 1024 * 1024 * 1024 ||
      !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
    throw const FormatException('Invalid package metadata');
  }
  final mirror = miaoMirrorFor(uri);
  final sources = [
    if (mirror != null) mirror,
    uri,
    if (assetId != null && assetId > 0)
      Uri.https(
          'api.github.com', '/repos/aluvien/MiaoDesk/releases/assets/$assetId'),
  ];
  for (final source in sources) {
    if (cancelled?.call() == true) throw const HttpException('Cancelled');
    final key = sha256.convert('$source:$size:$digest'.codeUnits);
    final parts =
        Directory('${cache?.path ?? target.parent.path}/miaodesk-$key.parts');
    try {
      if (size >= 256 * 1024) {
        try {
          await _ranges(client, source, parts, target, size, progress);
        } on _NoRange {
          progress(0);
          await _single(client, source, target, size, progress);
        }
      } else {
        await _single(client, source, target, size, progress);
      }
      if (await target.length() != size ||
          (await sha256.bind(target.openRead()).first).toString() != digest) {
        throw const FormatException('Invalid download');
      }
      if (await parts.exists()) await parts.delete(recursive: true);
      return;
    } catch (e) {
      if (e is FormatException) {
        if (await parts.exists()) await parts.delete(recursive: true);
        if (await target.exists()) await target.delete();
        rethrow;
      }
      if (source == sources.last ||
          cancelled?.call() == true ||
          (e is! TimeoutException &&
              e is! SocketException &&
              e is! HttpException &&
              e is! http.ClientException)) rethrow;
      progress(0);
    }
  }
}

class _NoRange implements Exception {}

Future<http.StreamedResponse> _request(http.Client client, Uri uri,
    {String? range}) async {
  for (var hop = 0; hop < 4; hop++) {
    final request = http.Request('GET', uri)..followRedirects = false;
    request.headers['User-Agent'] = 'MiaoDesk';
    request.headers['Accept-Encoding'] = 'identity';
    if (range != null) request.headers['Range'] = range;
    if (uri.host == 'api.github.com')
      request.headers['Accept'] = 'application/octet-stream';
    final response = await client
        .send(request)
        .timeout(Duration(seconds: uri.host == _host ? 4 : 8));
    if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
      await response.stream.listen(null).cancel();
      final next = uri.resolve(response.headers['location'] ?? '');
      if (next.scheme != 'https' ||
          next.port != 443 ||
          next.userInfo.isNotEmpty ||
          !const {
            'release-assets.githubusercontent.com',
            'objects.githubusercontent.com'
          }.contains(next.host)) {
        throw const FormatException('Untrusted redirect');
      }
      uri = next;
      continue;
    }
    if (range != null && [200, 416].contains(response.statusCode)) {
      await response.stream.listen(null).cancel();
      throw _NoRange();
    }
    if (response.statusCode != (range == null ? 200 : 206)) {
      await response.stream.listen(null).cancel();
      throw HttpException('HTTP ${response.statusCode}');
    }
    return response;
  }
  throw const FormatException('Too many redirects');
}

Future<void> _write(http.StreamedResponse response, File file, int count,
    void Function(int) add,
    {required bool append, required bool primary}) async {
  if (response.contentLength != null && response.contentLength != count) {
    await response.stream.listen(null).cancel();
    throw const FormatException('Invalid length');
  }
  final out = await file.open(mode: append ? FileMode.append : FileMode.write);
  final clock = Stopwatch()..start();
  var received = 0;
  try {
    await for (final chunk
        in response.stream.timeout(Duration(seconds: primary ? 6 : 30))) {
      received += chunk.length;
      if (received > count) throw const FormatException('Oversized download');
      await out.writeFrom(chunk);
      add(chunk.length);
      if (primary &&
          clock.elapsedMilliseconds >= 8000 &&
          received * 1000 < 16384 * clock.elapsedMilliseconds &&
          received < count) {
        throw TimeoutException('Slow mirror');
      }
    }
  } finally {
    await out.close();
  }
  if (received != count) throw const HttpException('Interrupted download');
}

Future<void> _single(http.Client client, Uri uri, File file, int size,
    void Function(int) progress) async {
  var total = 0;
  await _write(
      await _request(client, uri), file, size, (n) => progress(total += n),
      append: false, primary: uri.host == _host);
}

Future<void> _ranges(http.Client client, Uri uri, Directory dir, File target,
    int size, void Function(int) progress) async {
  await dir.create(recursive: true);
  final files = List.generate(4, (i) => File('${dir.path}/$i'));
  var total = 0;
  Future<void> part(int i) async {
    final file = files[i];
    final first = size * i ~/ 4;
    final last = size * (i + 1) ~/ 4 - 1;
    final saved = await file.exists() ? await file.length() : 0;
    final start = first + saved;
    if (start > last + 1) throw const FormatException('Invalid partial file');
    if (saved > 0) progress(total += saved);
    if (start > last) return;
    final response = await _request(client, uri, range: 'bytes=$start-$last');
    if (response.headers['content-range'] != 'bytes $start-$last/$size') {
      await response.stream.listen(null).cancel();
      throw const FormatException('Invalid range');
    }
    await _write(response, file, last - start + 1, (n) => progress(total += n),
        append: true, primary: uri.host == _host);
  }

  // Finish all writers before a retry, fallback or cleanup touches the files.
  await Future.wait(List.generate(4, part));
  final sink = target.openWrite();
  try {
    for (final file in files) {
      await sink.addStream(file.openRead());
    }
  } finally {
    await sink.close();
  }
}
