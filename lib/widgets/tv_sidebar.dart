import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../theme/app_theme.dart';
import 'tv_focusable.dart';

enum TvNavSection {
  search,
  liveTv,
  movies,
  series,
  favorites,
  settings,
}

class _NavItemSpec {
  final TvNavSection section;
  final String label;
  final IconData icon;

  const _NavItemSpec(this.section, this.label, this.icon);
}

/// Panel navigasi kiri bergaya TiviMate:
/// - Ramping (62px) hanya menampilkan ikon saat fokus berada di konten.
/// - Melebar (232px) saat fokus masuk ke panel kiri, menampilkan label lengkap dan sisa masa aktif akun.
class TvSidebar extends StatelessWidget {
  final TvNavSection selectedSection;
  final bool isExpanded;
  final ValueChanged<bool> onSidebarFocusChanged;
  final ValueChanged<TvNavSection> onSelectSection;
  final XtreamUserInfo userInfo;
  final Map<TvNavSection, FocusNode> itemFocusNodes;

  const TvSidebar({
    super.key,
    required this.selectedSection,
    required this.isExpanded,
    required this.onSidebarFocusChanged,
    required this.onSelectSection,
    required this.userInfo,
    required this.itemFocusNodes,
  });

  static const List<_NavItemSpec> _items = [
    _NavItemSpec(TvNavSection.search, 'Search', Icons.search_rounded),
    _NavItemSpec(TvNavSection.liveTv, 'Live TV', Icons.live_tv_rounded),
    _NavItemSpec(TvNavSection.movies, 'Movies', Icons.movie_creation_rounded),
    _NavItemSpec(TvNavSection.series, 'Series', Icons.tv_rounded),
    _NavItemSpec(TvNavSection.favorites, 'Favorites', Icons.star_rounded),
    _NavItemSpec(TvNavSection.settings, 'Settings', Icons.settings_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onFocusChange: onSidebarFocusChanged,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: isExpanded ? 232 : 62,
          decoration: BoxDecoration(
            color: isExpanded ? AppTheme.surfacePanel : AppTheme.surface,
            border: const Border(
              right: BorderSide(color: AppTheme.borderSubtle, width: 1),
            ),
          ),
          child: Column(
            children: [
              // Brand Header
              Container(
                height: 64,
                padding: EdgeInsets.symmetric(horizontal: isExpanded ? 16 : 0),
                alignment: isExpanded ? Alignment.centerLeft : Alignment.center,
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: AppTheme.borderSubtle, width: 1),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: isExpanded
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppTheme.accentBlue,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: const Icon(
                        Icons.star_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    if (isExpanded) ...[
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ringo Star',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            Text(
                              'IPTV Player',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.accentBlueBright,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Item Menu
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final spec = _items[index];
                    final isSelected = spec.section == selectedSection;

                    return TvFocusable(
                      focusNode: itemFocusNodes[spec.section],
                      borderRadius: BorderRadius.circular(7),
                      focusBorderColor: AppTheme.focusHighlight,
                      borderWidth: 1.8,
                      onPressed: () => onSelectSection(spec.section),
                      onFocus: () => onSelectSection(spec.section),
                      builder: (context, isFocused) {
                        final bgColor = isFocused
                            ? AppTheme.accentBlue
                            : (isSelected
                                ? AppTheme.surfaceElevated
                                : Colors.transparent);
                        final fgColor = isFocused
                            ? Colors.white
                            : (isSelected
                                ? AppTheme.textPrimary
                                : AppTheme.textSecondary);

                        return Container(
                          height: 46,
                          padding: EdgeInsets.symmetric(
                            horizontal: isExpanded ? 12 : 0,
                          ),
                          color: bgColor,
                          child: Row(
                            mainAxisAlignment: isExpanded
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.center,
                            children: [
                              Icon(spec.icon, color: fgColor, size: 22),
                              if (isExpanded) ...[
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    spec.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: isSelected || isFocused
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: fgColor,
                                    ),
                                  ),
                                ),
                                if (isSelected && !isFocused)
                                  Container(
                                    width: 4,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: AppTheme.accentBlue,
                                      borderRadius: BorderRadius.circular(2),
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
              // Kartu Ringkas Sisa Masa Aktif Akun saat sidebar melebar
              if (isExpanded)
                Container(
                  margin: const EdgeInsets.all(10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.verified_user_rounded,
                            size: 14,
                            color: userInfo.isActive
                                ? AppTheme.success
                                : AppTheme.danger,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              userInfo.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Aktif: ${userInfo.remainingDaysLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.accentBlueBright,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Exp: ${userInfo.formattedExpDate}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Koneksi: ${userInfo.activeCons}/${userInfo.maxConnections}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
