import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Membuat konfigurasi VideoController optimal untuk Android TV.
/// - `hw_plus`: Zero-copy `mediacodec_embed` + `mediacodec` (paling mulus, hemat CPU).
/// - `hw`: GPU texture `gpu` + `mediacodec-copy` (alternatif jika layar hitam di perangkat tertentu).
/// - `sw`: Software decoding CPU.
VideoControllerConfiguration buildTvVideoControllerConfig(String decoderMode) {
  switch (decoderMode) {
    case 'hw':
      return const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        vo: 'gpu',
        hwdec: 'mediacodec-copy',
        androidAttachSurfaceAfterVideoParameters: true,
      );
    case 'sw':
      return const VideoControllerConfiguration(
        enableHardwareAcceleration: false,
        androidAttachSurfaceAfterVideoParameters: true,
      );
    case 'hw_plus':
    default:
      return const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        vo: 'mediacodec_embed',
        hwdec: 'mediacodec',
        androidAttachSurfaceAfterVideoParameters: true,
      );
  }
}

String decoderModeLabel(String mode) {
  switch (mode) {
    case 'hw':
      return 'HW (GPU)';
    case 'sw':
      return 'SW (Software)';
    case 'hw_plus':
    default:
      return 'HW+ (MediaCodec)';
  }
}

String audioOutputLabel(String ao) {
  return ao == 'opensles' ? 'OpenSL ES' : 'AudioTrack (Android TV)';
}

String formatAudioDelayMs(int ms) {
  if (ms == 0) return '0 ms';
  return ms > 0 ? '+$ms ms' : '$ms ms';
}

/// Menerapkan offset audio (dalam milidetik) ke libmpv secara real-time tanpa reload stream.
Future<void> applyAudioDelayMs(Player player, int delayMs) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  final seconds = (delayMs.clamp(-2000, 2000) / 1000.0).toStringAsFixed(3);
  try {
    await platform.setProperty('audio-delay', seconds);
  } catch (_) {}
}

/// Mengonfigurasi properti native libmpv agar playback IPTV di Android TV mulus,
/// audio dan video tetap sinkron tanpa delay, dan buffer disimpan di RAM-only.
/// Catatan: Jangan menyetel `hwdec` di sini agar tidak menimpa `VideoControllerConfiguration`.
Future<void> configureIptvPlayer(
  Player player, {
  String audioOutput = 'audiotrack',
  int audioDelayMs = 0,
}) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;

  final delaySeconds =
      (audioDelayMs.clamp(-2000, 2000) / 1000.0).toStringAsFixed(3);

  final props = <String, String>{
    // Output & sinkronisasi Audio/Video Android TV
    'ao': audioOutput,
    'audio-buffer': '0.1',
    'audio-stream-silence': 'yes',
    'initial-audio-sync': 'yes',
    'autosync': '30',
    'video-sync': 'audio',
    'framedrop': 'decoder+vo',
    'vd-lavc-framedrop': 'nonref',
    'hr-seek': 'yes',
    'hr-seek-framedrop': 'yes',
    'mc': '2.0',
    'correct-pts': 'yes',
    'audio-delay': delaySeconds,

    // Demuxer & buffer RAM-only (maksimal 48 MiB, tanpa disk cache)
    'cache': 'yes',
    'cache-on-disk': 'no',
    'cache-secs': '4',
    'cache-pause': 'yes',
    'cache-pause-initial': 'yes',
    'cache-pause-wait': '1.0',
    'demuxer-max-bytes': '48MiB',
    'demuxer-max-back-bytes': '12MiB',
    'demuxer-readahead-secs': '5',
    'demuxer-lavf-analyzeduration': '2',
    'demuxer-lavf-probesize': '2000000',
    'network-timeout': '15',
    'deinterlace': 'no',
    'vd-lavc-fast': 'yes',
    'stream-lavf-o':
        'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx',
  };

  for (final entry in props.entries) {
    try {
      await platform.setProperty(entry.key, entry.value);
    } catch (_) {
      // Abaikan jika properti tertentu tidak didukung di perangkat/versi libmpv tertentu.
    }
  }
}
