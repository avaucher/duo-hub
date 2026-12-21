import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class LocalStore {
  static const _kBaseUrl = 'duo_hub_base_url';
  static const _kToken = 'duo_hub_personal_token';
  static const _kSnapshot = 'duo_hub_cached_snapshot_v1';
  static const _kQueue = 'duo_hub_mutation_queue_v1';

  final FlutterSecureStorage _secure = const FlutterSecureStorage();

  Future<PairingCredentials?> readCredentials() async {
    final baseUrl = await _secure.read(key: _kBaseUrl);
    final token = await _secure.read(key: _kToken);
    if (baseUrl == null || baseUrl.isEmpty || token == null || token.isEmpty) {
      return null;
    }
    return PairingCredentials(baseUrl: baseUrl, token: token);
  }

  Future<void> saveCredentials(PairingCredentials creds) async {
    await _secure.write(key: _kBaseUrl, value: creds.baseUrl.replaceAll(RegExp(r'/+$'), ''));
    await _secure.write(key: _kToken, value: creds.token.trim());
  }

  Future<void> clearAll() async {
    await _secure.delete(key: _kBaseUrl);
    await _secure.delete(key: _kToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSnapshot);
    await prefs.remove(_kQueue);
  }

  Future<SyncSnapshot?> readSnapshot() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSnapshot);
    if (raw == null || raw.isEmpty) return null;
    try {
      return SyncSnapshot.decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSnapshot(SyncSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSnapshot, snapshot.encode());
  }

  Future<List<PendingMutation>> readQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kQueue);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => PendingMutation.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveQueue(List<PendingMutation> queue) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kQueue, jsonEncode(queue.map((m) => m.toJson()).toList()));
  }
}
