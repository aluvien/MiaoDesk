const _host = String.fromEnvironment('MIAODESK_SERVER');
const _key = String.fromEnvironment('MIAODESK_SERVER_KEY');
const _checked = 'miaodesk-test-server-preset-checked';

bool get hasMiaoDeskPreset => _host.isNotEmpty && _key.isNotEmpty;

bool usesMiaoDeskPreset(Map<String, dynamic> options) =>
    hasMiaoDeskPreset &&
    (options['custom-rendezvous-server'] == _host ||
        options['relay-server'] == '$_host:21117' ||
        options['key'] == _key);

Map<String, dynamic>? initialMiaoDeskOptions(Map<String, dynamic> options,
    {String host = _host, String key = _key}) {
  if (host.isEmpty || key.isEmpty || options.containsKey(_checked)) return null;
  const fields = [
    'custom-rendezvous-server',
    'relay-server',
    'api-server',
    'key'
  ];
  final custom =
      fields.any((name) => (options[name] as String?)?.isNotEmpty == true);
  return {
    ...options,
    if (!custom) ...{
      'custom-rendezvous-server': host,
      'relay-server': '$host:21117',
      'key': key,
    },
    _checked: 'Y',
  };
}
