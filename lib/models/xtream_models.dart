import 'dart:convert';
import 'package:intl/intl.dart';

/// Helper parsing defensif karena respons JSON Xtream Codes sering mencampur int dan String.
int parseInt(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is double) return value.toInt();
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return fallback;
    return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.toInt() ?? fallback;
  }
  return fallback;
}

double parseDouble(dynamic value, {double fallback = 0.0}) {
  if (value == null) return fallback;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return fallback;
    return double.tryParse(trimmed) ?? fallback;
  }
  return fallback;
}

String parseString(dynamic value, {String fallback = ''}) {
  if (value == null) return fallback;
  final result = value.toString().trim();
  return result.isEmpty ? fallback : result;
}

/// Mendekode teks Base64 dari EPG Xtream Codes dengan normalisasi padding & fallback UTF-8.
String decodeXtreamBase64(dynamic raw) {
  final text = parseString(raw);
  if (text.isEmpty) return '';
  try {
    final cleaned = text.replaceAll(RegExp(r'\s+'), '');
    final remainder = cleaned.length % 4;
    final padded = remainder == 0
        ? cleaned
        : cleaned.padRight(cleaned.length + (4 - remainder), '=');
    final bytes = base64Decode(padded);
    return utf8.decode(bytes, allowMalformed: true).trim();
  } catch (_) {
    return text;
  }
}

/// Kredensial login Xtream Codes API.
class XtreamCredentials {
  final String serverUrl;
  final String username;
  final String password;

  const XtreamCredentials({
    required this.serverUrl,
    required this.username,
    required this.password,
  });

  /// Menormalkan Server URL: menambahkan http:// jika belum ada skema dan menghapus trailing slash.
  String get normalizedUrl {
    var url = serverUrl.trim();
    if (url.isEmpty) return '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Map<String, dynamic> toJson() => {
        'serverUrl': normalizedUrl,
        'username': username.trim(),
        'password': password,
      };

  factory XtreamCredentials.fromJson(Map<String, dynamic> json) {
    return XtreamCredentials(
      serverUrl: parseString(json['serverUrl']),
      username: parseString(json['username']),
      password: parseString(json['password']),
    );
  }
}

/// Informasi akun pengguna dari `user_info` pada `player_api.php`.
class XtreamUserInfo {
  final String username;
  final String status;
  final int auth;
  final String expDateRaw;
  final int maxConnections;
  final int activeCons;
  final bool isTrial;
  final String createdAtRaw;
  final List<String> allowedOutputFormats;

  const XtreamUserInfo({
    required this.username,
    required this.status,
    required this.auth,
    required this.expDateRaw,
    required this.maxConnections,
    required this.activeCons,
    required this.isTrial,
    required this.createdAtRaw,
    required this.allowedOutputFormats,
  });

  factory XtreamUserInfo.fromJson(Map<String, dynamic> json) {
    final formatsRaw = json['allowed_output_formats'];
    final formats = <String>[];
    if (formatsRaw is List) {
      for (final item in formatsRaw) {
        final s = parseString(item);
        if (s.isNotEmpty) formats.add(s);
      }
    }
    return XtreamUserInfo(
      username: parseString(json['username']),
      status: parseString(json['status'], fallback: 'Unknown'),
      auth: parseInt(json['auth']),
      expDateRaw: parseString(json['exp_date']),
      maxConnections: parseInt(json['max_connections'], fallback: 1),
      activeCons: parseInt(json['active_cons']),
      isTrial: parseString(json['is_trial']) == '1',
      createdAtRaw: parseString(json['created_at']),
      allowedOutputFormats: formats,
    );
  }

  bool get isActive => auth == 1 && status.toLowerCase() == 'active';

