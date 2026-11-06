# Ghost Chat - Obfuscated Release Build Guide

This guide explains how to build Ghost Chat with maximum code obfuscation (80%+ target) and verify the obfuscation level.

## Prerequisites

- Flutter SDK (3.x or later)
- Android SDK with NDK 27.0.12077973
- apktool (for verification)

## Obfuscation Configuration

Ghost Chat uses a multi-layered obfuscation strategy:

1. **Flutter Obfuscation**: `--obfuscate` flag with split debug info
2. **R8 Full Mode**: Enabled in `android/gradle.properties` with `android.enableR8.fullMode=true`
3. **ProGuard Optimization**: Aggressive optimization flags in `android/app/proguard-rules.pro`
   - `-repackageclasses 'o'`: Repackages all classes into a single obfuscated package
   - `-allowaccessmodification`: Allows more aggressive optimization
   - `-overloadaggressively`: Reuses method names across unrelated classes
   - `-assumenosideeffects`: Strips debug logs (Log.d, Log.v, Log.i)
   - `-optimizationpasses 5`: Multiple optimization passes
   - Safe optimizations that don't break runtime behavior

## Build Commands

### Single APK (Universal)

```bash
flutter build apk --release --obfuscate --split-debug-info=build/app/outputs/symbols
```

Output: `build/app/outputs/flutter-apk/app-release.apk`

### Split APKs (Per ABI)

```bash
flutter build apk --release --obfuscate --split-debug-info=build/app/outputs/symbols --target-platform android-arm64 --split-per-abi
```

Output: Multiple APKs in `build/app/outputs/flutter-apk/`:
- `app-arm64-v8a-release.apk`
- `app-armeabi-v7a-release.apk`
- `app-x86_64-release.apk`

### App Bundle (Google Play)

```bash
flutter build appbundle --release --obfuscate --split-debug-info=build/app/outputs/symbols
```

Output: `build/app/outputs/bundle/release/app-release.aab`

## Verification Steps

### 1. Unpack the APK

```bash
apktool d build/app/outputs/flutter-apk/app-release.apk -o apk_unpacked
```

### 2. Check for Obfuscated Class Names

```bash
cd apk_unpacked
# Look for obfuscated class names in classes.dex
# Classes should be named like o.a, o.b, o.c instead of com.ghostech.ghoschat.*
```

### 3. Verify Original Identifiers Are Gone

```bash
# Search for original package names in non-resource files
grep -r "com.ghostech" --exclude-dir=res --exclude-dir=assets
# Should return minimal results (only in manifest and resources)

# Search for common class/method names that should be obfuscated
grep -r "GhostChat\|AppDataService\|MediaService" smali/ 2>/dev/null | wc -l
# Should return 0 or very few results
```

### 4. Check APK Size Reduction

```bash
ls -lh build/app/outputs/flutter-apk/app-release.apk
# Compare with a non-obfuscated build - should be 15-30% smaller
```

### 5. Verify classes.dex Size

```bash
cd apk_unpacked
ls -lh classes*.dex
# DEX files should be significantly smaller than non-obfuscated builds
```

## Obfuscation Target: 80%+

The 80%+ obfuscation target means:
- **80%+ of original class names** are replaced with short obfuscated names (e.g., `o.a`, `o.b`)
- **80%+ of original method names** are reused/overloaded across unrelated classes
- **Debug logs** are completely stripped from the release build
- **Dead code** is removed through R8 shrinking

### What Is NOT Obfuscated

Due to `-keep` rules, the following are preserved to prevent runtime crashes:
- Flutter framework classes (`io.flutter.**`)
- Firebase SDK (`com.google.firebase.**`, `com.google.android.gms.**`)
- WebRTC classes (`org.webrtc.**`, `com.cloudwebrtc.webrtc.**`)
- İyzico payment SDK (`com.iyzipay.**`)
- AndroidX framework (`androidx.**`)
- Kotlin standard library (`kotlin.**`)
- Resource identifiers and manifest entries

## Preserving Third-Party Integrations

The ProGuard rules in `android/app/proguard-rules.pro` use `-keep` directives to prevent obfuscation from breaking:
- **Firebase**: Authentication, Firestore, Storage
- **WebRTC**: flutter_webrtc plugin and native WebRTC library
- **LiveKit**: Implied by call features, covered by WebRTC rules
- **İyzico**: Payment integration SDK

### Adding More Keep Rules

If you encounter runtime crashes after building with obfuscation, they may indicate that a library is using reflection or dynamic class loading. To fix:

1. Check the crash logs for `ClassNotFoundException`, `NoSuchMethodException`, or similar errors
2. Identify the missing class or package name
3. Add a `-keep` rule in `android/app/proguard-rules.pro`:

```proguard
## Example: Keep a specific library
-keep class com.example.library.** { *; }
-dontwarn com.example.library.**
```

4. Rebuild and test again

### Testing the Obfuscated Build

1. Install the release APK on a test device:
   ```bash
   flutter install --release
   ```

2. Test all critical features:
   - User authentication (login, register, MFA)
   - Chat messaging (send, receive, E2EE)
   - Voice/video calls (WebRTC)
   - Payment flows (İyzico)
   - Media upload/download (Firebase Storage)

3. Monitor logs for any crashes:
   ```bash
   adb logcat | grep -i "ghoschat\|flutter\|firebase"
   ```

## Debug Symbols

Debug symbols are saved to `build/app/outputs/symbols/` for crash reporting. These are NOT included in the APK but can be uploaded to:
- Firebase Crashlytics
- Google Play Console (for deobfuscating crash reports)

Keep these files for every production release to map obfuscated stack traces back to readable code.

## Build Performance

With the optimizations in `android/gradle.properties`:
- `org.gradle.parallel=true`: Parallel module builds
- `org.gradle.caching=true`: Incremental builds with caching
- `org.gradle.daemon=true`: Gradle daemon for faster subsequent builds

First build may take 5-10 minutes. Subsequent builds should be 2-3 minutes.

## Troubleshooting

### Out of Memory During Build

If Gradle runs out of memory, reduce the heap size in `android/gradle.properties`:
```properties
org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=2G -XX:ReservedCodeCacheSize=512m
```

### APK Install Fails

Ensure you have the correct signing configuration in `android/app/build.gradle.kts` and the keystore file exists at `android/app/upload-keystore.jks`.

### Feature Breaks After Obfuscation

Add a `-keep` rule for the affected library as described in the "Adding More Keep Rules" section above.

## References

- [Flutter Obfuscation Documentation](https://docs.flutter.dev/deployment/obfuscate)
- [R8 Full Mode](https://developer.android.com/studio/build/shrink-code#full-mode)
- [ProGuard Manual](https://www.guardsquare.com/manual/configuration/usage)
