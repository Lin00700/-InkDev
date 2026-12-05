#!/usr/bin/env python3
"""给示例 IPA 主程序追加一段可打印字符串，让安全扫描 / 双包对比有真实证据可展示。

只是往合成示例的 Mach-O 末尾追加常量区，不改头、不改 UUID、不改签名段。
"""
import os
import zipfile

BASE = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "InkDev", "Resources", "SampleAssets"))

EVIDENCE = (
    b"\x00InkDemoSecuritySample\x00"
    b"_UIPasteboard\x00generalPasteboard\x00"
    b"SecItemAdd\x00SecItemCopyMatching\x00kSecClassGenericPassword\x00"
    b"AVCaptureDevice\x00CLLocationManager\x00requestAlwaysAuthorization\x00"
    b"CNContactStore\x00PHPhotoLibrary\x00"
    b"https://api.inkdemo.example/v1/report\x00"
    b"https://cdn.inkdemo.example/assets\x00"
    b"http://10.20.30.40:8080/collect\x00"
    b"CydiaSubstrate\x00MSHookFunction\x00PT_DENY_ATTACH\x00"
    b"_LSApplicationWorkspace\x00SBSLaunchApplicationWithIdentifier\x00"
    b"system(\x00/var/mobile/Library/Preferences\x00"
    b"com.inkdemo.analytics\x00"
)


def enrich_ipa(path):
    tmp = path + ".tmp"
    with zipfile.ZipFile(path) as zin, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for info in zin.infolist():
            data = zin.read(info.filename)
            if info.filename.endswith("/InkDemo") and EVIDENCE not in data:
                data = data + EVIDENCE
            zout.writestr(info, data)
    os.replace(tmp, path)
    print("enriched", os.path.basename(path), os.path.getsize(path))


if __name__ == "__main__":
    enrich_ipa(os.path.join(BASE, "sample-app.ipa"))
