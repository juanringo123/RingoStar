import 'package:media_kit/media_kit.dart';

/// Mengonfigurasi properti native libmpv agar stream IPTV (.ts / .m3u8 / VOD)
/// tidak mudah ter-pause sendiri saat buffering jitter dan mendukung auto-reconnect.
Future<void> configureIptvPlayer(Player player) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;

  const props = <String, String>{
    'cache': 'yes',
    'cache-pause': 'no',
    'demuxer-max-bytes': '64MiB',
    'demuxer-max-back-bytes': '16MiB',
    'demuxer-readahead-secs': '10',
    'network-timeout': '15',
    'stream-lavf-o':
        'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5,reconnect_on_network_error=1,reconnect_on_http_error=4xx,5xx',
    'hwdec': 'auto-safe',
  };

  for (final entry in props.entries) {
    try {
      await platform.setProperty(entry.key, entry.value);
    } catch (_) {
      // Abaikan jika properti tertentu tidak didukung di perangkat/versi libmpv tertentu.
    }
  }
}