  DateTime? get expDate {
    final ts = int.tryParse(expDateRaw);
    if (ts == null || ts <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  }

  String get formattedExpDate {
    if (expDateRaw.isEmpty || expDateRaw.toLowerCase() == 'null') {
      return 'Tidak Terbatas (Lifetime)';
    }
    final dt = expDate;
    if (dt == null) return expDateRaw;
    return DateFormat('dd MMM yyyy, HH:mm').format(dt);
  }

  String get remainingDaysLabel {
    final dt = expDate;
    if (dt == null) return 'Selamanya';
    final diff = dt.difference(DateTime.now());
    if (diff.isNegative) return 'Kedaluwarsa';
    if (diff.inDays == 0) return 'Kurang dari 1 hari';
    return '${diff.inDays} hari lagi';
  }

  String get formattedCreatedAt {
    final ts = int.tryParse(createdAtRaw);
    if (ts == null || ts <= 0) return '-';
    final dt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    return DateFormat('dd MMM yyyy').format(dt);
  }
}

/// Informasi server dari `server_info` pada `player_api.php`.
class XtreamServerInfo {
  final String url;
  final String port;
  final String httpsPort;
  final String serverProtocol;
  final String timezone;
  final String timeNow;

  const XtreamServerInfo({
    required this.url,
    required this.port,
    required this.httpsPort,
    required this.serverProtocol,
    required this.timezone,
    required this.timeNow,
  });

  factory XtreamServerInfo.fromJson(Map<String, dynamic> json) {
    return XtreamServerInfo(
      url: parseString(json['url']),
      port: parseString(json['port']),
      httpsPort: parseString(json['https_port']),
      serverProtocol: parseString(json['server_protocol'], fallback: 'http'),
      timezone: parseString(json['timezone'], fallback: '-'),
      timeNow: parseString(json['time_now'], fallback: '-'),
    );
  }
}

/// Gabungan respons autentikasi Xtream Codes.
class XtreamAuthResponse {
  final XtreamUserInfo userInfo;
  final XtreamServerInfo serverInfo;

  const XtreamAuthResponse({
    required this.userInfo,
    required this.serverInfo,
  });

  factory XtreamAuthResponse.fromJson(Map<String, dynamic> json) {
    final userJson = (json['user_info'] is Map<String, dynamic>)
        ? json['user_info'] as Map<String, dynamic>
        : <String, dynamic>{};
    final serverJson = (json['server_info'] is Map<String, dynamic>)
        ? json['server_info'] as Map<String, dynamic>
        : <String, dynamic>{};
    return XtreamAuthResponse(
      userInfo: XtreamUserInfo.fromJson(userJson),
      serverInfo: XtreamServerInfo.fromJson(serverJson),
    );
  }
}

/// Kategori Live TV, VOD, atau Series.
class XtreamCategory {
  final String categoryId;
  final String categoryName;
  final int parentId;

  const XtreamCategory({
    required this.categoryId,
    required this.categoryName,
    this.parentId = 0,
  });

  factory XtreamCategory.fromJson(Map<String, dynamic> json) {
    return XtreamCategory(
      categoryId: parseString(json['category_id']),
      categoryName: parseString(json['category_name'], fallback: 'Tanpa Kategori'),
      parentId: parseInt(json['parent_id']),
    );
  }
}

/// Saluran Live TV.
class LiveStream {
  final int num;
  final String name;
  final int streamId;
  final String streamIcon;
  final String epgChannelId;
  final String categoryId;
  final int tvArchive;

  const LiveStream({
    required this.num,
    required this.name,
    required this.streamId,
    required this.streamIcon,
    required this.epgChannelId,
    required this.categoryId,
    required this.tvArchive,
  });

  factory LiveStream.fromJson(Map<String, dynamic> json) {
    return LiveStream(
      num: parseInt(json['num']),
      name: parseString(json['name'], fallback: 'Saluran Tanpa Nama'),
      streamId: parseInt(json['stream_id']),
      streamIcon: parseString(json['stream_icon']),
      epgChannelId: parseString(json['epg_channel_id']),
      categoryId: parseString(json['category_id']),
      tvArchive: parseInt(json['tv_archive']),
    );
  }
}

/// Film VOD.
class VodStream {
  final int num;
  final String name;
  final int streamId;
  final String streamIcon;
  final String rating;
  final double rating5Based;
  final String categoryId;
  final String containerExtension;
  final String added;

