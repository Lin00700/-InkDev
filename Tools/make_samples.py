#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成墨匠 InkDev 的内置示例文件：示例 IPA、示例描述文件、示例 p12、示例崩溃日志。
全部用标准库 + openssl 生成，不联网。
"""
import os, plistlib, random, struct, subprocess, uuid, zipfile, json, datetime, io

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "InkDev", "Resources", "SampleAssets")
TMP = os.path.join(ROOT, ".sample-tmp")
os.makedirs(ASSETS, exist_ok=True)
os.makedirs(TMP, exist_ok=True)

TEAM = "ABCDE12345"
DEMO_BUNDLE = "com.lin.inkdev.demo"
NOW = datetime.datetime(2026, 11, 20, 12, 0, 0)

ENTITLEMENTS = {
    "application-identifier": TEAM + "." + DEMO_BUNDLE,
    "com.apple.developer.team-identifier": TEAM,
    "get-task-allow": True,
    "keychain-access-groups": [TEAM + "." + DEMO_BUNDLE],
    "aps-environment": "development",
    "com.apple.security.application-groups": ["group.com.lin.inkdev.demo"],
    "com.apple.developer.networking.networkextension": ["packet-tunnel-provider"],
    "com.apple.developer.kernel.increased-memory-limit": True,
}

DEVICES = [
    "00008030-000A1B2C3D4E5F60",
    "00008110-000C4D5E6F708192",
    "a1b2c3d4e5f60718293a4b5c6d7e8f9012345678",
]


def xml_plist(obj):
    return plistlib.dumps(obj, fmt=plistlib.FMT_XML, sort_keys=False)


def make_cert():
    key = os.path.join(TMP, "key.pem")
    cert = os.path.join(TMP, "cert.pem")
    der = os.path.join(TMP, "cert.der")
    if not os.path.exists(cert):
        subprocess.run([
            "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
            "-keyout", key, "-out", cert, "-days", "400",
            "-subj", "/CN=Apple Development: lin (ABCDE12345)/OU=" + TEAM + "/O=lin/C=US",
            "-addext", "basicConstraints=critical,CA:FALSE",
            "-addext", "keyUsage=critical,digitalSignature",
            "-addext", "extendedKeyUsage=codeSigning"
        ], check=True, capture_output=True)
    subprocess.run(["openssl", "x509", "-in", cert, "-outform", "DER", "-out", der],
                   check=True, capture_output=True)
    with open(der, "rb") as f:
        return f.read(), key, cert


def make_p12(key, cert):
    out = os.path.join(ASSETS, "sample-developer.p12")
    subprocess.run([
        "openssl", "pkcs12", "-export", "-inkey", key, "-in", cert,
        "-out", out, "-passout", "pass:inkdev", "-name", "Apple Development: lin",
        "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "SHA1"
    ], check=True, capture_output=True)
    return out


def make_profile(cert_der):
    profile = {
        "AppIDName": "InkDev Demo",
        "ApplicationIdentifierPrefix": [TEAM],
        "CreationDate": NOW - datetime.timedelta(days=20),
        "DeveloperCertificates": [cert_der],
        "Entitlements": ENTITLEMENTS,
        "ExpirationDate": NOW + datetime.timedelta(days=345),
        "IsXcodeManaged": False,
        "Name": "墨匠示例 · 开发描述文件",
        "Platform": ["iOS"],
        "ProvisionedDevices": DEVICES,
        "TeamIdentifier": [TEAM],
        "TeamName": "lin",
        "TimeToLive": 365,
        "UUID": str(uuid.uuid4()).upper(),
        "Version": 1,
    }
    xml = xml_plist(profile)
    # 模拟 CMS 外壳：DER 头 + 中间证书占位 + XML + 尾部
    fake_cms = b"\x30\x82\x0c\x00\x06\x09\x2a\x86\x48\x86\xf7\x0d\x01\x07\x02\xa0\x82\x0b\xf1" + b"\x00" * 64
    body = fake_cms + xml + b"\x00" * 32
    out = os.path.join(ASSETS, "sample-developer.mobileprovision")
    with open(out, "wb") as f:
        f.write(body)
    return body, profile


# ---------- Mach-O 构造 ----------

def lc(cmd, body):
    size = 8 + len(body)
    pad = (8 - size % 8) % 8
    return struct.pack("<II", cmd, size + pad) + body + b"\x00" * pad


def segment(name, vmaddr, vmsize, fileoff, filesize, maxprot=7, initprot=5):
    body = name.encode().ljust(16, b"\x00") + struct.pack(
        "<QQQQiiII", vmaddr, vmsize, fileoff, filesize, maxprot, initprot, 0, 0)
    return lc(0x19, body)


def dylib(cmd, path, current=0x00010000, compat=0x00010000):
    p = path.encode() + b"\x00"
    body = struct.pack("<IIII", 24, 2, current, compat) + p
    return lc(cmd, body)


def rpath(path):
    p = path.encode() + b"\x00"
    body = struct.pack("<I", 12) + p
    return lc(0x8000001C, body)


def build_version(minos=(16, 0, 0), sdk=(18, 2, 0)):
    enc = lambda t: (t[0] << 16) | (t[1] << 8) | t[2]
    return lc(0x32, struct.pack("<IIII", 2, enc(minos), enc(sdk), 0))


def entitlements_blob(xml):
    payload = xml + b"\x00" * ((4 - len(xml) % 4) % 4)
    ent = struct.pack(">II", 0xFADE7171, 8 + len(payload)) + payload
    super_blob = struct.pack(">III", 0xFADE0CC0, 12 + 8 + len(ent), 1) + struct.pack(">II", 5, 20) + ent
    return super_blob


def macho(filetype=2, cryptid=0, libs=None, rpaths=None, size=0x5000, uuid_bytes=None):
    libs = libs or ["/usr/lib/libSystem.B.dylib"]
    rpaths = rpaths or ["@executable_path/Frameworks"]
    uuid_bytes = uuid_bytes or uuid.uuid4().bytes

    sig = entitlements_blob(xml_plist(ENTITLEMENTS))
    sig_offset = 0x4000
    # 先放占位，后面统一算 cmdsize 总量
    cmds = []
    cmds.append(segment("__TEXT", 0x100000000, sig_offset, 0, sig_offset))
    cmds.append(segment("__LINKEDIT", 0x100000000 + sig_offset, 0x4000, sig_offset, len(sig)))
    cmds.append(lc(0x1B, uuid_bytes))
    cmds.append(build_version())
    for lib in libs:
        cmds.append(dylib(0xC, lib))
    cmds.append(dylib(0x80000018, "/usr/lib/libc++.1.dylib"))
    for rp in rpaths:
        cmds.append(rpath(rp))
    if cryptid >= 0:
        cmds.append(lc(0x2C, struct.pack("<IIII", 0x1000, 0x2000, cryptid, 0)))
    cmds.append(lc(0x28, struct.pack("<QQ", 0x3F00, 0)))
    cmds.append(lc(0x1D, struct.pack("<II", sig_offset, len(sig))))

    body = b"".join(cmds)
    header = struct.pack("<IiiIIII", 0xFEEDFACF, 0x0100000C, 0, filetype, len(cmds), len(body), 0x00200085)
    header += struct.pack("<I", 0)
    blob = header + body
    if len(blob) > sig_offset:
        raise SystemExit("load commands too large")
    blob = blob + b"\x00" * (sig_offset - len(blob)) + sig
    if size > len(blob):
        blob = blob + b"\x00" * (size - len(blob))
    return blob


def app_info():
    return {
        "CFBundleDevelopmentRegion": "zh_CN",
        "CFBundleDisplayName": "墨匠示例",
        "CFBundleExecutable": "InkDemo",
        "CFBundleIdentifier": DEMO_BUNDLE,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": "InkDemo",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "2.3.1",
        "CFBundleVersion": "231",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "16.0",
        "UIDeviceFamily": [1, 2],
        "UILaunchScreen": {},
        "CFBundleURLTypes": [
            {"CFBundleURLName": DEMO_BUNDLE,
             "CFBundleURLSchemes": ["inkdemo", "mojiang"]}
        ],
        "UIRequiredDeviceCapabilities": ["arm64"],
        "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60"]}},
    }


def extension_info():
    return {
        "CFBundleDisplayName": "墨匠示例小组件",
        "CFBundleExecutable": "InkWidget",
        "CFBundleIdentifier": DEMO_BUNDLE + ".widget",
        "CFBundleName": "InkWidget",
        "CFBundlePackageType": "XPC!",
        "CFBundleShortVersionString": "2.3.1",
        "CFBundleVersion": "231",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "16.0",
        "NSExtension": {
            "NSExtensionPointIdentifier": "com.apple.widgetkit-extension",
            "NSExtensionPrincipalClass": "$(PRODUCT_MODULE_NAME).InkWidgetBundle"
        },
    }


def make_ipa(cert_der, profile_bytes):
    app = "Payload/墨匠示例.app/"
    ext = app + "PlugIns/InkWidget.appex/"
    fw = app + "Frameworks/InkKit.framework/"
    out = os.path.join(ASSETS, "sample-app.ipa")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr(app + "Info.plist", plistlib.dumps(app_info(), fmt=plistlib.FMT_BINARY))
        z.writestr(app + "InkDemo", macho(filetype=2, cryptid=0,
                                          libs=["/usr/lib/libSystem.B.dylib",
                                                "@rpath/InkKit.framework/InkKit",
                                                "/System/Library/Frameworks/SwiftUI.framework/SwiftUI"],
                                          rpaths=["@executable_path/Frameworks"]))
        z.writestr(ext + "Info.plist", plistlib.dumps(extension_info(), fmt=plistlib.FMT_BINARY))
        z.writestr(ext + "InkWidget", macho(filetype=8, cryptid=0,
                                            libs=["/usr/lib/libSystem.B.dylib"],
                                            rpaths=[],
                                            size=0x4800))
        z.writestr(fw + "Info.plist", plistlib.dumps({
            "CFBundleExecutable": "InkKit",
            "CFBundleIdentifier": DEMO_BUNDLE + ".kit",
            "CFBundleName": "InkKit",
            "CFBundlePackageType": "FMWK",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "MinimumOSVersion": "16.0",
        }, fmt=plistlib.FMT_XML))
        z.writestr(fw + "InkKit", macho(filetype=6, cryptid=0,
                                        libs=["/usr/lib/libSystem.B.dylib"],
                                        rpaths=["@loader_path"],
                                        size=0x4600))
        z.writestr(app + "embedded.mobileprovision", profile_bytes)
        z.writestr(app + "PkgInfo", b"APPL????")
        # 体积排行用的真实体量文件
        rnd = random.Random(20261120)
        brush = bytes(rnd.getrandbits(8) for _ in range(390000))
        z.writestr(app + "Assets.car", brush)
        z.writestr(app + "InkBrush.ttf", bytes(rnd.getrandbits(8) for _ in range(96000)))
        z.writestr(app + "zh-Hans.lproj/Localizable.strings", ("\"hello\" = \"你好，墨匠\";\n" * 800).encode("utf-8"))
        z.writestr(app + "PrivacyInfo.xcprivacy", plistlib.dumps({
            "NSPrivacyTracking": False,
            "NSPrivacyCollectedDataTypes": [],
            "NSPrivacyAccessedAPITypes": [
                {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryFileTimestamp",
                 "NSPrivacyAccessedAPITypeReasons": ["C617.1"]}
            ],
        }, fmt=plistlib.FMT_XML))
    return out


def make_crash():
    header = {
        "app_name": "墨匠示例",
        "timestamp": "2026-11-19 21:42:07.00 +0800",
        "app_version": "2.3.1",
        "slice_uuid": "7B3C2E10-9A44-3F8B-9D21-5E0C8A1B2F34",
        "build_version": "231",
        "platform": 2,
        "bundleID": DEMO_BUNDLE,
        "share_with_app_devs": 0,
        "is_first_party": 0,
        "bug_type": "309",
        "os_version": "iPhone OS 17.4 (21E219)",
        "incident_id": "4B1A9E3C-77D2-4A60-9A5B-2C1E8F0D3A76",
        "name": "墨匠示例",
    }
    body = {
        "uptime": 184320,
        "procRole": "Foreground",
        "version": 2,
        "userID": 501,
        "deployVersion": 231,
        "modelCode": "iPhone15,2",
        "coalitionID": 1234,
        "osVersion": {"train": "iPhone OS 17.4", "build": "21E219", "releaseType": "User"},
        "captureTime": "2026-11-19 21:42:07.1830 +0800",
        "incident": "4B1A9E3C-77D2-4A60-9A5B-2C1E8F0D3A76",
        "pid": 6621,
        "cpuType": "ARM-64",
        "procLaunch": "2026-11-19 21:41:32.4412 +0800",
        "procName": "墨匠示例",
        "procPath": "/private/var/containers/Bundle/Application/9F2C/墨匠示例.app/InkDemo",
        "bundleInfo": {
            "CFBundleShortVersionString": "2.3.1",
            "CFBundleVersion": "231",
            "CFBundleIdentifier": DEMO_BUNDLE,
        },
        "exception": {
            "codes": "0x0000000000000001, 0x0000000000000000",
            "rawCodes": [1, 0],
            "type": "EXC_BAD_ACCESS",
            "signal": "SIGSEGV",
            "subtype": "KERN_INVALID_ADDRESS at 0x0000000000000010",
        },
        "termination": {
            "flags": 0,
            "code": 11,
            "namespace": "SIGNAL",
            "indicator": "Segmentation fault: 11",
            "byProc": "exc handler",
            "byPid": 6621,
        },
        "faultingThread": 0,
        "threads": [
            {
                "triggered": True,
                "id": 775,
                "name": "com.apple.main-thread",
                "queue": "com.apple.main-thread",
                "frames": [
                    {"imageIndex": 0, "imageOffset": 16288, "symbol": "InkBrushView.draw(_:)", "symbolLocation": 44, "sourceFile": "InkBrushView.swift", "sourceLine": 128},
                    {"imageIndex": 0, "imageOffset": 15892, "symbol": "InkBrushView.body.getter", "symbolLocation": 12, "sourceFile": "InkBrushView.swift", "sourceLine": 76},
                    {"imageIndex": 1, "imageOffset": 224120, "symbol": "SwiftUI.ViewBodyAccessor.updateBody(of:changed:)"},
                    {"imageIndex": 1, "imageOffset": 198440, "symbol": "SwiftUI.BodyAccessor.runBody()"},
                    {"imageIndex": 2, "imageOffset": 88212, "symbol": "UIHostingController.viewWillLayoutSubviews()"},
                    {"imageIndex": 3, "imageOffset": 402118, "symbol": "UIView.layoutSubviews()"},
                    {"imageIndex": 4, "imageOffset": 61104, "symbol": "CFRunLoopRunSpecific"},
                    {"imageIndex": 5, "imageOffset": 12880, "symbol": "start"},
                ],
            },
            {
                "triggered": False,
                "id": 902,
                "name": "com.apple.uikit.eventfetch-thread",
                "queue": "com.apple.uikit.eventfetch-thread",
                "frames": [
                    {"imageIndex": 4, "imageOffset": 61104, "symbol": "CFRunLoopRunSpecific"},
                    {"imageIndex": 5, "imageOffset": 12880, "symbol": "start"},
                ],
            },
            {
                "triggered": False,
                "id": 1104,
                "name": "com.apple.NSURLSession-work",
                "queue": "com.apple.NSURLSession-work",
                "frames": [
                    {"imageIndex": 6, "imageOffset": 42110, "symbol": "__NSThread__start__"},
                    {"imageIndex": 5, "imageOffset": 12880, "symbol": "start"},
                ],
            },
        ],
        "usedImages": [
            {"source": "P", "arch": "arm64", "base": 4294967296, "size": 262144,
             "uuid": "7b3c2e10-9a44-3f8b-9d21-5e0c8a1b2f34", "path": "/private/var/containers/Bundle/Application/9F2C/墨匠示例.app/InkDemo",
             "name": "InkDemo", "cfBundleIdentifier": DEMO_BUNDLE},
            {"source": "P", "arch": "arm64", "base": 4356313088, "size": 4063232,
             "uuid": "8c4d3f21-0b55-4a9c-8e32-6f1d9b2c3a45", "path": "/System/Library/Frameworks/SwiftUI.framework/SwiftUI",
             "name": "SwiftUI"},
            {"source": "P", "arch": "arm64", "base": 4360433664, "size": 2883584,
             "uuid": "9d5e4a32-1c66-4b0d-9f43-7a2e0c3d4b56", "path": "/System/Library/Frameworks/UIKitCore.framework/UIKitCore",
             "name": "UIKitCore"},
            {"source": "P", "arch": "arm64", "base": 4363317248, "size": 819200,
             "uuid": "ae6f5b43-2d77-4c1e-a054-8b3f1d4e5c67", "path": "/System/Library/Frameworks/UIKit.framework/UIKit",
             "name": "UIKit"},
            {"source": "P", "arch": "arm64", "base": 4383600000, "size": 348160,
             "uuid": "bf706c54-3e88-4d2f-b165-9c4a2e5f6d78", "path": "/usr/lib/system/libsystem_kernel.dylib",
             "name": "libsystem_kernel.dylib"},
            {"source": "P", "arch": "arm64", "base": 4301840384, "size": 65536,
             "uuid": "c0817d65-4f99-4e30-c276-0d5b3f6a7e89", "path": "/usr/lib/dyld",
             "name": "dyld"},
            {"source": "P", "arch": "arm64", "base": 4397068288, "size": 270336,
             "uuid": "d1928e76-5a0a-4f41-d387-1e6c4a7b8f9a", "path": "/usr/lib/system/libsystem_pthread.dylib",
             "name": "libsystem_pthread.dylib"},
        ],
    }
    text = json.dumps(header, ensure_ascii=False) + "\n" + json.dumps(body, ensure_ascii=False) + "\n"
    out = os.path.join(ASSETS, "sample-crash.ips")
    with open(out, "w", encoding="utf-8") as f:
        f.write(text)
    return out


def make_profile_plist_copy(profile):
    out = os.path.join(ASSETS, "sample-profile.plist")
    with open(out, "wb") as f:
        f.write(plistlib.dumps(profile, fmt=plistlib.FMT_BINARY))
    return out


def main():
    cert_der, key, cert = make_cert()
    make_p12(key, cert)
    profile_bytes, profile = make_profile(cert_der)
    make_ipa(cert_der, profile_bytes)
    make_crash()
    make_profile_plist_copy(profile)
    for name in sorted(os.listdir(ASSETS)):
        path = os.path.join(ASSETS, name)
        print("%-34s %8d" % (name, os.path.getsize(path)))


if __name__ == "__main__":
    main()
