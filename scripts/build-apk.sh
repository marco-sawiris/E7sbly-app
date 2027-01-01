#!/usr/bin/env bash
set -e

# Signing material is never stored in the repo.
# Export the keystore path and its passwords before running this script:
#   export E7SBLY_KEYSTORE="$HOME/keys/release.keystore"   # default: .tools/release.keystore
#   export E7SBLY_STOREPASS='<store password>'
#   export E7SBLY_KEYPASS='<key password>'                 # default: same as E7SBLY_STOREPASS
#   export E7SBLY_KEY_ALIAS='ehsably'                      # default: ehsably
# Passwords are handed to apksigner through the environment (env:), never on the command line.

PROJECT_DIR="$(pwd)"

echo "=== 1. Building React app ==="
npm run build
cp -rf dist/* app/src/main/assets/
rm -f app/src/main/assets/*.apk* app/src/main/assets/*.idsig app/src/main/assets/*.zip app/src/main/assets/*.tar.gz

ANDROID_JAR="/usr/lib/android-sdk/platforms/android-23/android.jar"
BUILD_DIR="/tmp/e7sbly_build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/gen" "$BUILD_DIR/classes" "$BUILD_DIR/dex"

echo "=== 2. Packaging resources and assets with aapt ==="
aapt package -f -m \
    -J "$BUILD_DIR/gen" \
    -M app/src/main/AndroidManifest.xml \
    -S app/src/main/res \
    -A app/src/main/assets \
    -I "$ANDROID_JAR" \
    -F "$BUILD_DIR/unaligned.apk"

echo "=== 3. Compiling Java sources ==="
javac -encoding UTF-8 -source 8 -target 8 \
    -bootclasspath "$ANDROID_JAR" \
    -d "$BUILD_DIR/classes" \
    app/src/main/java/com/ehsably/app/MainActivity.java "$BUILD_DIR/gen/com/ehsably/app/R.java"

echo "=== 4. Creating classes.dex ==="
dalvik-exchange --dex --output="$BUILD_DIR/classes.dex" "$BUILD_DIR/classes"

echo "=== 5. Adding classes.dex to APK ==="
cd "$BUILD_DIR"
aapt add unaligned.apk classes.dex
cd "$PROJECT_DIR"

echo "=== 6. Aligning APK ==="
zipalign -f -p 4 "$BUILD_DIR/unaligned.apk" "$BUILD_DIR/aligned.apk"

echo "=== 7. Signing APK ==="
KEYSTORE="${E7SBLY_KEYSTORE:-$PROJECT_DIR/.tools/release.keystore}"
KEY_ALIAS="${E7SBLY_KEY_ALIAS:-ehsably}"
: "${E7SBLY_STOREPASS:?E7SBLY_STOREPASS is not set - export the keystore password before building}"
export E7SBLY_KEYPASS="${E7SBLY_KEYPASS:-$E7SBLY_STOREPASS}"

if [ ! -f "$KEYSTORE" ]; then
    echo "Keystore not found at: $KEYSTORE" >&2
    echo "Keep the release keystore outside the repo (for example .tools/release.keystore)" >&2
    echo "or point E7SBLY_KEYSTORE at it. Do not generate a new key here:" >&2
    echo "a different key cannot install over the app that is already on phones." >&2
    exit 1
fi

apksigner sign --ks "$KEYSTORE" --ks-pass env:E7SBLY_STOREPASS --key-pass env:E7SBLY_KEYPASS \
    --ks-key-alias "$KEY_ALIAS" --out public/E7sbly-release.apk "$BUILD_DIR/aligned.apk"

# Also produce debug apk and official E7sbly-Final.apk
cp public/E7sbly-release.apk public/E7sbly-Final.apk
cp public/E7sbly-release.apk public/E7sbly-debug.apk

echo "=== 8. Verifying APK signature ==="
apksigner verify --verbose public/E7sbly-Final.apk

echo "=== APK build completed successfully! ==="
ls -lh public/E7sbly-Final.apk public/E7sbly-release.apk
