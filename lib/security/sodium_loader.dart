import 'package:sodium/sodium_sumo.dart';

SodiumSumo? _sodium;

/// libsodium, loaded once and shared (the log cipher and the local password).
/// The instance is cached, not a future, so every caller gets a future of its
/// own zone (a cached future made inside one widget test's fake clock hung
/// the next test).
Future<SodiumSumo> loadSodium() async =>
    _sodium ??= await SodiumSumoInit.init();
