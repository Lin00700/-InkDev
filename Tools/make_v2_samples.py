#!/usr/bin/env python3
"""生成墨匠 InkDev 的内置示例：v2 IPA、匹配 UUID 的 dSYM、批量崩溃日志、SQLite 数据库。

只依赖 Python 标准库（zipfile / plistlib / sqlite3 / struct）。
"""
import os
import struct
import zipfile
import plistlib
import sqlite3
import shutil

BASE = os.path.join(os.path.dirname(__file__), "..", "InkDev", "Resources", "SampleAssets")
BASE = os.path.abspath(BASE)

MAIN_UUID = bytes.fromhex("7B3C2E109A443F8B9D215E0C8A1B2F34")
V2_UUID = bytes.fromhex("A1B2C3D4E5F60718293A4B5C6D7E8F90")


def le32(v):
    return struct.pack("<I", v & 0xFFFFFFFF)


def le64(v):
    return struct.pack("<Q", v & 0xFFFFFFFFFFFFFFFF)


def build_macho(text_words, symbols, uuid_bytes, file_type=0x0A):
    header_size = 32
    segment_size = 72 + 80
    symtab_size = 24
    uuid_size = 24
    sizeofcmds = segment_size + symtab_size + uuid_size
    text_offset = header_size + sizeofcmds
    text_bytes = b"".join(le32(w) for w in text_words)
    symoff = text_offset + len(text_bytes)
    stroff = symoff + len(symbols) * 16

    strings = bytearray(b"\x00")
    entries = bytearray()
    for name, sym_type, value in symbols:
        strx = len(strings)
        strings += name.encode() + b"\x00"
        entries += le32(strx)
        entries += bytes([sym_type, 1])
        entries += struct.pack("<H", 0)
        entries += le64(value)

    out = bytearray()
    out += le32(0xFEEDFACF)
    out += le32(0x0100000C)
    out += le32(0)
    out += le32(file_type)
    out += le32(3)
    out += le32(sizeofcmds)
    out += le32(0)
    out += le32(0)

    # LC_SEGMENT_64 __TEXT
    out += le32(0x19) + le32(segment_size)
    out += b"__TEXT" + b"\x00" * 10
    out += le64(0x100000000)
    out += le64(len(text_bytes))
    out += le64(text_offset)
    out += le64(len(text_bytes))
    out += le32(5) + le32(5) + le32(1) + le32(0)
    out += b"__text" + b"\x00" * 10
    out += b"__TEXT" + b"\x00" * 10
    out += le64(0x100000000 + text_offset)
    out += le64(len(text_bytes))
    out += le32(text_offset) + le32(2) + le32(0) + le32(0)
    out += le32(0x80000400) + le32(0) + le32(0) + le32(0)

    # LC_SYMTAB
    out += le32(0x2) + le32(symtab_size)
    out += le32(symoff) + le32(len(symbols)) + le32(stroff) + le32(len(strings))

    # LC_UUID
    out += le32(0x1B) + le32(uuid_size) + uuid_bytes

    out += text_bytes + entries + strings
    return bytes(out)


def macho_uuid_offset(data):
    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", data, off)
        if cmd == 0x1B:
            return off + 8
        off += size
    return None


def patch_uuid(data, uuid_bytes):
    off = macho_uuid_offset(data)
    if off is None:
        raise RuntimeError("no LC_UUID")
    data = bytearray(data)
    data[off:off + 16] = uuid_bytes
    return bytes(data)


def rezip(src, dst, replace=None, extra=None):
    replace = replace or {}
    extra = extra or {}
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zout:
        for info in zin.infolist():
            if info.filename in replace:
                zout.writestr(info.filename, replace[info.filename])
            else:
                zout.writestr(info, zin.read(info.filename))
        for name, data in extra.items():
            zout.writestr(name, data)


