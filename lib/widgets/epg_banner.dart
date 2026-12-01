import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../theme/app_theme.dart';

/// Banner informasi EPG singkat untuk saluran Live TV yang sedang disorot.
class EpgBanner extends StatelessWidget {
  final LiveStream? channel;
  final List<EpgListing> listings;
  final bool isLoading;

  const EpgBanner({
    super.key,
    required this.channel,
    required this.listings,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final ch = channel;
    if (ch == null) {
      return Container(
        height: 110,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.borderSubtle),
        ),
        child: const Row(
          children: [
            Icon(Icons.live_tv_rounded, color: AppTheme.accentGold, size: 32),
            SizedBox(width: 14),
            Text(
              'Pilih saluran TV untuk melihat jadwal EPG & mulai menonton.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 15),
            ),
          ],
        ),
      );
    }

    final nowProgram = listings.isNotEmpty ? listings.first : null;
    final nextProgram = listings.length > 1 ? listings[1] : null;

    return Container(
      height: 118,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.surfaceElevated, AppTheme.surface],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle, width: 1.2),
      ),
      child: Row(
        children: [
          // Logo Saluran
          Container(
            width: 82,
            height: 82,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderSubtle),
            ),
            child: ch.streamIcon.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: ch.streamIcon,
                    fit: BoxFit.contain,
                    errorWidget: (_, __, ___) => const Icon(
                      Icons.tv_rounded,
                      color: AppTheme.textMuted,
                      size: 32,
                    ),
                  )
                : const Icon(
                    Icons.tv_rounded,
                    color: AppTheme.textMuted,
                    size: 32,
                  ),
          ),
          const SizedBox(width: 16),
          // Info Saluran + EPG Now & Next
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.danger,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${ch.num > 0 ? '${ch.num}. ' : ''}${ch.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (isLoading)
                  const Text(
                    'Memuat jadwal EPG...',
                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                  )
                else if (nowProgram == null)
                  const Text(
                    'Informasi EPG tidak tersedia untuk saluran ini. Tekan OK untuk menonton.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                  )
                else ...[
                  Row(
                    children: [
                      const Text(
                        'SEDANG TAYANG: ',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.accentGoldBright,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          nowProgram.title.isNotEmpty
                              ? nowProgram.title
                              : 'Acara Langsung',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      if (nowProgram.timeRangeLabel.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Text(
                          nowProgram.timeRangeLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.accentCyan,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: nowProgram.progress > 0 ? nowProgram.progress : 0.15,
                      minHeight: 4,
                      backgroundColor: AppTheme.borderSubtle,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppTheme.accentGold,
                      ),
                    ),
                  ),
                  if (nextProgram != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      'Berikutnya (${nextProgram.timeRangeLabel}): ${nextProgram.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
