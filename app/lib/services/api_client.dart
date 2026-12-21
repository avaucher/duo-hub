import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';

class UpgradeRequiredException implements Exception {
  UpgradeRequiredException(this.version);
  final VersionCheckResult version;
  @override
  String toString() => version.message;
}

class ApiException implements Exception {
  ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;
  @override
  String toString() => 'API error ($statusCode): $message';
}

class DuoHubApiClient {
  DuoHubApiClient({
    required this.baseUrl,
    required this.token,
    required this.appVersion,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String token;
  final String appVersion;
  final http.Client _client;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'X-App-Version': appVersion,
      };

  Uri _uri(String path) => Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}$path');

  Future<SyncSnapshot> sync() async {
    final resp = await _client
        .get(_uri('/api/sync'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      throw _parseError(resp);
    }
    return SyncSnapshot.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> sendMutation(PendingMutation m) async {
    final uri = _uri(m.path);
    late http.Response resp;
    switch (m.method.toUpperCase()) {
      case 'POST':
        resp = await _client
            .post(uri, headers: _headers, body: m.body != null ? jsonEncode(m.body) : null)
            .timeout(const Duration(seconds: 20));
        break;
      case 'PUT':
        resp = await _client
            .put(uri, headers: _headers, body: m.body != null ? jsonEncode(m.body) : null)
            .timeout(const Duration(seconds: 20));
        break;
      case 'DELETE':
        resp = await _client
            .delete(uri, headers: _headers)
            .timeout(const Duration(seconds: 20));
        break;
      default:
        throw ApiException(400, 'Unsupported HTTP method ${m.method}');
    }

    if (resp.statusCode == 426) {
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      throw UpgradeRequiredException(
        VersionCheckResult.fromJson((decoded['version'] as Map<String, dynamic>?) ?? const {}),
      );
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw _parseError(resp);
    }
    return (jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<void> registerFcmToken(String fcmToken) async {
    final resp = await _client
        .post(
          _uri('/api/devices/fcm'),
          headers: _headers,
          body: jsonEncode({'fcm_token': fcmToken}),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw _parseError(resp);
    }
  }

  Future<Map<String, bool>> updateNotificationPrefs(Map<String, bool> patch) async {
    final resp = await _client
        .put(
          _uri('/api/notifications/prefs'),
          headers: _headers,
          body: jsonEncode(patch),
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw _parseError(resp);
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final raw = (data['prefs'] as Map<String, dynamic>?) ?? const {};
    return {for (final e in raw.entries) e.key: e.value == true};
  }

  Future<Map<String, dynamic>> triggerArchive({int olderThanDays = 30}) async {
    final resp = await _client
        .post(
          _uri('/api/archive/run'),
          headers: _headers,
          body: jsonEncode({'older_than_days': olderThanDays}),
        )
        .timeout(const Duration(seconds: 25));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw _parseError(resp);
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  /// Downloads the authenticated latest APK and opens Android's native package installer.
  Future<void> downloadAndInstallApk(
    String downloadUrl, {
    void Function(double progress)? onProgress,
  }) async {
    final uri = downloadUrl.startsWith('http') ? Uri.parse(downloadUrl) : _uri(downloadUrl);
    final req = http.Request('GET', uri)..headers['Authorization'] = 'Bearer $token';
    final streamed = await _client.send(req).timeout(const Duration(minutes: 2));
    if (streamed.statusCode != 200) {
      throw ApiException(streamed.statusCode, 'Failed to download APK update.');
    }

    final dir = await getTemporaryDirectory();
    final apkFile = File('${dir.path}/duo-hub-latest.apk');
    final sink = apkFile.openWrite();
    final total = streamed.contentLength ?? 0;
    var received = 0;

    await for (final chunk in streamed.stream) {
      sink.add(chunk);
      received += chunk.length;
      if (total > 0 && onProgress != null) {
        onProgress((received / total).clamp(0.0, 1.0));
      }
    }
    await sink.close();

    final result = await OpenFilex.open(
      apkFile.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      throw ApiException(500, 'Could not launch Android installer: ${result.message}');
    }
  }

  ApiException _parseError(http.Response resp) {
    try {
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      return ApiException(resp.statusCode, (decoded['error'] ?? resp.body).toString());
    } catch (_) {
      return ApiException(resp.statusCode, resp.body);
    }
  }
}
