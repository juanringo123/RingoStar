# MediaKit / libmpv native JNI keep rules
-keep class com.alexmercerind.** { *; }
-dontwarn com.alexmercerind.**
-keep class org.libsdl.** { *; }
-dontwarn org.libsdl.**
-keep class is.xyz.mpv.** { *; }
-dontwarn is.xyz.mpv.**

# Flutter & Kotlin keep rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keepattributes *Annotation*
