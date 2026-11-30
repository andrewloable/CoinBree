import 'dart:convert';
import 'dart:io';

// Self-test switches, set at build time (--dart-define), by an environment
// variable, or by coinbree-spike/settings.json in the app's support folder
// (copied there with devicectl), so one phone build can be started with
// different settings.
const _defines = {
  'SPIKE_PLATFORM': String.fromEnvironment('SPIKE_PLATFORM'),
  'SPIKE_LINK': String.fromEnvironment('SPIKE_LINK'),
  'SPIKE_SHOWLINK': String.fromEnvironment('SPIKE_SHOWLINK'),
  'SPIKE_SELFTEST': String.fromEnvironment('SPIKE_SELFTEST'),
  'SPIKE_SILENT': String.fromEnvironment('SPIKE_SILENT'),
  'SPIKE_KEY': String.fromEnvironment('SPIKE_KEY'),
  'SPIKE_WRITES': String.fromEnvironment('SPIKE_WRITES'),
  'SPIKE_EVERY': String.fromEnvironment('SPIKE_EVERY'),
  'SPIKE_COUNT': String.fromEnvironment('SPIKE_COUNT'),
  'SPIKE_TIMED': String.fromEnvironment('SPIKE_TIMED'),
  'SPIKE_BENCH': String.fromEnvironment('SPIKE_BENCH'),
  'SPIKE_SKIP_UNLOCK': String.fromEnvironment('SPIKE_SKIP_UNLOCK'),
  'SPIKE_SCAN': String.fromEnvironment('SPIKE_SCAN'),
  'SPIKE_REJOIN': String.fromEnvironment('SPIKE_REJOIN'),
};

var _file = <String, String>{};

/// Reads settings.json from [supportDir], if there is one.
void loadSpikeSettings(String supportDir) {
  try {
    final f = File('$supportDir/coinbree-spike/settings.json');
    _file = (jsonDecode(f.readAsStringSync()) as Map).map(
      (k, v) => MapEntry('$k', '$v'),
    );
  } on Object {
    _file = {};
  }
}

String spikeOpt(String name) {
  final env = Platform.environment[name];
  if (env != null && env.isNotEmpty) return env;
  final f = _file[name];
  if (f != null && f.isNotEmpty) return f;
  return _defines[name] ?? '';
}

/// The names of the settings that came from the file, for the log.
Iterable<String> get spikeFileSettings => _file.keys;

bool spikeFlag(String name) => spikeOpt(name) == 'true';

int spikeInt(String name) => int.tryParse(spikeOpt(name)) ?? 0;
