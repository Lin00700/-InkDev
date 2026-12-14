#!/bin/sh
# 墨匠 InkDev · 核心引擎单元测试（Linux Swift 6.0.3）
#
# 只编译不依赖 UIKit / SwiftUI 的纯 Swift 引擎：
#   Utilities / FormatTools / Deflate / ZipArchive / MachOParser / IPAAnalyzer /
#   X509Summary / CrashLog / SecurityScanner / MachOAdvanced / IPADiff /
#   SigningCenter / CrashSymbolicator / FileToolbox / ConfigEditor / ReportCenter / DylibAnalyzer
#
# 用法：SWIFT_TOOLCHAIN=/path/to/swift-6.0.3-RELEASE-ubuntu22.04 ./Tests/run-tests.sh
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLCHAIN="${SWIFT_TOOLCHAIN:-/workspace/toolchain/swift-6.0.3-RELEASE-ubuntu22.04}"
BUILD="${BUILD_DIR:-$ROOT/build-tests}"
mkdir -p "$BUILD"
SHIMS="$ROOT/Tests/linux-shims"
mkdir -p "$SHIMS"

# Linux 侧替代 CryptoKit / Compression / Security 的最小桩：
# 真实 iOS 构建使用系统框架，这里只让纯 Swift 引擎能编译与跑测试。
cat > "$SHIMS/Shims.swift" <<'SWIFT'
import Foundation
public enum SHA256 {
    public static func hash(data: Data) -> [UInt8] { return [UInt8](repeating: 0, count: 32) }
}
public enum Insecure {
    public enum SHA1 {
        public static func hash(data: Data) -> [UInt8] { return [UInt8](repeating: 0, count: 20) }
    }
}
extension URL {
    public func startAccessingSecurityScopedResource() -> Bool { return true }
    public func stopAccessingSecurityScopedResource() {}
}
public final class NSFileCoordinator {
    public struct ReadingOptions: OptionSet {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
    }
    public init() {}
    public func coordinate(readingItemAt url: URL, options: ReadingOptions = [], error: inout NSError?, byAccessor: (URL) -> Void) {
        byAccessor(url)
        error = nil
    }
}
SWIFT

cp "$ROOT/Tests/linux-shims/CompressionShim.swift" "$SHIMS/CompressionShim.swift" 2>/dev/null || true
cp "$ROOT/Tests/linux-shims/ProvisioningStub.swift" "$SHIMS/ProvisioningStub.swift" 2>/dev/null || true

# 去掉 iOS 专属 import 的副本
sed '/^import Compression$/d' "$ROOT/InkDev/Sources/Core/ZipArchive.swift" > "$SHIMS/ZipArchive.swift"
sed '/^import Compression$/d' "$ROOT/InkDev/Sources/Core/DebArchive.swift" > "$SHIMS/DebArchive.swift"
sed '/^import CryptoKit$/d'  "$ROOT/InkDev/Sources/Core/Utilities.swift" > "$SHIMS/Utilities.swift"

CORE="$ROOT/InkDev/Sources/Core"
SOURCES="$SHIMS/Shims.swift $SHIMS/CompressionShim.swift $SHIMS/Utilities.swift $SHIMS/ZipArchive.swift $SHIMS/ProvisioningStub.swift $SHIMS/DebArchive.swift \
$CORE/FormatTools.swift $CORE/Deflate.swift $CORE/MachOParser.swift $CORE/IPAAnalyzer.swift $CORE/X509Summary.swift \
$CORE/CrashLog.swift $CORE/DebScanner.swift $CORE/SecurityScanner.swift $CORE/MachOAdvanced.swift $CORE/IPADiff.swift \
$CORE/SigningCenter.swift $CORE/CrashSymbolicator.swift $CORE/FileToolbox.swift $CORE/ConfigEditor.swift \
$CORE/ReportCenter.swift $CORE/DebBehavior.swift $CORE/DylibAnalyzer.swift $ROOT/Tests/main.swift"

echo "== 类型检查 =="
swiftc -typecheck \
  -Xcc -fmodule-map-file="$TOOLCHAIN/usr/lib/swift/linux/x86_64/glibc.modulemap" \
  -Xcc -isystem -Xcc /workspace/toolchain/sysroot/usr/include \
  -Xcc -isystem -Xcc /workspace/toolchain/sysroot/usr/include/x86_64-linux-gnu \
  $SOURCES

echo "== 编译 =="
cd "$BUILD"
rm -f ./*.o test-run
swiftc -c -module-name InkCore $SOURCES \
  -Xcc -fmodule-map-file="$TOOLCHAIN/usr/lib/swift/linux/x86_64/glibc.modulemap" \
  -Xcc -isystem -Xcc /workspace/toolchain/sysroot/usr/include \
  -Xcc -isystem -Xcc /workspace/toolchain/sysroot/usr/include/x86_64-linux-gnu

echo "== 链接 =="
clang -B/workspace/toolchain/crt -pie -o test-run ./*.o \
  -L/workspace/toolchain/crt -L/workspace/toolchain/sysroot/usr/lib/x86_64-linux-gnu \
  -L"$TOOLCHAIN/usr/lib/swift/linux" \
  -lswiftSwiftOnoneSupport -lswiftCore -lswift_Concurrency -lswift_StringProcessing \
  -lswift_RegexParser -lswiftGlibc -lBlocksRuntime -ldispatch -lswiftDispatch \
  -lFoundation -lFoundationEssentials -lFoundationInternationalization \
  -lm -lpthread -lutil -ldl -rpath "$TOOLCHAIN/usr/lib/swift/linux"

echo "== 运行 =="
INKDEV_SAMPLES="$ROOT/InkDev/Resources/SampleAssets" LD_LIBRARY_PATH="$TOOLCHAIN/usr/lib/swift/linux" ./test-run
