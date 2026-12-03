import 'package:flutter/material.dart';
import '../services/mpv_config.dart';
import '../services/player_manager.dart';
import '../theme/app_theme.dart';
import 'tv_focusable.dart';

/// Menampilkan dialog ringkas di bagian bawah layar untuk menyetel offset
/// sinkronisasi audio (-50 ms / Reset / +50 ms) secara real-time saat video berjalan.
Future<void> showAudioSyncDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black26,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final currentMs = MediaPlayerManager.instance.audioDelayMs;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 34, left: 24, right: 24),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 560),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppTheme.background.withAlpha(235),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.sync_rounded,
                            color: AppTheme.accentBlueBright,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Sinkronisasi Audio (A/V Sync)',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.accentBlue.withAlpha(45),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: AppTheme.accentBlue),
                            ),
                            child: Text(
                              formatAudioDelayMs(currentMs),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.accentBlueBright,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Suara lebih cepat dari video: tekan +50 ms  •  Suara telat: tekan -50 ms',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      FocusTraversalGroup(
                        policy: OrderedTraversalPolicy(),
                        child: Row(
                          children: [
                            Expanded(
                              child: _SyncActionButton(
                                label: '-50 ms',
                                onPressed: () async {
                                  await MediaPlayerManager.instance
                                      .setAudioDelayMs(currentMs - 50);
                                  setDialogState(() {});
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _SyncActionButton(
                                label: 'Reset (0 ms)',
                                onPressed: () async {
                                  await MediaPlayerManager.instance
                                      .setAudioDelayMs(0);
                                  setDialogState(() {});
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _SyncActionButton(
                                autofocus: true,
                                label: '+50 ms',
                                onPressed: () async {
                                  await MediaPlayerManager.instance
                                      .setAudioDelayMs(currentMs + 50);
                                  setDialogState(() {});
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _SyncActionButton(
                                label: 'Tutup',
                                isPrimary: true,
                                onPressed: () => Navigator.of(ctx).pop(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _SyncActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;
  final bool isPrimary;

  const _SyncActionButton({
    required this.label,
    required this.onPressed,
    this.autofocus = false,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      borderRadius: BorderRadius.circular(7),
      focusBorderColor: AppTheme.focusHighlight,
      onPressed: onPressed,
      builder: (_, isFocused) => Container(
        height: 40,
        alignment: Alignment.center,
        color: isFocused
            ? AppTheme.accentBlue
            : (isPrimary ? AppTheme.surfaceElevated : AppTheme.surfacePanel),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: isFocused ? Colors.white : AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}
