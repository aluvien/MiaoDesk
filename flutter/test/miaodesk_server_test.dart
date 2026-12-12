import 'package:flutter_hbb/common/miaodesk_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic>? seed(Map<String, dynamic> existing) =>
      initialMiaoDeskOptions(existing, host: 'desk.example', key: 'test-key');

  test('new install uses the bundled server and keeps unrelated settings', () {
    final options = seed({'language': 'zh'})!;
    expect(options['custom-rendezvous-server'], 'desk.example');
    expect(options['relay-server'], 'desk.example:21117');
    expect(options['key'], 'test-key');
    expect(options['language'], 'zh');
    expect(initialMiaoDeskOptions({}, host: '', key: ''), isNull);
  });

  test('a user-provided server takes precedence over the bundled one', () {
    final options = seed({'custom-rendezvous-server': 'mine.example'})!;
    expect(options['custom-rendezvous-server'], 'mine.example');
    expect(options.containsKey('key'), isFalse);
    expect(options.containsKey('relay-server'), isFalse);
  });

  test('clearing a preset does not reapply it on restart', () {
    final options = seed({})!
      ..remove('custom-rendezvous-server')
      ..remove('relay-server')
      ..remove('key');
    expect(seed(options), isNull);
  });
}
