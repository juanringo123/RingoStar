import 'dart:async';
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import 'tv_focusable.dart';

enum CatalogMediaMode { movies, series }

class _CatalogRow {
  final String title;
  final List<dynamic> items;

  const _CatalogRow(this.title, this.items);
}

/// Tampilan Movies (VOD) dan Series bergaya TiviMate:
/// - Hero Banner dengan backdrop poster buram di bagian atas (rating, tahun, durasi, sinopsis)
/// - Baris carousel horizontal per kategori dengan kartu poster vertikal rasio 2:3.
class TiviMateCatalogView extends StatefulWidget {
  final XtreamService service;
  final CatalogMediaMode mode;
  final List<XtreamCategory> categories;
  final List<VodStream> vodStreams;
  final List<SeriesItem> seriesItems;
  final List<FavoriteItem> favorites;
  final bool isLoading;
  final String? loadError;
  final VoidCallback onRetry;
  final ValueChanged<VodStream> onOpenVod;
  final ValueChanged<SeriesItem> onOpenSeries;

  const TiviMateCatalogView({
    super.key,
    required this.service,
    required this.mode,
    required this.categories,
    this.vodStreams = const [],
    this.seriesItems = const [],
    required this.favorites,
    required this.isLoading,
    required this.loadError,
    required this.onRetry,
    required this.onOpenVod,
    required this.onOpenSeries,
  });

  @override
  State<TiviMateCatalogView> createState() => _TiviMateCatalogViewState();
}

class _TiviMateCatalogViewState extends State<TiviMateCatalogView> {
  final Map<int, VodInfo> _vodInfoCache = {};
  VodStream? _focusedVod;
  SeriesItem? _focusedSeries;
  Timer? _vodInfoDebounce;

  @override
  void initState() {
    super.initState();
    _initFocusedItem();
  }

