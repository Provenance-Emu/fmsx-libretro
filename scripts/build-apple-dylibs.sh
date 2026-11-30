#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="${1:-$PWD/dist}"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
source_ref="${2:-HEAD}"
staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
git archive "$source_ref" | tar -xf - -C "$staging"
source_commit="$(git rev-parse "$source_ref^{commit}")"
printf '%s\n' "$source_commit" > "$output/SOURCE_COMMIT"
cd "$staging"

for os in ios tvos; do
    case "$os" in
        ios) minimum=-miphoneos-version-min=17.0 ;;
        tvos) minimum=-mappletvos-version-min=17.0 ;;
    esac
    build=(make platform="$os-arm64" PLATFORM_DEFINES="$minimum" LDFLAGS="$minimum" GIT_VERSION="${source_commit:0:7}")
    "${build[@]}" clean
    "${build[@]}" -j"$(sysctl -n hw.ncpu)"
    dylib="fmsx_libretro_$os.dylib"
    test "$(xcrun lipo -archs "$dylib")" = arm64
    xcrun vtool -show-build "$dylib" | grep -E "platform[[:space:]]+$(printf '%s' "$os" | tr '[:lower:]' '[:upper:]')$"
    xcrun nm -gU "$dylib" | awk '{print $NF}' > exports
    for symbol in api_version init deinit set_environment set_video_refresh set_audio_sample \
        set_audio_sample_batch set_input_poll set_input_state get_system_info get_system_av_info \
        set_controller_port_device reset run serialize_size serialize unserialize cheat_reset cheat_set \
        load_game load_game_special unload_game get_region get_memory_data get_memory_size; do
        grep -Fxq "_retro_$symbol" exports
    done
    rm -f "$output/$dylib.zip"
    zip -q -X "$output/$dylib.zip" "$dylib"
done
# Use the simulator SDK and target triple for each architecture. Keep the
# installed dylib basename so the RetroArch framework identifier stays stable.
for os in ios tvos; do
    case "$os" in
        ios) sdk=iphonesimulator; macho=IOSSIMULATOR ;;
        tvos) sdk=appletvsimulator; macho=TVOSSIMULATOR ;;
    esac
    sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
    for arch in arm64 x86_64; do
        build=(make platform=osx CROSS_COMPILE=1
            LIBRETRO_APPLE_PLATFORM="$arch-apple-${os}17.0-simulator"
            LIBRETRO_APPLE_ISYSROOT="$sysroot"
            GIT_VERSION="${source_commit:0:7}")
        "${build[@]}" clean
        "${build[@]}" -j"$(sysctl -n hw.ncpu)"
        mv fmsx_libretro.dylib "fmsx-$os-$arch.dylib"
    done
    dylib="fmsx_libretro_$os.dylib"
    xcrun lipo -create "fmsx-$os-arm64.dylib" "fmsx-$os-x86_64.dylib" -output "$dylib"
    for arch in arm64 x86_64; do
        xcrun vtool -arch "$arch" -show-build "$dylib" | grep -E "platform[[:space:]]+$macho$"
        xcrun nm -arch "$arch" -gU "$dylib" | awk '{print $NF}' > exports
        grep -Fxq _retro_api_version exports
        grep -Fxq _retro_load_game exports
        grep -Fxq _retro_run exports
    done
    zip -q -X "$output/simulator-$dylib.zip" "$dylib"
done
cp LICENSE "$output/"
(cd "$output" && shasum -a 256 *fmsx_libretro_*.dylib.zip SOURCE_COMMIT LICENSE > SHA256SUMS)
