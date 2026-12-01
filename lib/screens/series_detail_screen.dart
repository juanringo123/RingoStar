import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import '../widgets/tv_focusable.dart';
import 'player_screen.dart';

/// Halaman detail Series dengan pemilihan Season (D-Pad Kiri/Kanan) dan daftar Episode (Atas/Bawah).
class SeriesDetailScreen extends StatefulWidget {
  final XtreamService service;
  final SeriesItem series;
  final bool initialFavorite;
  final ValueChanged<List<FavoriteItem>>? onFavoritesUpdated;

  const SeriesDetailScreen({
    super.key,
    required this.service,
    required this.series,
    this.initialFavorite = false,
    this.onFavoritesUpdated,
  });

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  SeriesInfo? _info;
  bool _isLoading = true;
  int? _selectedSeason;
  late bool _isFavorite;

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.initialFavorite;
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    try {
      final info = await widget.service.getSeriesInfo(widget.series);
      if (!mounted) return;
      setState(() {
        _info = info;
        _selectedSeason = info.episodesBySeason.keys.isNotEmpty
            ? info.episodesBySeason.keys.first
            : null;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _info = SeriesInfo.fromJson(const {}, widget.series);
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleFavorite() async {
    final updated = await StorageService.toggleFavorite(
      FavoriteItem(
        type: FavoriteType.series,
        id: widget.series.seriesId,
        title: widget.series.name,
        imageUrl: widget.series.cover,
        categoryId: widget.series.categoryId,
      ),
    );
    widget.onFavoritesUpdated?.call(updated);
    if (!mounted) return;
    setState(() {
      _isFavorite = updated.any(
        (e) =>
            e.uniqueKey ==
            '${FavoriteType.series.name}_${widget.series.seriesId}',
      );
    });
  }

  void _playEpisode(List<SeriesEpisode> episodes, int index) {
    final episode = episodes[index];
    final url = widget.service.buildSeriesEpisodeUrl(
      episode.id,
      extension: episode.containerExtension,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          service: widget.service,
          mediaType: PlayerMediaType.series,
          title: '${_info?.name ?? widget.series.name} - S${episode.season}E${episode.episodeNum}',
          subtitle: episode.title,
          streamUrl: url,
          artworkUrl: episode.movieImage.isNotEmpty
              ? episode.movieImage
              : (_info?.cover ?? widget.series.cover),
          seriesEpisodes: episodes,
          initialIndex: index,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final cover = info?.cover.isNotEmpty == true ? info!.cover : widget.series.cover;
    final backdrop =
        info?.backdropPath.isNotEmpty == true ? info!.backdropPath : cover;
    final seasons = info?.episodesBySeason.keys.toList() ?? [];
    final episodes = (_selectedSeason != null && info != null)
        ? (info.episodesBySeason[_selectedSeason!] ?? [])
        : <SeriesEpisode>[];

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (backdrop.isNotEmpty)
            Opacity(
              opacity: 0.18,
              child: CachedNetworkImage(
                imageUrl: backdrop,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          Container(
            color: AppTheme.background.withAlpha(220),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Bar
                  Row(
                    children: [
                      TvFocusable(
                        borderRadius: BorderRadius.circular(10),
                        onPressed: () => Navigator.of(context).pop(),
                        builder: (context, isFocused) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            color: isFocused
                                ? AppTheme.surfaceHover
                                : AppTheme.surfaceElevated,
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.arrow_back_rounded, size: 18),
                                SizedBox(width: 8),
                                Text('Kembali', style: TextStyle(fontSize: 14)),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 14),
                      TvFocusable(
                        borderRadius: BorderRadius.circular(10),
                        onPressed: _toggleFavorite,
                        builder: (context, isFocused) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            color: isFocused
                                ? AppTheme.surfaceHover
                                : AppTheme.surfaceElevated,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isFavorite
                                      ? Icons.star_rounded
                                      : Icons.star_border_rounded,
                                  color: _isFavorite
                                      ? AppTheme.accentGoldBright
                                      : AppTheme.textPrimary,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isFavorite ? 'Di Favorit' : 'Favoritkan',
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // Header Info Series
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 130,
                        height: 185,
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: cover.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: cover,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => const Icon(
                                  Icons.tv_rounded,
                                  size: 48,
                                  color: AppTheme.textMuted,
                                ),
                              )
                            : const Icon(
                                Icons.tv_rounded,
                                size: 48,
                                color: AppTheme.textMuted,
                              ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              info?.name ?? widget.series.name,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if ((info?.rating ?? widget.series.rating)
                                    .isNotEmpty) ...[
                                  const Icon(
                                    Icons.star_rounded,
                                    color: AppTheme.accentGoldBright,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    info?.rating ?? widget.series.rating,
                                    style: const TextStyle(
                                      color: AppTheme.accentGoldBright,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                ],
                                if (info != null && info.genre != '-')
                                  Expanded(
                                    child: Text(
                                      info.genre,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppTheme.accentCyan,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              info?.plot ?? widget.series.plot,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // Tab Season
                  if (_isLoading)
                    const Expanded(
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.accentGold,
                        ),
                      ),
                    )
                  else if (seasons.isEmpty)
                    const Expanded(
                      child: Center(
                        child: Text(
                          'Belum ada episode yang tersedia untuk serial ini.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        ),
                      ),
                    )
                  else ...[
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final seasonNum = seasons[index];
                          final isSelected = seasonNum == _selectedSeason;
                          return TvFocusable(
                            autofocus: index == 0,
                            borderRadius: BorderRadius.circular(10),
                            onPressed: () {
                              setState(() => _selectedSeason = seasonNum);
                            },
                            onFocus: () {
                              setState(() => _selectedSeason = seasonNum);
                            },
                            builder: (context, isFocused) {
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 10,
                                ),
                                color: isSelected
                                    ? AppTheme.accentGold
                                    : (isFocused
                                        ? AppTheme.surfaceHover
                                        : AppTheme.surfaceElevated),
                                child: Text(
                                  'Season $seasonNum',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? AppTheme.background
                                        : AppTheme.textPrimary,
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Daftar Episode
                    Expanded(
                      child: ListView.separated(
                        itemCount: episodes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final ep = episodes[index];
                          return TvFocusable(
                            borderRadius: BorderRadius.circular(12),
                            focusScale: 1.015,
                            onPressed: () => _playEpisode(episodes, index),
                            builder: (context, isFocused) {
                              return Container(
                                padding: const EdgeInsets.all(14),
                                color: isFocused
                                    ? AppTheme.surfaceElevated
                                    : AppTheme.surface,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 48,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: isFocused
                                            ? AppTheme.accentGold
                                            : AppTheme.surfaceElevated,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        color: isFocused
                                            ? AppTheme.background
                                            : AppTheme.accentGoldBright,
                                        size: 28,
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Episode ${ep.episodeNum}: ${ep.title}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.textPrimary,
                                            ),
                                          ),
                                          if (ep.plot.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              ep.plot,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: AppTheme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (ep.duration != '-') ...[
                                      const SizedBox(width: 14),
                                      Text(
                                        ep.duration,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: AppTheme.accentCyan,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