  @override
  void didUpdateWidget(covariant TiviMateCatalogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode ||
        oldWidget.vodStreams != widget.vodStreams ||
        oldWidget.seriesItems != widget.seriesItems) {
      _initFocusedItem();
    }
  }

  void _initFocusedItem() {
    if (widget.mode == CatalogMediaMode.movies) {
      _focusedSeries = null;
      if (widget.vodStreams.isNotEmpty) {
        _focusedVod = widget.vodStreams.first;
        _fetchVodDetailDebounced(widget.vodStreams.first);
      } else {
        _focusedVod = null;
      }
    } else {
      _focusedVod = null;
      _focusedSeries =
          widget.seriesItems.isNotEmpty ? widget.seriesItems.first : null;
    }
  }

  @override
  void dispose() {
    _vodInfoDebounce?.cancel();
    super.dispose();
  }

  void _fetchVodDetailDebounced(VodStream vod) {
    if (_vodInfoCache.containsKey(vod.streamId)) return;
    _vodInfoDebounce?.cancel();
    _vodInfoDebounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final info = await widget.service.getVodInfo(vod);
        if (!mounted) return;
        setState(() {
          _vodInfoCache[vod.streamId] = info;
        });
      } catch (_) {
        // Abaikan jika gagal; hero banner tetap tampil dengan data dasar VOD.
      }
    });
  }

  bool _isFavorite(int id) {
    final targetType = widget.mode == CatalogMediaMode.movies
        ? FavoriteType.vod
        : FavoriteType.series;
    return widget.favorites.any((f) => f.type == targetType && f.id == id);
  }

  List<_CatalogRow> _buildRows() {
    final rows = <_CatalogRow>[];

    if (widget.mode == CatalogMediaMode.movies) {
      if (widget.vodStreams.isEmpty) return rows;
      rows.add(_CatalogRow('Semua Film Terbaru', widget.vodStreams.take(30).toList()));

      final grouped = <String, List<VodStream>>{};
      for (final vod in widget.vodStreams) {
        grouped.putIfAbsent(vod.categoryId, () => []).add(vod);
      }
      for (final cat in widget.categories) {
        if (cat.categoryId == 'all') continue;
        final items = grouped[cat.categoryId];
        if (items != null && items.isNotEmpty) {
          rows.add(_CatalogRow(cat.categoryName, items));
        }
      }
    } else {
      if (widget.seriesItems.isEmpty) return rows;
      rows.add(_CatalogRow('Semua Series Terbaru', widget.seriesItems.take(30).toList()));

      final grouped = <String, List<SeriesItem>>{};
      for (final item in widget.seriesItems) {
        grouped.putIfAbsent(item.categoryId, () => []).add(item);
      }
      for (final cat in widget.categories) {
        if (cat.categoryId == 'all') continue;
        final items = grouped[cat.categoryId];
        if (items != null && items.isNotEmpty) {
          rows.add(_CatalogRow(cat.categoryName, items));
        }
      }
    }

    return rows;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.accentBlue),
      );
    }

    if (widget.loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 46, color: AppTheme.danger),
            const SizedBox(height: 12),
            Text(
              widget.loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 16),
            TvFocusable(
              onPressed: widget.onRetry,
              builder: (_, isFocused) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                color: isFocused ? AppTheme.accentBlueBright : AppTheme.accentBlue,
                child: const Text(
                  'Muat Ulang',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final rows = _buildRows();
    if (rows.isEmpty) {
      return Center(
        child: Text(
          widget.mode == CatalogMediaMode.movies
              ? 'Belum ada film VOD di server ini.'
              : 'Belum ada series di server ini.',
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 15),
        ),
      );
    }

    return Column(
      children: [
        _buildBlurredHeroBanner(),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            itemCount: rows.length,
            itemBuilder: (context, rowIndex) {
              final row = rows[rowIndex];
              return _buildCategoryCarouselRow(
                row: row,
                isFirstRow: rowIndex == 0,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBlurredHeroBanner() {
    String title = widget.mode == CatalogMediaMode.movies ? 'Movies (VOD)' : 'Series';
    String posterUrl = '';
    String backdropUrl = '';
    String rating = '';
    String year = '';
    String durationOrFormat = '';
    String genre = '';
    String plot = '';

    if (widget.mode == CatalogMediaMode.movies && _focusedVod != null) {
      final vod = _focusedVod!;
      final info = _vodInfoCache[vod.streamId];
      title = info?.name ?? vod.name;
      posterUrl = info?.coverImage.isNotEmpty == true ? info!.coverImage : vod.streamIcon;
      backdropUrl = info?.backdropPath.isNotEmpty == true ? info!.backdropPath : posterUrl;
      rating = info?.rating.isNotEmpty == true ? info!.rating : vod.rating;
      year = (info != null && info.releaseDate != '-') ? info.releaseDate : '';
      durationOrFormat = (info != null && info.duration != '-')
          ? '${info.duration} • ${vod.containerExtension.toUpperCase()}'
          : vod.containerExtension.toUpperCase();
      genre = (info != null && info.genre != '-') ? info.genre : 'Movie';
      plot = info?.plot ??
          'Sorot poster film lalu tekan OK untuk melihat detail lengkap dan memutar film.';
    } else if (widget.mode == CatalogMediaMode.series && _focusedSeries != null) {
      final s = _focusedSeries!;
      title = s.name;
      posterUrl = s.cover;
      backdropUrl = s.cover;
      rating = s.rating;
      year = s.releaseDate != '-' ? s.releaseDate : '';
      durationOrFormat = 'SERIES';
      genre = s.genre != '-' ? s.genre : 'TV Series';
      plot = s.plot;
    }

    return SizedBox(
      height: 222,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Backdrop poster buram (blurred hero banner)
          if (backdropUrl.isNotEmpty)
            ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Opacity(
                  opacity: 0.38,
                  child: CachedNetworkImage(
                    imageUrl: backdropUrl,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          // Gradient gelap khas TiviMate agar teks sangat jelas terbaca
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  AppTheme.background.withAlpha(245),
                  AppTheme.background.withAlpha(200),
                  AppTheme.background.withAlpha(235),
                ],
              ),
              border: const Border(
                bottom: BorderSide(color: AppTheme.borderSubtle, width: 1),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (rating.isNotEmpty)
                            _HeroBadge(
                              icon: Icons.star_rounded,
                              text: rating,
                              iconColor: AppTheme.warning,
                            ),
                          if (year.isNotEmpty)
                            _HeroBadge(
                              icon: Icons.calendar_today_rounded,
                              text: year,
                            ),
                          if (durationOrFormat.isNotEmpty)
                            _HeroBadge(
                              icon: Icons.schedule_rounded,
                              text: durationOrFormat,
                            ),
                          if (genre.isNotEmpty)
                            _HeroBadge(
                              icon: Icons.local_offer_rounded,
                              text: genre,
                              textColor: AppTheme.accentBlueBright,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        plot,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                // Mini Poster Tajam 2:3 di Kanan Hero
                Container(
                  width: 124,
                  height: 186,
                  decoration: BoxDecoration(
                    color: AppTheme.surfacePanel,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: posterUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: posterUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Icon(
                            widget.mode == CatalogMediaMode.movies
                                ? Icons.movie_rounded
                                : Icons.tv_rounded,
                            size: 44,
                            color: AppTheme.textMuted,
                          ),
                        )
                      : Icon(
                          widget.mode == CatalogMediaMode.movies
                              ? Icons.movie_rounded
                              : Icons.tv_rounded,
                          size: 44,
                          color: AppTheme.textMuted,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryCarouselRow({
    required _CatalogRow row,
    required bool isFirstRow,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                row.title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '(${row.items.length})',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 222,
            child: FocusTraversalGroup(
              policy: OrderedTraversalPolicy(),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                itemCount: row.items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, idx) {
                  final raw = row.items[idx];
                  if (raw is VodStream) {
                    return _PosterCarouselCard(
                      autofocus: isFirstRow && idx == 0,
                      title: raw.name,
                      imageUrl: raw.streamIcon,
                      rating: raw.rating,
                      isFavorite: _isFavorite(raw.streamId),
                      fallbackIcon: Icons.movie_rounded,
                      onFocus: () {
                        setState(() => _focusedVod = raw);
                        _fetchVodDetailDebounced(raw);
                      },
                      onPressed: () => widget.onOpenVod(raw),
                    );
                  } else {
                    final s = raw as SeriesItem;
                    return _PosterCarouselCard(
                      autofocus: isFirstRow && idx == 0,
                      title: s.name,
                      imageUrl: s.cover,
                      rating: s.rating,
                      isFavorite: _isFavorite(s.seriesId),
                      fallbackIcon: Icons.tv_rounded,
                      onFocus: () {
                        setState(() => _focusedSeries = s);
                      },
                      onPressed: () => widget.onOpenSeries(s),
                    );
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? iconColor;
  final Color? textColor;

  const _HeroBadge({
    required this.icon,
    required this.text,
    this.iconColor,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfacePanel.withAlpha(220),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: iconColor ?? AppTheme.textSecondary,
          ),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor ?? AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterCarouselCard extends StatelessWidget {
  final bool autofocus;
  final String title;
  final String imageUrl;
  final String rating;
  final bool isFavorite;
  final IconData fallbackIcon;
  final VoidCallback onFocus;
  final VoidCallback onPressed;

  const _PosterCarouselCard({
    this.autofocus = false,
    required this.title,
    required this.imageUrl,
    required this.rating,
    required this.isFavorite,
    required this.fallbackIcon,
    required this.onFocus,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 124,
      child: TvFocusable(
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(7),
        focusScale: 1.05,
        focusBorderColor: AppTheme.focusHighlight,
        borderWidth: 2.0,
        onFocus: onFocus,
        onPressed: onPressed,
        builder: (_, isFocused) {
          return Container(
            color: isFocused ? AppTheme.surfaceElevated : AppTheme.surfacePanel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Poster rasio vertikal 2:3 (124 x 176)
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (imageUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                            color: AppTheme.surface,
                            child: Icon(
                              fallbackIcon,
                              size: 34,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        )
                      else
                        Container(
                          color: AppTheme.surface,
                          child: Icon(
                            fallbackIcon,
                            size: 34,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      if (rating.isNotEmpty)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withAlpha(195),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  size: 11,
                                  color: AppTheme.warning,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  rating,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (isFavorite)
                        const Positioned(
                          top: 6,
                          right: 6,
                          child: Icon(
                            Icons.star_rounded,
                            size: 16,
                            color: AppTheme.warning,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  alignment: Alignment.centerLeft,
                  color: isFocused ? AppTheme.accentBlue : AppTheme.surfacePanel,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isFocused ? Colors.white : AppTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
