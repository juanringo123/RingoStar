import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import '../widgets/tv_focusable.dart';
import 'player_screen.dart';

/// Halaman detail film VOD beserta tombol Putar, Favorit, dan informasi lengkap.
class VodDetailScreen extends StatefulWidget {
  final XtreamService service;
  final VodStream vod;
  final bool initialFavorite;
  final ValueChanged<List<FavoriteItem>>? onFavoritesUpdated;

  const VodDetailScreen({
    super.key,
    required this.service,
    required this.vod,
    this.initialFavorite = false,
    this.onFavoritesUpdated,
  });

  @override
  State<VodDetailScreen> createState() => _VodDetailScreenState();
}

class _VodDetailScreenState extends State<VodDetailScreen> {
  VodInfo? _info;
  bool _isLoading = true;
  late bool _isFavorite;

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.initialFavorite;
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    try {
      final info = await widget.service.getVodInfo(widget.vod);
      if (!mounted) return;
      setState(() {
        _info = info;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _info = VodInfo.fromJson(const {}, widget.vod);
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleFavorite() async {
    final updated = await StorageService.toggleFavorite(
      FavoriteItem(
        type: FavoriteType.vod,
        id: widget.vod.streamId,
        title: widget.vod.name,
        imageUrl: widget.vod.streamIcon,
        categoryId: widget.vod.categoryId,
        extraExtension: widget.vod.containerExtension,
      ),
    );
    widget.onFavoritesUpdated?.call(updated);
    if (!mounted) return;
    setState(() {
      _isFavorite = updated.any(
        (e) => e.uniqueKey == '${FavoriteType.vod.name}_${widget.vod.streamId}',
      );
    });
  }

  void _playMovie() {
    final ext = _info?.containerExtension ?? widget.vod.containerExtension;
    final url = widget.service.buildVodUrl(
      widget.vod.streamId,
      extension: ext,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          service: widget.service,
          mediaType: PlayerMediaType.vod,
          title: _info?.name ?? widget.vod.name,
          subtitle: _info?.genre ?? 'Movie (VOD)',
          streamUrl: url,
          artworkUrl: _info?.coverImage ?? widget.vod.streamIcon,
          vodStream: widget.vod,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final cover = info?.coverImage.isNotEmpty == true
        ? info!.coverImage
        : widget.vod.streamIcon;
    final backdrop = info?.backdropPath.isNotEmpty == true
        ? info!.backdropPath
        : cover;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (backdrop.isNotEmpty)
            Opacity(
              opacity: 0.22,
              child: CachedNetworkImage(
                imageUrl: backdrop,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  AppTheme.background.withAlpha(248),
                  AppTheme.background.withAlpha(210),
                  AppTheme.background.withAlpha(235),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Kembali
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
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.borderSubtle),
                        ),
                        child: Text(
                          'Format: ${(info?.containerExtension ?? widget.vod.containerExtension).toUpperCase()}',
                          style: const TextStyle(
                            color: AppTheme.accentCyan,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Poster Film
                        Container(
                          width: 240,
                          height: 360,
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppTheme.borderSubtle),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withAlpha(130),
                                blurRadius: 24,
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: cover.isNotEmpty
                              ? CachedNetworkImage(
                                  imageUrl: cover,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) => const Icon(
                                    Icons.movie_rounded,
                                    size: 64,
                                    color: AppTheme.textMuted,
                                  ),
                                )
                              : const Icon(
                                  Icons.movie_rounded,
                                  size: 64,
                                  color: AppTheme.textMuted,
                                ),
                        ),
                        const SizedBox(width: 36),
                        // Detail Film
                        Expanded(
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  info?.name ?? widget.vod.name,
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    if ((info?.rating ?? widget.vod.rating)
                                        .isNotEmpty)
                                      _MetaChip(
                                        icon: Icons.star_rounded,
                                        label: info?.rating ?? widget.vod.rating,
                                        color: AppTheme.accentGoldBright,
                                      ),
                                    if (info != null &&
                                        info.releaseDate != '-')
                                      _MetaChip(
                                        icon: Icons.calendar_today_rounded,
                                        label: info.releaseDate,
                                      ),
                                    if (info != null && info.duration != '-')
                                      _MetaChip(
                                        icon: Icons.schedule_rounded,
                                        label: info.duration,
                                      ),
                                    if (info != null && info.genre != '-')
                                      _MetaChip(
                                        icon: Icons.category_rounded,
                                        label: info.genre,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 22),
                                if (_isLoading)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 20),
                                    child: CircularProgressIndicator(
                                      color: AppTheme.accentGold,
                                    ),
                                  )
                                else ...[
                                  Text(
                                    info?.plot ?? 'Sinopsis tidak tersedia.',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      height: 1.55,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  if (info != null && info.director != '-')
                                    _DetailLine('Sutradara', info.director),
                                  if (info != null && info.cast != '-')
                                    _DetailLine('Pemeran', info.cast),
                                ],
                                const SizedBox(height: 28),
                                Row(
                                  children: [
                                    TvFocusable(
                                      autofocus: true,
                                      borderRadius: BorderRadius.circular(12),
                                      onPressed: _playMovie,
                                      builder: (context, isFocused) {
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 28,
                                            vertical: 14,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: isFocused
                                                  ? [
                                                      AppTheme.accentGoldBright,
                                                      AppTheme.accentGold,
                                                    ]
                                                  : [
                                                      AppTheme.accentGold,
                                                      const Color(0xFFD97706),
                                                    ],
                                            ),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.play_arrow_rounded,
                                                color: AppTheme.background,
                                                size: 26,
                                              ),
                                              SizedBox(width: 8),
                                              Text(
                                                'Putar Film',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppTheme.background,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 16),
                                    TvFocusable(
                                      borderRadius: BorderRadius.circular(12),
                                      onPressed: _toggleFavorite,
                                      builder: (context, isFocused) {
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 22,
                                            vertical: 14,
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
                                                size: 22,
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                _isFavorite
                                                    ? 'Di Favorit'
                                                    : 'Tambah Favorit',
                                                style: const TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppTheme.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _MetaChip({
    required this.icon,
    required this.label,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color ?? AppTheme.accentCyan),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppTheme.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;

  const _DetailLine(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(
                color: AppTheme.accentCyan,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
