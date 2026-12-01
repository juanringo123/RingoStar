import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'tv_focusable.dart';

enum TvNavSection {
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

/// Sidebar kiri yang otomatis melebar saat fokus di menu navigasi,
/// dan menyusut menjadi icon rail saat fokus berpindah ke konten.
class TvSidebar extends StatelessWidget {
  final TvNavSection selectedSection;
  final bool isExpanded;
  final ValueChanged<bool> onSidebarFocusChanged;
  final ValueChanged<TvNavSection> onSelectSection;
  final String username;
  final Map<TvNavSection, FocusNode> itemFocusNodes;

  const TvSidebar({
    super.key,
    required this.selectedSection,
    required this.isExpanded,
    required this.onSidebarFocusChanged,
    required this.onSelectSection,
    required this.username,
    required this.itemFocusNodes,
  });

  static const List<_NavItemSpec> _items = [
    _NavItemSpec(TvNavSection.liveTv, 'Live TV', Icons.live_tv_rounded),
    _NavItemSpec(TvNavSection.movies, 'Movies (VOD)', Icons.movie_creation_rounded),
    _NavItemSpec(TvNavSection.series, 'Series', Icons.tv_rounded),
    _NavItemSpec(TvNavSection.favorites, 'Favorit', Icons.star_rounded),
    _NavItemSpec(TvNavSection.settings, 'Pengaturan', Icons.settings_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      onFocusChange: onSidebarFocusChanged,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          width: isExpanded ? 236 : 78,
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(
              right: BorderSide(color: AppTheme.borderSubtle, width: 1.2),
            ),
          ),
          child: Column(
            children: [
              // Header Brand Ringo Star
              Container(
                height: 76,
                padding: EdgeInsets.symmetric(horizontal: isExpanded ? 18 : 0),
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
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [AppTheme.accentGold, AppTheme.accentGoldBright],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.star_rounded,
                        color: AppTheme.background,
                        size: 26,
                      ),
                    ),
                    if (isExpanded) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Ringo Star',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                                letterSpacing: 0.3,
                              ),
                            ),
                            Text(
                              username.isNotEmpty ? username : 'Android TV',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.accentCyan,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Daftar Menu Navigasi
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final spec = _items[index];
                    final isSelected = spec.section == selectedSection;

                    return TvFocusable(
                      focusNode: itemFocusNodes[spec.section],
                      borderRadius: BorderRadius.circular(12),
                      focusScale: 1.03,
                      onPressed: () => onSelectSection(spec.section),
                      onFocus: () => onSelectSection(spec.section),
                      builder: (context, isFocused) {
                        final bgColor = isFocused
                            ? AppTheme.accentGold.withAlpha(42)
                            : (isSelected
                                ? AppTheme.surfaceElevated
                                : Colors.transparent);
                        final fgColor = isFocused
                            ? AppTheme.accentGoldBright
                            : (isSelected
                                ? AppTheme.textPrimary
                                : AppTheme.textSecondary);

                        return Container(
                          height: 50,
                          padding: EdgeInsets.symmetric(
                            horizontal: isExpanded ? 14 : 0,
                          ),
                          decoration: BoxDecoration(
                            color: bgColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: isExpanded
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.center,
                            children: [
                              Icon(spec.icon, color: fgColor, size: 24),
                              if (isExpanded) ...[
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    spec.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: isSelected || isFocused
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: fgColor,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: AppTheme.accentGoldBright,
                                      shape: BoxShape.circle,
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
              if (isExpanded)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'D-Pad Kanan untuk konten',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