  const VodStream({
    required this.num,
    required this.name,
    required this.streamId,
    required this.streamIcon,
    required this.rating,
    required this.rating5Based,
    required this.categoryId,
    required this.containerExtension,
    required this.added,
  });

  factory VodStream.fromJson(Map<String, dynamic> json) {
    return VodStream(
      num: parseInt(json['num']),
      name: parseString(json['name'], fallback: 'Film Tanpa Judul'),
      streamId: parseInt(json['stream_id']),
      streamIcon: parseString(json['stream_icon']),
      rating: parseString(json['rating']),
      rating5Based: parseDouble(json['rating_5based']),
      categoryId: parseString(json['category_id']),
      containerExtension: parseString(json['container_extension'], fallback: 'mp4'),
      added: parseString(json['added']),
    );
  }
}

/// Detail lengkap Film VOD dari `get_vod_info`.
class VodInfo {
  final String name;
  final String plot;
  final String cast;
  final String director;
  final String genre;
  final String releaseDate;
  final String duration;
  final String rating;
  final String coverImage;
  final String backdropPath;
  final String containerExtension;

  const VodInfo({
    required this.name,
    required this.plot,
    required this.cast,
    required this.director,
    required this.genre,
    required this.releaseDate,
    required this.duration,
    required this.rating,
    required this.coverImage,
    required this.backdropPath,
    required this.containerExtension,
  });

  factory VodInfo.fromJson(Map<String, dynamic> json, VodStream fallback) {
    final info = (json['info'] is Map<String, dynamic>)
        ? json['info'] as Map<String, dynamic>
        : <String, dynamic>{};
    final movieData = (json['movie_data'] is Map<String, dynamic>)
        ? json['movie_data'] as Map<String, dynamic>
        : <String, dynamic>{};

    var backdrop = '';
    final backdropRaw = info['backdrop_path'];
    if (backdropRaw is List && backdropRaw.isNotEmpty) {
      backdrop = parseString(backdropRaw.first);
    } else if (backdropRaw is String) {
      backdrop = parseString(backdropRaw);
    }

    return VodInfo(
      name: parseString(movieData['name'], fallback: fallback.name),
      plot: parseString(info['plot'], fallback: 'Sinopsis tidak tersedia.'),
      cast: parseString(info['cast'], fallback: '-'),
      director: parseString(info['director'], fallback: '-'),
      genre: parseString(info['genre'], fallback: '-'),
      releaseDate: parseString(info['releasedate'], fallback: '-'),
      duration: parseString(info['duration'], fallback: '-'),
      rating: parseString(info['rating'], fallback: fallback.rating),
      coverImage: parseString(info['movie_image'], fallback: fallback.streamIcon),
      backdropPath: backdrop,
      containerExtension: parseString(
        movieData['container_extension'],
        fallback: fallback.containerExtension,
      ),
    );
  }
}

/// Item Serial TV dari `get_series`.
class SeriesItem {
  final int num;
  final String name;
  final int seriesId;
  final String cover;
  final String plot;
  final String cast;
  final String director;
  final String genre;
  final String releaseDate;
  final String rating;
  final double rating5Based;
  final String categoryId;

  const SeriesItem({
    required this.num,
    required this.name,
    required this.seriesId,
    required this.cover,
    required this.plot,
    required this.cast,
    required this.director,
    required this.genre,
    required this.releaseDate,
    required this.rating,
    required this.rating5Based,
    required this.categoryId,
  });

