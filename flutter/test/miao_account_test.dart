import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/models/miao_account.dart';

void main() {
  test('uses configured HTTPS for the derived rendezvous API', () {
    expect(
        resolveMiaoAccountOrigin('http://example.test:21114',
            'https://example.test', 'example.test'),
        'https://example.test');
    expect(
        resolveMiaoAccountOrigin(
            'https://example.test', 'https://example.test', 'example.test'),
        'https://example.test');
  });

  test('rejects untrusted hosts and insecure configuration', () {
    expect(
        resolveMiaoAccountOrigin(
            'https://other.test', 'https://example.test', 'example.test'),
        isNull);
    expect(
        resolveMiaoAccountOrigin(
            'http://example.test:21114', 'http://example.test', 'example.test'),
        isNull);
    expect(
        resolveMiaoAccountOrigin(
            'https://example.test:444', 'https://example.test', 'example.test'),
        isNull);
  });

  test('credentials cannot be posted to HTTP', () async {
    await expectLater(
        miaoRequest('http://example.test', '/api/login', {'password': 'test'}),
        throwsFormatException);
  });
}
