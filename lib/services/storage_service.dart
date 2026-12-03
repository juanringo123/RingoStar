import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/xtream_models.dart';

/// Mengelola penyimpanan lokal kredensial Xtream, daftar favorit, dan preferensi player.
class StorageService {
  StorageService._();

  static const String _keyCredentials = 'ringo_star_xtream_credentials';
  static const String _keyFavorites = 'ringo_star_favorites';
  static const String _keyLiveFormat = 'ringo_star_live_format';
  static const String _keyAspectRatio = 'ringo_star_aspect_ratio';
  static const String _keyDecoderMode = 'ringo_star_decoder_mode';
  static const String _keyAudioDelayMs = 'ringo_star_audio_delay_ms';
  static const String _keyAudioOutput = 'ringo_star_audio_output';

  static Future<XtreamCredentials?> loadCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyCredentials);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final creds = XtreamCredentials.fromJson(decoded);
      if (creds.normalizedUrl.isEmpty || creds.username.isEmpty) return null;
      return creds;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCredentials(XtreamCredentials credentials) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCredentials, jsonEncode(credentials.toJson()));
  }

  static Future<void> clearCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyCredentials);
  }

  static Future<List<FavoriteItem>> loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyFavorites);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(FavoriteItem.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveFavorites(List<FavoriteItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await prefs.setString(_keyFavorites, encoded);
  }

  static Future<List<FavoriteItem>> toggleFavorite(FavoriteItem item) async {
    final current = await loadFavorites();
    final existingIdx =
        current.indexWhere((element) => element.uniqueKey == item.uniqueKey);
    if (existingIdx >= 0) {
      current.removeAt(existingIdx);
    } else {
      current.insert(0, item);
    }
    await saveFavorites(current);
    return current;
  }

  /// Format default Live TV: 'ts' (MPEG-TS) atau 'm3u8' (HLS).
  static Future<String> loadLiveFormat() async {
    final prefs = await SharedPreferences.getInstance();
    final format = prefs.getString(_keyLiveFormat);
    if (format == 'm3u8' || format == 'ts') return format!;
    return 'ts';
  }

  static Future<void> saveLiveFormat(String format) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLiveFormat, format);
  }

  /// Rasio aspek default: 'fit', '16:9', '4:3', 'fill', atau 'stretch'.
  static Future<String> loadAspectRatio() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyAspectRatio) ?? 'fit';
  }

  static Future<void> saveAspectRatio(String ratio) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAspectRatio, ratio);
  }

  /// Mode decoder video: 'hw_plus' (mediacodec_embed), 'hw' (gpu copy), 'sw'.
  static Future<String> loadDecoderMode() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString(_keyDecoderMode);
    if (mode == 'hw_plus' || mode == 'hw' || mode == 'sw') return mode!;
    return 'hw_plus';
  }

  static Future<void> saveDecoderMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDecoderMode, mode);
  }

  /// Offset sinkronisasi audio dalam milidetik (-2000 .. +2000 ms).
  static Future<int> loadAudioDelayMs() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_keyAudioDelayMs) ?? 0;
    return ms.clamp(-2000, 2000);
  }

  static Future<void> saveAudioDelayMs(int ms) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyAudioDelayMs, ms.clamp(-2000, 2000));
  }

  /// Output audio Android TV: 'audiotrack' (default) atau 'opensles'.
  static Future<String> loadAudioOutput() async {
    final prefs = await SharedPreferences.getInstance();
    final ao = prefs.getString(_keyAudioOutput);
    if (ao == 'audiotrack' || ao == 'opensles') return ao!;
    return 'audiotrack';
  }

  static Future<void> saveAudioOutput(String ao) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAudioOutput, ao);
  }
}