  factory SeriesItem.fromJson(Map<String, dynamic> json) {
    return SeriesItem(
      num: parseInt(json['num']),
      name: parseString(json['name'], fallback: 'Serial Tanpa Judul'),
      seriesId: parseInt(json['series_id']),
      cover: parseString(json['cover']),
      plot: parseString(json['plot'], fallback: 'Sinopsis tidak tersedia.'),
      cast: parseString(json['cast'], fallback: '-'),
      director: parseString(json['director'], fallback: '-'),
      genre: parseString(json['genre'], fallback: '-'),
      releaseDate: parseString(json['releaseDate'], fallback: '-'),
      rating: parseString(json['rating']),
      rating5Based: parseDouble(json['rating_5based']),
      categoryId: parseString(json['category_id']),
    );
  }
}

/// Episode dalam satu Season.
class SeriesEpisode {
  final String id;
  final int episodeNum;
  final String title;
  final String containerExtension;
  final String plot;
  final String duration;
  final String movieImage;
  final int season;

  const SeriesEpisode({
    required this.id,
    required this.episodeNum,
    required this.title,
    required this.containerExtension,
    required this.plot,
    required this.duration,
    required this.movieImage,
    required this.season,
  });

  factory SeriesEpisode.fromJson(Map<String, dynamic> json, {int defaultSeason = 1}) {
    final info = (json['info'] is Map<String, dynamic>)
        ? json['info'] as Map<String, dynamic>
        : <String, dynamic>{};

    return SeriesEpisode(
      id: parseString(json['id']),
      episodeNum: parseInt(json['episode_num'], fallback: 1),
      title: parseString(json['title'], fallback: 'Episode'),
      containerExtension: parseString(json['container_extension'], fallback: 'mp4'),
      plot: parseString(info['plot']),
      duration: parseString(info['duration'], fallback: '-'),
      movieImage: parseString(info['movie_image']),
      season: parseInt(json['season'], fallback: defaultSeason),
    );
  }
}

/// Detail Serial dan daftar episode per season dari `get_series_info`.
class SeriesInfo {
  final String name;
  final String cover;
  final String backdropPath;
  final String plot;
  final String cast;
  final String director;
  final String genre;
  final String releaseDate;
  final String rating;
  final Map<int, List<SeriesEpisode>> episodesBySeason;

  const SeriesInfo({
    required this.name,
    required this.cover,
    required this.backdropPath,
    required this.plot,
    required this.cast,
    required this.director,
    required this.genre,
    required this.releaseDate,
    required this.rating,
    required this.episodesBySeason,
  });

  factory SeriesInfo.fromJson(Map<String, dynamic> json, SeriesItem fallback) {
    final info = (json['info'] is Map<String, dynamic>)
        ? json['info'] as Map<String, dynamic>
        : <String, dynamic>{};

    var backdrop = '';
    final backdropRaw = info['backdrop_path'];
    if (backdropRaw is List && backdropRaw.isNotEmpty) {
      backdrop = parseString(backdropRaw.first);
    } else if (backdropRaw is String) {
      backdrop = parseString(backdropRaw);
    }

    final Map<int, List<SeriesEpisode>> seasonsMap = {};
    final episodesRaw = json['episodes'];
    if (episodesRaw is Map<String, dynamic>) {
      for (final entry in episodesRaw.entries) {
        final seasonNum = parseInt(entry.key, fallback: 1);
        final listRaw = entry.value;
        if (listRaw is List) {
          final parsed = <SeriesEpisode>[];
          for (final ep in listRaw) {
            if (ep is Map<String, dynamic>) {
              parsed.add(SeriesEpisode.fromJson(ep, defaultSeason: seasonNum));
            }
          }
          if (parsed.isNotEmpty) {
            parsed.sort((a, b) => a.episodeNum.compareTo(b.episodeNum));
            seasonsMap[seasonNum] = parsed;
          }
        }
      }
    } else if (episodesRaw is List) {
      for (final ep in episodesRaw) {
        if (ep is Map<String, dynamic>) {
          final parsedEp = SeriesEpisode.fromJson(ep);
          seasonsMap.putIfAbsent(parsedEp.season, () => []).add(parsedEp);
        }
      }
      for (final list in seasonsMap.values) {
        list.sort((a, b) => a.episodeNum.compareTo(b.episodeNum));
      }
    }

    final sortedKeys = seasonsMap.keys.toList()..sort();
    final orderedSeasons = <int, List<SeriesEpisode>>{
      for (final k in sortedKeys) k: seasonsMap[k]!,
    };

    return SeriesInfo(
      name: parseString(info['name'], fallback: fallback.name),
      cover: parseString(info['cover'], fallback: fallback.cover),
      backdropPath: backdrop,
      plot: parseString(info['plot'], fallback: fallback.plot),
      cast: parseString(info['cast'], fallback: fallback.cast),
      director: parseString(info['director'], fallback: fallback.director),
      genre: parseString(info['genre'], fallback: fallback.genre),
      releaseDate: parseString(info['releaseDate'], fallback: fallback.releaseDate),
      rating: parseString(info['rating'], fallback: fallback.rating),
      episodesBySeason: orderedSeasons,
    );
  }
}

/// Jadwal EPG singkat dari `get_short_epg`.
class EpgListing {
  final String id;
  final String title;
  final String description;
  final DateTime? start;
  final DateTime? end;

