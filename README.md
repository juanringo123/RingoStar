# Ringo Star — Android TV Xtream Codes IPTV Player

Aplikasi Android TV native berbasis **Flutter** dan **MediaKit (`libmpv`)** dengan package name `com.ringostar.iptv`.

## Fitur Utama
- **Android TV / Google TV Leanback Ready**: Muncul di launcher utama Android TV (`LEANBACK_LAUNCHER`), orientasi terkunci ke Landscape (`sensorLandscape`), dan mendukung navigasi penuh Remote TV (D-Pad Atas/Bawah/Kiri/Kanan/OK/Back).
- **Xtream Codes API (`player_api.php`)**: Login menggunakan Server URL, Username, dan Password dengan auto-login via `shared_preferences`.
- **Dashboard Lengkap**: Sidebar kiri collapsible (**Live TV**, **Movies (VOD)**, **Series**, **Favorit**, dan **Pengaturan/Info Akun** dengan masa aktif `exp_date` & `max_connections`).
- **EPG Singkat (`get_short_epg`)**: Menampilkan jadwal acara sedang tayang & berikutnya saat menyorot saluran Live TV.
- **Native Video Player (`media_kit`)**: Mendukung `.ts` (MPEG-TS), `.m3u8` (HLS), MKV/MP4 VOD, audio AC3/EAC3, pemilihan trek audio & subtitle, rasio aspek (`Fit`, `16:9`, `4:3`, `Zoom`, `Stretch`), dan *channel zapping* cepat dengan tombol Atas/Bawah saat fullscreen.

## Instal Langsung di Android TV (Via GitHub Releases + Downloader)
Setiap push ke branch `main` otomatis membangun APK lewat GitHub Actions (`.github/workflows/build-android-tv.yml`) dan mempublikasikannya ke GitHub Releases dengan URL permanen:

```text
https://github.com/juanringo123/RingoStar/releases/download/latest/RingoStar-AndroidTV.apk
```

### Langkah di Android TV / STB:
1. Pasang aplikasi **Downloader by AFTVnews** dari Google Play Store di Android TV Anda.
2. Buka **Downloader**, lalu masukkan URL di atas (atau perpendek dengan `aftv.news` / `tinyurl.com` agar menjadi kode angka pendek).
3. Tekan **Go** — APK akan terunduh dan Anda bisa langsung memilih **Install**.

---

## Membangun APK Secara Lokal (Opsional)
Jika membangun langsung di PC dengan Flutter SDK & Android SDK terpasang:

```bash
cd d:\IPTV\ringo_star_tv
flutter pub get
flutter build apk --release
```

File APK hasil build berada di:
`build/app/outputs/flutter-apk/app-release.apk`

## Cara Instal Alternatif (ADB / Flashdisk)
### 1. Via ADB (Jaringan Wi-Fi / LAN)
1. Aktifkan **Developer Options** & **USB/Network Debugging** di Android TV / STB.
2. Sambungkan via ADB dan instal APK:
```bash
adb connect <IP_ANDROID_TV>:5555
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

### 2. Via Flashdisk USB
1. Salin `app-release.apk` ke Flashdisk USB.
2. Colokkan Flashdisk ke port USB Android TV / STB.
3. Buka File Manager di TV, pilih `app-release.apk`, izinkan *Install unknown apps*, lalu pasang aplikasi.
