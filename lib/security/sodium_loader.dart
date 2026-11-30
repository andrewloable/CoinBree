import 'package:sodium/sodium_sumo.dart';

Future<SodiumSumo>? _sodium;

/// libsodium, loaded once and shared (the log cipher and the local password).
Future<SodiumSumo> loadSodium() =>
    _sodium ??= Future<SodiumSumo>.sync(SodiumSumoInit.init);
