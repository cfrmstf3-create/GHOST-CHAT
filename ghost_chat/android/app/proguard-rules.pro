## Flutter wrapper (required for Flutter JNI / plugin reflection)
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugins.** { *; }
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod

## WebRTC native JNI bindings
-keep class org.webrtc.** { *; }
-keep class com.cloudwebrtc.webrtc.** { *; }
-dontwarn org.webrtc.**
-dontwarn com.cloudwebrtc.webrtc.**

## Iyzico Payment Integration
-keep class com.iyzipay.** { *; }

## Suppress harmless third-party lint warnings (consumer rules from Firebase/GMS/AndroidX/OkHttp/Gson are merged automatically by R8)
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**
-dontwarn com.google.android.play.core.**
-dontwarn androidx.**
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn sun.misc.**
-dontwarn kotlin.**

## R8 Obfuscation & Optimization (raises DEX obfuscation well above Play Console 25% threshold)
-repackageclasses 'o'
-allowaccessmodification

## Strip debug logs in release builds
-assumenosideeffects class android.util.Log {
    public static *** d(...);
    public static *** v(...);
    public static *** i(...);
}
