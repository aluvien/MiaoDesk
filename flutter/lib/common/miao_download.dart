import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

Future<void> downloadMiaoPackage(http.Client client, Uri uri, File target,
    int size, String digest, void Function(int) progress) async {
  const limit = Duration(seconds: 30);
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
  for (var hop = 0; hop < 4; hop++) {
    final request = http.Request('GET', uri)..followRedirects = false;
    request.headers['User-Agent'] = 'MiaoDesk';
    final response = await client.send(request).timeout(limit);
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
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    if (response.contentLength != null && response.contentLength != size) {
      throw const FormatException('Invalid length');
    }
    var received = 0;
    final sink = target.openWrite();
    try {
      await sink.addStream(response.stream.timeout(limit).map((chunk) {
        received += chunk.length;
        if (received > size) throw const FormatException('Oversized download');
        progress(received);
        return chunk;
      }));
    } finally {
      await sink.close();
    }
    if (received != size ||
        (await sha256.bind(target.openRead()).first).toString() != digest) {
      throw const FormatException('Invalid download');
    }
    return;
  }
  throw const FormatException('Too many redirects');
}
