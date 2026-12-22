import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Error dari server atau jaringan, dengan pesan yang siap ditampilkan.
class ApiException implements Exception {
  const ApiException(this.message, {this.status});
  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Klien HTTP untuk backend Laravel (folder `backend/`).
///
/// Aktif hanya bila aplikasi dijalankan dengan `--dart-define=API_URL=...`
/// (contoh: `http://10.0.2.2:8000/api`).
class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  static const baseUrl = String.fromEnvironment('API_URL');
  static bool get enabled => baseUrl.isNotEmpty;

  static const _tokenKey = 'auth_token';
  static const _timeout = Duration(seconds: 15);

  final _storage = const FlutterSecureStorage();
  final _http = http.Client();
  String? _token;

  bool get hasToken => _token != null && _token!.isNotEmpty;

  Future<void> loadToken() async {
    try {
      _token = await _storage.read(key: _tokenKey);
    } catch (_) {
      _token = null;
    }
  }

  Future<void> saveToken(String token) async {
    _token = token;
    await _storage.write(key: _tokenKey, value: token);
  }

  Future<void> clearToken() async {
    _token = null;
    try {
      await _storage.delete(key: _tokenKey);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> get(String path) => _send('GET', path);

  Future<Map<String, dynamic>> delete(String path) => _send('DELETE', path);

  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, dynamic>? body,
  ]) => _send('POST', path, body);

  Future<Map<String, dynamic>> put(
    String path, [
    Map<String, dynamic>? body,
  ]) => _send('PUT', path, body);

  Future<Map<String, dynamic>> patch(
    String path, [
    Map<String, dynamic>? body,
  ]) => _send('PATCH', path, body);

  /// Unggah satu berkas (multipart), contoh: foto wajah.
  Future<Map<String, dynamic>> postFile(
    String path,
    String field,
    List<int> bytes,
  ) => postFiles(path, field, [bytes]);

  /// Unggah beberapa foto dengan nama field yang sama (contoh: `photos[]`).
  Future<Map<String, dynamic>> postFiles(
    String path,
    String field,
    List<List<int>> files,
  ) {
    final req = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'))
      ..headers['Accept'] = 'application/json'
      ..files.addAll([
        for (var i = 0; i < files.length; i++)
          http.MultipartFile.fromBytes(field, files[i], filename: 'foto$i.jpg'),
      ]);
    if (hasToken) req.headers['Authorization'] = 'Bearer $_token';
    return _run(
      () async => http.Response.fromStream(await _http.send(req)),
      timeout: const Duration(seconds: 90),
    );
  }

  /// Keluar: beri tahu server, tapi token lokal selalu dihapus.
  Future<void> logout() async {
    try {
      await post('/auth/logout');
    } on ApiException {
      // abaikan: yang penting token lokal hilang
    } finally {
      await clearToken();
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) {
    final uri = Uri.parse('$baseUrl$path');
    final headers = {
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (hasToken) 'Authorization': 'Bearer $_token',
    };
    final encoded = body == null ? null : jsonEncode(body);
    return _run(
      () async => switch (method) {
        'GET' => await _http.get(uri, headers: headers),
        'PUT' => await _http.put(uri, headers: headers, body: encoded),
        'DELETE' => await _http.delete(uri, headers: headers),
        'PATCH' => await _http.patch(uri, headers: headers, body: encoded),
        _ => await _http.post(uri, headers: headers, body: encoded),
      },
    );
  }

  Future<Map<String, dynamic>> _run(
    Future<http.Response> Function() call, {
    Duration timeout = _timeout,
  }) async {
    final http.Response res;
    try {
      res = await call().timeout(timeout);
    } on SocketException {
      throw const ApiException(_offline);
    } on TimeoutException {
      throw const ApiException(_offline);
    } on http.ClientException {
      throw const ApiException(_offline);
    }

    var data = <String, dynamic>{};
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    throw ApiException(_messageFor(res.statusCode, data), status: res.statusCode);
  }

  static const _offline =
      'Tidak bisa terhubung ke server. Pastikan backend berjalan dan alamat API benar.';

  static String _messageFor(int status, Map<String, dynamic> data) {
    final errors = data['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final first = errors.values.first;
      if (first is List && first.isNotEmpty) return '${first.first}';
      if (first is String) return first;
    }
    final msg = data['message'];
    if (msg is String && msg.isNotEmpty && (status < 500 || status == 503)) return msg;
    if (status == 401) return 'Sesi berakhir. Silakan login lagi.';
    if (status == 429) return 'Terlalu banyak percobaan. Coba lagi sebentar lagi.';
    return 'Terjadi kesalahan di server (kode $status).';
  }
}