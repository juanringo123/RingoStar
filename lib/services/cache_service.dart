import 'dart:io';
import 'dart:isolate';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// Hasil operasi pembersihan cache aplikasi.
class CacheClearResult {
  final int bytesBefore;
  final int bytesAfter;
  final int bytesFreed;
  final int deletedCount;
  final int skippedCount;
  final bool performed;

  const CacheClearResult({
    required this.bytesBefore,
    required this.bytesAfter,
    required this.bytesFreed,
    required this.deletedCount,
    required this.skippedCount,
    required this.performed,
  });
}

/// Mengelola deteksi ukuran cache dan pembersihan cache otomatis maupun manual
/// di background isolate agar tidak membebani UI thread Android TV.
class CacheService {
  CacheService._();

  /// Batas aman cache maksimal 100 MB.
  static const int maxAutoClearBytes = 100 * 1024 * 1024;
  static const Duration _cooldown = Duration(seconds: 20);

  static bool _isRunning = false;
  static DateTime? _lastAutoRunAt;

  /// Mengumpulkan path direktori cache aplikasi di main isolate (Platform Channel).
  static Future<List<String>> _resolveCachePaths() async {
    final paths = <String>{};
    try {
      final tempDir = await getTemporaryDirectory();
      if (tempDir.path.isNotEmpty) {
        paths.add(tempDir.path);
      }
    } catch (_) {}

    try {
      final appCacheDir = await getApplicationCacheDirectory();
      if (appCacheDir.path.isNotEmpty) {
        paths.add(appCacheDir.path);
      }
    } catch (_) {}

    return paths.toList();
  }

  /// Menghitung total ukuran cache saat ini (dalam bytes) di background isolate.
  static Future<int> getCacheSizeBytes() async {
    final paths = await _resolveCachePaths();
    if (paths.isEmpty) return 0;

    try {
      return await Isolate.run(() => _calculateSizeInIsolate(paths));
    } catch (_) {
      return 0;
    }
  }

  /// Memformat ukuran byte ke format yang mudah dibaca (B / KB / MB / GB).
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0.0 MB';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  /// Pembersihan cache otomatis saat launch, melebihi batas 100MB, atau saat keluar aplikasi.
  static Future<CacheClearResult> autoClearCache({
    bool isAppLaunch = false,
    bool forceOnExit = false,
  }) async {
    if (_isRunning) {
      return const CacheClearResult(
        bytesBefore: 0,
        bytesAfter: 0,
        bytesFreed: 0,
        deletedCount: 0,
        skippedCount: 0,
        performed: false,
      );
    }

    final now = DateTime.now();
    if (!isAppLaunch &&
        !forceOnExit &&
        _lastAutoRunAt != null &&
        now.difference(_lastAutoRunAt!) < _cooldown) {
      return const CacheClearResult(
        bytesBefore: 0,
        bytesAfter: 0,
        bytesFreed: 0,
        deletedCount: 0,
        skippedCount: 0,
        performed: false,
      );
    }

    _isRunning = true;
    try {
      final paths = await _resolveCachePaths();
      if (paths.isEmpty) {
        return const CacheClearResult(
          bytesBefore: 0,
          bytesAfter: 0,
          bytesFreed: 0,
          deletedCount: 0,
          skippedCount: 0,
          performed: false,
        );
      }

      final result = await Isolate.run(
        () => _autoClearInIsolate(
          paths,
          maxBytes: maxAutoClearBytes,
          forceClear: isAppLaunch || forceOnExit,
        ),
      );
      _lastAutoRunAt = DateTime.now();
      return result;
    } catch (_) {
      return const CacheClearResult(
        bytesBefore: 0,
        bytesAfter: 0,
        bytesFreed: 0,
        deletedCount: 0,
        skippedCount: 0,
        performed: false,
      );
    } finally {
      _isRunning = false;
    }
  }

  /// Menghapus seluruh cache disk dan memori gambar secara manual.
  static Future<CacheClearResult> clearCacheNow() async {
    while (_isRunning) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _isRunning = true;
    try {
      try {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      } catch (_) {}

      final paths = await _resolveCachePaths();
      if (paths.isEmpty) {
        return const CacheClearResult(
          bytesBefore: 0,
          bytesAfter: 0,
          bytesFreed: 0,
          deletedCount: 0,
          skippedCount: 0,
          performed: true,
        );
      }

      final result = await Isolate.run(
        () => _autoClearInIsolate(
          paths,
          maxBytes: maxAutoClearBytes,
          forceClear: true,
        ),
      );
      _lastAutoRunAt = DateTime.now();
      return result;
    } catch (_) {
      return const CacheClearResult(
        bytesBefore: 0,
        bytesAfter: 0,
        bytesFreed: 0,
        deletedCount: 0,
        skippedCount: 0,
        performed: false,
      );
    } finally {
      _isRunning = false;
    }
  }

  static int _calculateSizeInIsolate(List<String> paths) {
    int total = 0;
    for (final dirPath in paths) {
      total += _directorySizeSync(Directory(dirPath));
    }
    return total;
  }

  static int _directorySizeSync(Directory dir) {
    int total = 0;
    try {
      if (!dir.existsSync()) return 0;
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        try {
          if (entity is File) {
            total += entity.lengthSync();
          }
        } catch (_) {
          // Lewati file yang terkunci atau baru saja dihapus.
        }
      }
    } catch (_) {}
    return total;
  }

  static CacheClearResult _autoClearInIsolate(
    List<String> paths, {
    required int maxBytes,
    required bool forceClear,
  }) {
    final before = _calculateSizeInIsolate(paths);
    if (!forceClear && before < maxBytes) {
      return CacheClearResult(
        bytesBefore: before,
        bytesAfter: before,
        bytesFreed: 0,
        deletedCount: 0,
        skippedCount: 0,
        performed: false,
      );
    }

    int deleted = 0;
    int skipped = 0;

    for (final dirPath in paths) {
      final dir = Directory(dirPath);
      try {
        if (!dir.existsSync()) continue;
        // Hapus isi atau seluruh direktori cache secara rekursif dengan aman.
        try {
          dir.deleteSync(recursive: true);
          deleted++;
        } catch (_) {
          // Jika folder induk terkunci oleh OS/player, hapus tiap entri di dalamnya satu per satu.
          try {
            for (final entity in dir.listSync(followLinks: false)) {
              try {
                entity.deleteSync(recursive: true);
                deleted++;
              } catch (_) {
                skipped++;
              }
            }
          } catch (_) {
            skipped++;
          }
        }
        // Pastikan direktori cache induk tersedia kembali untuk sistem.
        try {
          if (!dir.existsSync()) {
            dir.createSync(recursive: true);
          }
        } catch (_) {}
      } catch (_) {
        skipped++;
      }
    }

    final after = _calculateSizeInIsolate(paths);
    final freed = (before - after).clamp(0, before);
    return CacheClearResult(
      bytesBefore: before,
      bytesAfter: after,
      bytesFreed: freed,
      deletedCount: deleted,
      skippedCount: skipped,
      performed: true,
    );
  }
}
