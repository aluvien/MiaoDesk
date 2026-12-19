import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

Map<String, dynamic>? _cached;
DateTime? _cachedAt;
Future<Map<String, dynamic>>? _pending;

/// Returns only optional, explicitly supported account device fields.
Future<Map<String, dynamic>> accountDeviceHardware() async {
  if (kIsWeb) return {};
  final now = DateTime.now();
  final cached = _cached;
  if (cached != null &&
      _cachedAt != null &&
      now.difference(_cachedAt!) < const Duration(minutes: 15)) {
    return _copy(cached);
  }
  final pending = _pending ??= _collect();
  try {
    final result = await pending;
    _cached = result;
    _cachedAt = DateTime.now();
    return _copy(result);
  } finally {
    if (identical(_pending, pending)) _pending = null;
  }
}

Map<String, dynamic> _copy(Map<String, dynamic> source) => {
      ...source,
      if (source['network_interfaces'] is List)
        'network_interfaces': (source['network_interfaces'] as List)
            .map((item) => Map<String, String>.from(item as Map))
            .toList(),
    };

String? _clean(Object? value, [int max = 256]) {
  if (value is! String) return null;
  final text = value.trim();
  if (text.isEmpty ||
      text.length > max ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
    return null;
  }
  return text;
}

Future<String?> _command(String executable, List<String> args) async {
  Process? process;
  try {
    process = await Process.start(executable, args, runInShell: false);
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.drain<void>();
    final result =
        await Future.wait<Object?>([process.exitCode, output, errors])
            .timeout(const Duration(seconds: 8));
    return result[0] == 0 ? result[1] as String : null;
  } catch (_) {
    process?.kill();
    return null;
  }
}

String? _memory(Object? value) {
  final bytes = int.tryParse(value?.toString() ?? '');
  if (bytes == null || bytes <= 0) return null;
  final gib = bytes / (1024 * 1024 * 1024);
  return '${gib.toStringAsFixed(gib >= 10 ? 0 : 1)} GiB';
}

@visibleForTesting
List<Map<String, String>> accountHardwareInterfaces(
    Iterable<Map<String, dynamic>> items) {
  final result = <Map<String, String>>[];
  final seen = <String>{};
  final macPattern = RegExp(r'^(?:[0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$');
  for (final item in items) {
    final mac = _clean(item['mac'], 17);
    final type = _clean(item['type'], 32);
    if (mac == null || type == null || !macPattern.hasMatch(mac)) continue;
    final normal = mac.replaceAll('-', ':').toLowerCase();
    if (!seen.add(normal)) continue;
    result.add({'type': type, 'mac': normal});
    if (result.length == 16) break;
  }
  return result;
}

@visibleForTesting
List<Map<String, String>> accountMacInterfaces(String text) {
  final items = <Map<String, dynamic>>[];
  String? type;
  for (final line in const LineSplitter().convert(text)) {
    if (line.startsWith('Hardware Port: ')) {
      final port = line.substring('Hardware Port: '.length).toLowerCase();
      type = port.contains('wi-fi') || port.contains('airport')
          ? 'wifi'
          : port.contains('ethernet')
              ? 'ethernet'
              : null;
    } else if (type != null && line.startsWith('Ethernet Address: ')) {
      items.add(
          {'type': type, 'mac': line.substring('Ethernet Address: '.length)});
      type = null;
    }
  }
  return accountHardwareInterfaces(items);
}

Future<Map<String, dynamic>> _collect() async {
  final result = <String, dynamic>{};
  void put(String key, Object? value) {
    final text = _clean(value);
    if (text != null) result[key] = text;
  }

  try {
    if (Platform.isMacOS) {
      final values = await Future.wait([
        _command('/usr/sbin/sysctl', ['-n', 'machdep.cpu.brand_string']),
        _command('/usr/sbin/sysctl', ['-n', 'hw.memsize']),
        _command('/usr/bin/sw_vers', ['-productVersion']),
        _command('/usr/sbin/system_profiler', ['SPDisplaysDataType', '-json']),
        _command('/usr/sbin/networksetup', ['-listallhardwareports']),
      ]);
      put('cpu', values[0]);
      put('memory', _memory(values[1]?.trim()));
      put('os_version', values[2]);
      try {
        final json = jsonDecode(values[3] ?? '') as Map<String, dynamic>;
        final displays = json['SPDisplaysDataType'];
        if (displays is List) {
          final names = displays
              .whereType<Map>()
              .map((d) => _clean(d['sppci_model']) ?? _clean(d['_name']))
              .whereType<String>()
              .toSet()
              .join(', ');
          put('gpu', names);
        }
      } catch (_) {}
      final interfaces = accountMacInterfaces(values[4] ?? '');
      if (interfaces.isNotEmpty) result['network_interfaces'] = interfaces;
    } else if (Platform.isWindows) {
      const script =
          r'''$ErrorActionPreference='SilentlyContinue'; [Console]::OutputEncoding=New-Object System.Text.UTF8Encoding $false;
$c=(Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name) -join ', ';
$m=(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory;
$g=(Get-CimInstance Win32_VideoController | Select-Object -ExpandProperty Name) -join ', ';
$v=(Get-CimInstance Win32_OperatingSystem).Version;
$n=@(Get-NetAdapter -Physical | ForEach-Object { $t=if (($_.NdisPhysicalMedium -as [string]) -match '802\.11|Wireless') {'wifi'} elseif (($_.NdisPhysicalMedium -as [string]) -match '802\.3|Ethernet') {'ethernet'} else {'other'}; @{type=$t;mac=$_.MacAddress} });
@{cpu=$c;memory="$m";gpu=$g;os_version=$v;network_interfaces=$n} | ConvertTo-Json -Depth 3 -Compress''';
      final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
      final output = await _command(
          '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
          ['-NoProfile', '-NonInteractive', '-Command', script]);
      if (output != null) {
        final data = jsonDecode(output) as Map<String, dynamic>;
        for (final key in ['cpu', 'gpu', 'os_version']) {
          put(key, data[key]);
        }
        put('memory', _memory(data['memory']));
        final raw = data['network_interfaces'];
        if (raw is List) {
          final items =
              raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e));
          final interfaces = accountHardwareInterfaces(items);
          if (interfaces.isNotEmpty) result['network_interfaces'] = interfaces;
        }
      }
    } else if (Platform.isAndroid || Platform.isIOS) {
      final version = RegExp(r'(?:Android|Version)\s+([0-9]+(?:\.[0-9]+)*)',
              caseSensitive: false)
          .firstMatch(Platform.operatingSystemVersion);
      put('os_version', version?.group(1));
    }
  } catch (_) {
    // Optional details can be unavailable under normal OS permissions.
  }
  return result;
}