def make_v2_ipa():
    src = os.path.join(BASE, "sample-app.ipa")
    dst = os.path.join(BASE, "sample-app-v2.ipa")

    with zipfile.ZipFile(src) as z:
        app_prefix = "Payload/墨匠示例.app/"
        info = plistlib.loads(z.read(app_prefix + "Info.plist"))
        main = z.read(app_prefix + "InkDemo")
        kit = z.read(app_prefix + "Frameworks/InkKit.framework/InkKit")

    info["CFBundleShortVersionString"] = "2.0"
    info["CFBundleVersion"] = "200"
    info["CFBundleDisplayName"] = "墨匠示例 2.0"
    if "CFBundleURLTypes" in info:
        info["CFBundleURLTypes"].append({"CFBundleURLSchemes": ["inkdemo2"]})
    new_info = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)

    patched_main = patch_uuid(main, V2_UUID)
    patched_kit = patch_uuid(kit, bytes.fromhex("B2C3D4E5F60718293A4B5C6D7E8F90A1"))

    extra = {
        app_prefix + "Frameworks/InkShare.framework/Info.plist": plistlib.dumps({
            "CFBundleIdentifier": "com.lin.inkdev.demo.InkShare",
            "CFBundleName": "InkShare",
            "CFBundleExecutable": "InkShare",
            "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": "2.0",
            "CFBundleVersion": "200",
            "MinimumOSVersion": "16.0",
        }, fmt=plistlib.FMT_BINARY),
        app_prefix + "Frameworks/InkShare.framework/InkShare": patched_kit,
        app_prefix + "new-feature.dat": b"INKDEV V2 NEW FEATURE\n" * 2048,
    }
    rezip(src, dst, replace={app_prefix + "Info.plist": new_info,
                             app_prefix + "InkDemo": patched_main}, extra=extra)
    print("v2 ipa:", os.path.getsize(dst))


def make_dsym():
    dst = os.path.join(BASE, "sample-app.dSYM.zip")
    symbols = [
        ("_$s7InkDemo11InkDemoAppV4bodyQrvg", 0x0F, 0x100000E00),
        ("_$s7InkDemo12InkBrushViewV4drawyyF", 0x0F, 0x100003FA0),
        ("_$s7InkDemo12InkBrushViewV4bodyQrvg", 0x0F, 0x100003E14),
        ("_$s7InkDemo12InkBrushViewV6stroke4path5widthySo7CGPatha_12CoreGraphics7CGFloatVtF", 0x0F, 0x100004120),
        ("_$s7InkDemo10BrushStoreV5brush3forAA0C0VSgSS_tF", 0x0F, 0x1000045C0),
        ("_main", 0x0F, 0x100002000),
    ]
    words = [0xD65F03C0] * 8
    dwarf = build_macho(words, symbols, MAIN_UUID, file_type=0x0A)
    info = plistlib.dumps({
        "CFBundleIdentifier": "com.apple.Xcode.dsym.com.lin.inkdev.demo",
        "CFBundleName": "InkDemo",
        "CFBundleShortVersionString": "2.3.1",
        "CFBundleVersion": "231",
        "dSYMVersion": 1,
    }, fmt=plistlib.FMT_BINARY)
    with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("墨匠示例.app.dSYM/Contents/Info.plist", info)
        z.writestr("墨匠示例.app.dSYM/Contents/Resources/DWARF/InkDemo", dwarf)
    print("dsym:", os.path.getsize(dst))


