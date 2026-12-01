import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/xtream_models.dart';

class XtreamException implements Exception {
  final String message;
  const XtreamException(this.message);

  @override
  String toString() => message;
}

class _EpgCacheEntry {
  final List<EpgListing> listings;
  final DateTime fetchedAt;
  const _EpgCacheEntry(this.listings, this.fetchedAt);
}

/// Client API Xtream Codes (`player_api.php`) untuk Live TV, VOD, Series, dan EPG.
class XtreamService {
  final XtreamCredentials credentials;
  final http.Client _client;
  final Map<int, _EpgCacheEntry> _epgCache = {};

  static const Duration _timeout = Duration(seconds: 15);
  static const Duration _epgTtl = Duration(minutes: 2);
  static const Map<String, String> _headers = {
    'User-Agent': 'RingoStarIPTV/1.0 (AndroidTV)',
    'Accept': 'application/json',
  };

  XtreamService(this.credentials, {http.Client? client})
      : _client = client ?? http.Client();

  String get _baseUrl => credentials.normalizedUrl;

  Uri _buildApiUri({String? action, Map<String, String>? extraParams}) {
    final query = <String, String>{
      'username': credentials.username.trim(),
      'password': credentials.password,
      if (action != null && action.isNotEmpty) 'action': action,
      if (extraParams != null) ...extraParams,
    };
    return Uri.parse('$_baseUrl/player_api.php').replace(queryParameters: query);
  }

  Future<dynamic> _getJson({String? action, Map<String, String>? extraParams}) async {
    final uri = _buildApiUri(action: action, extraParams: extraParams);
    try {
      final response = await _client.get(uri, headers: _headers).timeout(_timeout);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const XtreamException('Username atau password salah, atau akses ditolak server.');
      }
      if (response.statusCode == 404) {
        throw const XtreamException('Endpoint player_api.php tidak ditemukan. Periksa Server URL.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw XtreamException('Server merespons dengan kode HTTP ${response.statusCode}.');
      }
      if (response.body.trim().isEmpty) {
        return <String, dynamic>{};
      }
      return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on TimeoutException {
      throw const XtreamException('Koneksi ke server timeout. Pastikan jaringan TV stabil.');
    } on SocketException {
      throw const XtreamException('Tidak dapat terhubung ke server. Periksa Server URL & internet.');
    } on FormatException {
      throw const XtreamException('Format respons server tidak valid (bukan JSON Xtream Codes).');
    } on XtreamException {
      rethrow;
    } catch (e) {
      throw XtreamException('Terjadi kesalahan jaringan: $e');
    }
  }

  /// Melakukan login & mengambil info akun (`user_info`) serta info server (`server_info`).
  Future<XtreamAuthResponse> authenticate() async {
    final data = await _getJson();
    if (data is! Map<String, dynamic>) {
      throw const XtreamException('Respons autentikasi tidak valid.');
    }
    final auth = XtreamAuthResponse.fromJson(data);
    if (auth.userInfo.auth != 1) {
      throw const XtreamException('Login gagal: Username atau Password salah.');
    }
    if (!auth.userInfo.isActive) {
      throw XtreamException(
        'Akun tidak aktif (Status: ${auth.userInfo.status}).',
      );
    }
    return auth;
  }

  Future<List<XtreamCategory>> getLiveCategories() async {
    final data = await _getJson(action: 'get_live_categories');
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(XtreamCategory.fromJson)
        .toList();
  }

  Future<List<LiveStream>> getLiveStreams({String? categoryId}) async {
    final data = await _getJson(
      action: 'get_live_streams',
      extraParams: (categoryId != null && categoryId != 'all')
          ? {'category_id': categoryId}
          : null,
    );
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(LiveStream.fromJson)
        .toList();
  }

  Future<List<EpgListing>> getShortEpg(int streamId, {int limit = 4}) async {
    final cached = _epgCache[streamId];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) < _epgTtl) {
      return cached.listings;
    }

    try {
      final data = await _getJson(
        action: 'get_short_epg',
        extraParams: {
          'stream_id': streamId.toString(),
          'limit': limit.toString(),
        },
      );
      if (data is! Map<String, dynamic>) return [];
      final rawListings = data['epg_listings'];
      if (rawListings is! List) return [];
      final parsed = rawListings
          .whereType<Map<String, dynamic>>()
          .map(EpgListing.fromJson)
          .toList();
      _epgCache[streamId] = _EpgCacheEntry(parsed, DateTime.now());
      return parsed;
    } catch (_) {
      return [];
    }
  }

  Future<List<XtreamCategory>> getVodCategories() async {
    final data = await _getJson(action: 'get_vod_categories');
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(XtreamCategory.fromJson)
        .toList();
  }

  Future<List<VodStream>> getVodStreams({String? categoryId}) async {
    final data = await _getJson(
      action: 'get_vod_streams',
      extraParams: (categoryId != null && categoryId != 'all')
          ? {'category_id': categoryId}
          : null,
    );
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(VodStream.fromJson)
        .toList();
  }

  Future<VodInfo> getVodInfo(VodStream vod) async {
    final data = await _getJson(
      action: 'get_vod_info',
      extraParams: {'vod_id': vod.streamId.toString()},
    );
    if (data is! Map<String, dynamic>) {
      return VodInfo.fromJson(const {}, vod);
    }
    return VodInfo.fromJson(data, vod);
  }

  Future<List<XtreamCategory>> getSeriesCategories() async {
    final data = await _getJson(action: 'get_series_categories');
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(XtreamCategory.fromJson)
        .toList();
  }

  Future<List<SeriesItem>> getSeries({String? categoryId}) async {
    final data = await _getJson(
      action: 'get_series',
      extraParams: (categoryId != null && categoryId != 'all')
          ? {'category_id': categoryId}
          : null,
    );
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(SeriesItem.fromJson)
        .toList();
  }

  Future<SeriesInfo> getSeriesInfo(SeriesItem series) async {
    final data = await _getJson(
      action: 'get_series_info',
      extraParams: {'series_id': series.seriesId.toString()},
    );
    if (data is! Map<String, dynamic>) {
      return SeriesInfo.fromJson(const {}, series);
    }
    return SeriesInfo.fromJson(data, series);
  }

  /// Membangun URL stream Live TV (`/live/{user}/{pass}/{streamId}.{ts|m3u8}`).
  String buildLiveUrl(int streamId, {String extension = 'ts'}) {
    final ext = extension.isEmpty ? 'ts' : extension;
    final user = Uri.encodeComponent(credentials.username.trim());
    final pass = Uri.encodeComponent(credentials.password);
    return '$_baseUrl/live/$user/$pass/$streamId.$ext';
  }

  /// Membangun URL stream VOD (`/movie/{user}/{pass}/{streamId}.{ext}`).
  String buildVodUrl(int streamId, {String extension = 'mp4'}) {
    final ext = extension.isEmpty ? 'mp4' : extension;
    final user = Uri.encodeComponent(credentials.username.trim());
    final pass = Uri.encodeComponent(credentials.password);
    return '$_baseUrl/movie/$user/$pass/$streamId.$ext';
  }

  /// Membangun URL stream Episode Series (`/series/{user}/{pass}/{episodeId}.{ext}`).
  String buildSeriesEpisodeUrl(String episodeId, {String extension = 'mp4'}) {
    final ext = extension.isEmpty ? 'mp4' : extension;
    final user = Uri.encodeComponent(credentials.username.trim());
    final pass = Uri.encodeComponent(credentials.password);
    return '$_baseUrl/series/$user/$pass/$episodeId.$ext';
  }

  void dispose() {
    _client.close();
  }
}
