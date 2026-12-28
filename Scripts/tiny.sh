#!/bin/bash
set -euo pipefail
rev=39021c5372df3d311c9968583c60331e03ab097b
mkdir -p Vendor/headers
git init -q Vendor/tiny
git -C Vendor/tiny fetch --depth=1 --filter=blob:none https://github.com/dkaraush/tinyasr.git "$rev"
git -C Vendor/tiny sparse-checkout init --no-cone
printf '/*\n!/models/*\n/models/en-ru-uk.tzf.gz\n/models/silero_vad.onnx.gz\n' > Vendor/tiny/.git/info/sparse-checkout
git -C Vendor/tiny checkout --detach FETCH_HEAD
rustup target add aarch64-apple-ios
(
  cd Vendor/tiny
  IPHONEOS_DEPLOYMENT_TARGET=26.0 cargo build --release --features c-api --target aarch64-apple-ios --lib
)
cp Vendor/tiny/include/tinyasr.h Vendor/headers/
echo 'module TinyASR { header "tinyasr.h" export * }' > Vendor/headers/module.modulemap
xcodebuild -create-xcframework -library "$PWD/Vendor/tiny/target/aarch64-apple-ios/release/libtinyasr.a" -headers "$PWD/Vendor/headers" -output Vendor/TinyASR.xcframework
for f in en-ru-uk.tzf silero_vad.onnx; do
  gzip -dc "Vendor/tiny/models/$f.gz" > "App/Resources/$f"
  test -s "App/Resources/$f"
done
cat >> project.yml <<'YAML'
    dependencies:
      - framework: Vendor/TinyASR.xcframework
        embed: false
YAML
