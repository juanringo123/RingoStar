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

/// Mengonfigurasi properti native libmpv agar playback IPTV di Android TV mulus tanpa stutter.
/// Catatan: Jangan menyetel `hwdec` di sini agar tidak menimpa `VideoControllerConfiguration`.
Future<void> configureIptvPlayer(Player player) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;

  const props = <String, String>{
    'cache': 'yes',
    'cache-on-disk': 'no',
    'cache-secs': '6',
    'cache-pause': 'yes',
    'cache-pause-initial': 'yes',
    'cache-pause-wait': '1.5',
    'demuxer-max-bytes': '48MiB',
    'demuxer-max-back-bytes': '12MiB',
    'demuxer-readahead-secs': '6',
    'network-timeout': '15',
    'video-sync': 'audio',
    'framedrop': 'vo',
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
