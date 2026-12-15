import 'package:flutter_hbb/common/miaodesk_release.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const name = 'MiaoDesk-Windows-x64.exe';
  const tag = 'v0.0.1-build.10';
  const url =
      'https://github.com/aluvien/MiaoDesk/releases/download/$tag/$name';
  final asset = {
    'name': name,
    'browser_download_url': url,
    'state': 'uploaded',
    'digest': 'sha256:${'a' * 64}',
    'size': 123
  };
  final data = {
    'tag_name': tag,
    'body': '<!-- miaodesk-win-rsa-sha256:${'a' * 512} -->',
    'draft': false,
    'prerelease': false,
    'assets': [asset]
  };
  test('offers the exact installer for a later build, comparing numbers', () {
    final result = MiaoRelease.newer(data, 'windows', '0.0.1', '9')!;
    expect(result.label, '0.0.1 (10)');
    expect(result.download.toString(), url);
  });
  test('selects the matching Mac architecture from the same release', () {
    final mac = {
      ...data,
      'assets': [
        for (final arch in ['arm64', 'x64'])
          {
            ...asset,
            'name': 'MiaoDesk-macOS-$arch.dmg',
            'browser_download_url':
                url.replaceFirst(name, 'MiaoDesk-macOS-$arch.dmg'),
          }
      ]
    };
    for (final platform in ['macos', 'macos_x64']) {
      final arch = platform == 'macos' ? 'arm64' : 'x64';
      final result = MiaoRelease.newer(mac, platform, '0.0.1', '9')!;
      expect(result.download.pathSegments.last, 'MiaoDesk-macOS-$arch.dmg');
    }
  });
  test('does not downgrade or offer a beta, draft, or iOS binary', () {
    expect(MiaoRelease.newer(data, 'windows', '0.0.1', '10'), isNull);
    expect(MiaoRelease.newer(data, 'windows', '0.1.0', '1'), isNull);
    expect(MiaoRelease.newer(data, 'ios', '0.0.1', '3'), isNull);
    for (final key in ['draft', 'prerelease']) {
      expect(MiaoRelease.newer({...data, key: true}, 'windows', '0.0.1', '9'),
          isNull);
    }
  });
  test('rejects a missing platform or a download outside this exact release',
      () {
    expect(() => MiaoRelease.newer(data, 'android', '0.0.1', '3'),
        throwsFormatException);
    expect(
        () => MiaoRelease.newer({
              ...data,
              'assets': [
                {...asset, 'browser_download_url': 'https://example.org/$name'}
              ]
            }, 'windows', '0.0.1', '3'),
        throwsFormatException);
  });
}