def make_crashes():
    base_header = {
        "app_name": "墨匠示例",
        "timestamp": "2026-12-03 09:12:44.00 +0800",
        "app_version": "2.3.1",
        "slice_uuid": "7b3c2e10-9a44-3f8b-9d21-5e0c8a1b2f34",
        "build_version": "231",
        "platform": 2,
        "bundleID": "com.lin.inkdev.demo",
        "share_with_app_devs": 0,
        "is_first_party": 0,
        "bug_type": "309",
        "os_version": "iPhone OS 17.4 (21E219)",
        "incident_id": "5C2B0F4D-88E3-4A71-B6C9-3D1F2E4A5B60",
        "name": "墨匠示例",
    }
    images = [
        {"source": "P", "arch": "arm64", "base": 4294967296, "size": 262144,
         "uuid": "7b3c2e10-9a44-3f8b-9d21-5e0c8a1b2f34",
         "path": "/private/var/containers/Bundle/Application/9F2C/墨匠示例.app/InkDemo",
         "name": "InkDemo", "cfBundleIdentifier": "com.lin.inkdev.demo"},
        {"source": "P", "arch": "arm64", "base": 4356313088, "size": 4063232,
         "uuid": "8c4d3f21-0b55-4a9c-8e32-6f1d9b2c3a45",
         "path": "/System/Library/Frameworks/SwiftUI.framework/SwiftUI",
         "name": "SwiftUI"},
        {"source": "P", "arch": "arm64", "base": 4360433664, "size": 2883584,
         "uuid": "9d5e4a32-1c66-4b0d-9f43-7a2e0c3d4b56",
         "path": "/System/Library/Frameworks/UIKitCore.framework/UIKitCore",
         "name": "UIKitCore"},
    ]

    def make(name, exception_type, signal, subtype, termination, frames, incident):
        header = dict(base_header)
        header["incident_id"] = incident
        header["timestamp"] = "2026-12-04 18:05:31.00 +0800"
        body = {
            "uptime": 92000,
            "procRole": "Foreground",
            "version": 2,
            "userID": 501,
            "deployVersion": 231,
            "modelCode": "iPhone15,2",
            "osVersion": {"train": "iPhone OS 17.4", "build": "21E219", "releaseType": "User"},
            "captureTime": "2026-12-04 18:05:31.1830 +0800",
            "incident": incident,
            "pid": 8123,
            "cpuType": "ARM-64",
            "procLaunch": "2026-12-04 18:05:12.4412 +0800",
            "procName": "墨匠示例",
            "procPath": "/private/var/containers/Bundle/Application/9F2C/墨匠示例.app/InkDemo",
            "bundleInfo": {"CFBundleShortVersionString": "2.3.1", "CFBundleVersion": "231",
                           "CFBundleIdentifier": "com.lin.inkdev.demo"},
            "exception": {"codes": "0x0000000000000000, 0x0000000000000000",
                          "rawCodes": [0, 0], "type": exception_type,
                          "signal": signal, "subtype": subtype},
            "termination": termination,
            "faultingThread": 0,
            "threads": [{"triggered": True, "id": 900,
                         "name": "com.apple.main-thread", "queue": "com.apple.main-thread",
                         "frames": frames},
                        {"triggered": False, "id": 901, "name": "com.apple.uikit.eventfetch-thread",
                         "queue": "com.apple.uikit.eventfetch-thread",
                         "frames": [{"imageIndex": 2, "imageOffset": 88212}]}],
            "usedImages": images,
        }
        path = os.path.join(BASE, name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(__import__("json").dumps(header, ensure_ascii=False) + "\n")
            f.write(__import__("json").dumps(body, ensure_ascii=False) + "\n")
        print(name, os.path.getsize(path))

    make("sample-crash-abort.ips", "EXC_CRASH", "SIGABRT",
         "UNCAUGHT EXCEPTION (NSInvalidArgumentException)",
         {"flags": 0, "code": 0, "namespace": "SIGNAL", "indicator": "Abort trap: 6",
          "byProc": "exc handler", "byPid": 8123},
         [{"imageIndex": 0, "imageOffset": 17620, "symbol": "InkBrushView.stroke(path:width:)"},
          {"imageIndex": 0, "imageOffset": 15892, "symbol": "InkBrushView.body.getter"},
          {"imageIndex": 1, "imageOffset": 224120, "symbol": "SwiftUI.ViewBodyAccessor.updateBody(of:changed:)"},
          {"imageIndex": 2, "imageOffset": 402118, "symbol": "UIView.layoutSubviews()"}],
         "6D3C1A5E-99F4-4B82-C7D0-4E2A3F5B6C71")

    make("sample-crash-watchdog.ips", "EXC_CRASH", "SIGKILL",
         "0x8BADF00D (watchdog timeout)",
         {"flags": 0, "code": 11, "namespace": "FRONTBOARD",
          "indicator": "0x8badf00d", "byProc": "SpringBoard", "byPid": 1},
         [{"imageIndex": 0, "imageOffset": 16288, "symbol": "InkBrushView.draw(_:)"},
          {"imageIndex": 0, "imageOffset": 22000, "symbol": "InkDemoApp.body.getter"},
          {"imageIndex": 1, "imageOffset": 198440, "symbol": "SwiftUI.BodyAccessor.runBody()"},
          {"imageIndex": 2, "imageOffset": 61104, "symbol": "CFRunLoopRunSpecific"}],
         "7E4D2B6F-AA05-4C93-D8E1-5F3B4A6C7D82")


def make_sqlite():
    dst = os.path.join(BASE, "sample.sqlite")
    if os.path.exists(dst):
        os.remove(dst)
    conn = sqlite3.connect(dst)
    cur = conn.cursor()
    cur.executescript("""
    CREATE TABLE devices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        model TEXT,
        ios_version TEXT,
        jailbreak TEXT,
        registered_at TEXT
    );
    CREATE TABLE tweaks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        package TEXT NOT NULL UNIQUE,
        name TEXT,
        version TEXT,
        architecture TEXT,
        rating TEXT
    );
    CREATE TABLE scan_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        created_at TEXT,
        file_name TEXT,
        verdict TEXT,
        notes TEXT
    );
    CREATE INDEX idx_tweaks_package ON tweaks(package);
    CREATE INDEX idx_logs_created ON scan_logs(created_at);
    """)
    devices = [
        ("林的书房 iPhone", "iPhone15,2", "17.4", "Dopamine 2.0", "2026-11-01 10:20"),
        ("备用机 SE", "iPhone12,8", "15.8", "palera1n", "2026-10-18 21:05"),
        ("测试用 iPad", "iPad13,4", "16.7", "无", "2026-09-30 08:40"),
    ]
    cur.executemany("INSERT INTO devices(name, model, ios_version, jailbreak, registered_at) VALUES (?,?,?,?,?)", devices)
    tweaks = [
        ("com.lin.inkbrush", "墨笔手势", "1.4.2", "iphoneos-arm64", "黄"),
        ("com.example.springboardtools", "桌面工具集", "2.0.1", "iphoneos-arm", "红"),
        ("org.tweak.cleaner", "缓存清理", "0.9.8", "iphoneos-arm64", "绿"),
        ("com.demo.bankhack", "银行伪装", "1.0.0", "iphoneos-arm", "红"),
    ]
    cur.executemany("INSERT INTO tweaks(package, name, version, architecture, rating) VALUES (?,?,?,?,?)", tweaks)
    logs = [
        ("2026-12-01 09:12", "sample-tweak.deb", "红", "postinst 下载远程脚本并写 LaunchDaemons"),
        ("2026-12-02 14:40", "sample-app.ipa", "绿", "未发现硬编码地址与异常权限"),
        ("2026-12-04 19:03", "demo.dSYM.zip", "黄", "UUID 不匹配，仅部分符号可还原"),
    ]
    cur.executemany("INSERT INTO scan_logs(created_at, file_name, verdict, notes) VALUES (?,?,?,?)", logs)
    conn.commit()
    conn.close()
    print("sqlite:", os.path.getsize(dst))


if __name__ == "__main__":
    make_v2_ipa()
    make_dsym()
    make_crashes()
    make_sqlite()