  const EpgListing({
    required this.id,
    required this.title,
    required this.description,
    required this.start,
    required this.end,
  });

  factory EpgListing.fromJson(Map<String, dynamic> json) {
    DateTime? parseTime(dynamic tsRaw, dynamic strRaw) {
      final ts = int.tryParse(parseString(tsRaw));
      if (ts != null && ts > 0) {
        return DateTime.fromMillisecondsSinceEpoch(ts * 1000);
      }
      final str = parseString(strRaw);
      if (str.isNotEmpty) {
        return DateTime.tryParse(str.replaceFirst(' ', 'T'));
      }
      return null;
    }

    return EpgListing(
      id: parseString(json['id']),
      title: decodeXtreamBase64(json['title']),
      description: decodeXtreamBase64(json['description']),
      start: parseTime(json['start_timestamp'], json['start']),
      end: parseTime(json['stop_timestamp'], json['end']),
    );
  }

  bool get isCurrentlyAiring {
    final s = start;
    final e = end;
    if (s == null || e == null) return false;
    final now = DateTime.now();
    return now.isAfter(s) && now.isBefore(e);
  }

  double get progress {
    final s = start;
    final e = end;
    if (s == null || e == null) return 0.0;
    final total = e.difference(s).inSeconds;
    if (total <= 0) return 0.0;
    final elapsed = DateTime.now().difference(s).inSeconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  String get timeRangeLabel {
    final s = start;
    final e = end;
    if (s == null || e == null) return '';
    final fmt = DateFormat('HH:mm');
    return '${fmt.format(s)} - ${fmt.format(e)}';
  }
}

enum FavoriteType { live, vod, series }

/// Item favorit yang disimpan di SharedPreferences.
class FavoriteItem {
  final FavoriteType type;
  final int id;
  final String title;
  final String imageUrl;
  final String categoryId;
  final String extraExtension;

  const FavoriteItem({
    required this.type,
    required this.id,
    required this.title,
    required this.imageUrl,
    required this.categoryId,
    this.extraExtension = '',
  });

  String get uniqueKey => '${type.name}_$id';

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'id': id,
        'title': title,
        'imageUrl': imageUrl,
        'categoryId': categoryId,
        'extraExtension': extraExtension,
      };

  factory FavoriteItem.fromJson(Map<String, dynamic> json) {
    final typeName = parseString(json['type'], fallback: 'live');
    final parsedType = FavoriteType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => FavoriteType.live,
    );
    return FavoriteItem(
      type: parsedType,
      id: parseInt(json['id']),
      title: parseString(json['title']),
      imageUrl: parseString(json['imageUrl']),
      categoryId: parseString(json['categoryId']),
      extraExtension: parseString(json['extraExtension']),
    );
  }
}
