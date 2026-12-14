#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成墨匠内置示例：sample-tweak.dylib

一个**合法但无害**的 arm64 Mach-O 动态库，只用于演示「DYLIB 检测」的解析能力：
它的加载命令、符号表、字符串都是真实结构，内容是刻意放的越狱插件典型特征
（CydiaSubstrate 依赖、MSHookMessageEx、剪贴板、钥匙串、示例域名），
代码段只是一段可解析的占位指令，不会执行任何动作，也没有真实服务器。

用法：python3 Tools/make_sample_dylib.py [输出路径]
"""

import os
import struct
import sys

PAGE = 0x4000

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
MH_DYLIB = 6
MH_TWOLEVEL = 0x80
MH_NOUNDEFS = 0x01
MH_DYLDLINK = 0x04
MH_PIE = 0x200000


def align(value, boundary=PAGE):
    return (value + boundary - 1) // boundary * boundary


def cstr16(name: str) -> bytes:
    raw = name.encode("utf-8")[:16]
    return raw + b"\0" * (16 - len(raw))


def lc_dylib(cmd: int, path: str, current=(1, 0, 0), compat=(1, 0, 0)) -> bytes:
    raw = path.encode("utf-8") + b"\0"
    header_size = 24
    cmdsize = align(header_size + len(raw), 8)
    payload = raw + b"\0" * (cmdsize - header_size - len(raw))
    return (struct.pack("<IIIIII", cmd, cmdsize, header_size, 2,
                        (current[0] << 16) | (current[1] << 8) | current[2],
                        (compat[0] << 16) | (compat[1] << 8) | compat[2]) + payload)


def lc_string(cmd: int, value: str) -> bytes:
    raw = value.encode("utf-8") + b"\0"
    header_size = 12
    cmdsize = align(header_size + len(raw), 8)
    payload = raw + b"\0" * (cmdsize - header_size - len(raw))
    return struct.pack("<III", cmd, cmdsize, header_size) + payload


def lc_segment64(segname: str, vmaddr: int, vmsize: int, fileoff: int,
                 filesize: int, sections, initprot=5, maxprot=5) -> bytes:
    nsects = len(sections)
    cmdsize = 72 + 80 * nsects
    body = cstr16(segname)
    body += struct.pack("<QQQQ", vmaddr, vmsize, fileoff, filesize)
    body += struct.pack("<IIII", maxprot, initprot, nsects, 0)
    for sect in sections:
        body += cstr16(sect["name"])
        body += cstr16(segname)
        body += struct.pack("<QQIIIIIIII",
                            sect["addr"], sect["size"], sect["offset"],
                            sect.get("align", 4), 0, 0, sect.get("flags", 0), 0, 0, 0)
    return struct.pack("<II", 0x19, cmdsize) + body


def placeholder_code(size: int) -> bytes:
    """一段可解析的 arm64 占位指令：只做 mov / add / ret，熵值很低。"""
    words = []
    # movz x0, #0x1 ; movz x1,#0x2 ; add x0,x0,x1 ; str x0,[sp,#-16]! ; ldr x0,[sp],#16 ; ret
    templates = [
        0xD2800020, 0xD2800041, 0x8B010000, 0xF81F0FE0, 0xF84107E0,
        0xD65F03C0, 0x91000400, 0xD1000400, 0xAA0103E0, 0xEB01001F,
    ]
    while len(words) * 4 < size:
        for word in templates:
            if len(words) * 4 >= size:
                break
            words.append(word)
    return b"".join(struct.pack("<I", w) for w in words[: size // 4])


SYMBOLS_UNDEFINED = [
    "_MSHookMessageEx",
    "_MSHookFunction",
    "_objc_msgSend",
    "_method_exchangeImplementations",
    "_SecItemCopyMatching",
    "_UIPasteboard",
    "_CNContactStore",
    "_CLLocationManager",
    "_AVCaptureDevice",
    "_dlopen",
    "_dlsym",
    "_posix_spawn",
    "_NSLog",
]

SYMBOLS_DEFINED = [
    "_logos_method$SampleTweak$UIWindow$init",
    "_logos_method$SampleTweak$UILabel$setText",
]

STRINGS = [
    b"https://api.example-tweak.com/v1/config",
    b"https://cdn.example-tweak.com/report",
    b"tracker.example.net",
    b"UIPasteboard",
    b"SecItemCopyMatching",
    b"MSHookMessageEx",
    b"MSHookFunction",
    b"jailbreak",
    b"dlopen",
    b"dlsym",
    b"%hook UIView",
    b"com.apple.springboard",
    b"com.apple.mobilesafari",
    b"com.example.demoapp",
    b"SampleTweak",
    b"\xe8\xaf\xbb\xe5\x8f\x96\xe5\x89\xaa\xe8\xb4\xb4\xe6\x9d\xbf\xe5\x86\x85\xe5\xae\xb9",  # 读取剪贴板内容
    b"written by InkDev sample generator",
]


def build() -> bytes:
    text_off = 1024
    for _ in range(8):
        data, used = build_once(text_off)
        if used == text_off:
            return data
        text_off = used
    raise SystemExit("加载命令长度没有收敛")


def build_once(text_off: int):
    text_size = 4096
    code = placeholder_code(text_size)

    # __cstring：所有字符串拼接，每条以 \0 结尾
    cstring = b""
    for item in STRINGS:
        cstring += item + b"\0"
    cstring = cstring.ljust(align(len(cstring), 16), b"\0")

    # 符号表：先定字符串表，再算 n_strx
    strtab = b"\0"
    entries = []
    for name in SYMBOLS_UNDEFINED:
        strx = len(strtab)
        strtab += name.encode("utf-8") + b"\0"
        entries.append((strx, 0x01, 0, 0, 0))  # N_UNDF | N_EXT
    for name in SYMBOLS_DEFINED:
        strx = len(strtab)
        strtab += name.encode("utf-8") + b"\0"
        entries.append((strx, 0x0F, 1, 0, 0x100000800))  # N_SECT | N_EXT
    strtab = strtab.ljust(align(len(strtab), 8), b"\0")

    nsyms = len(entries)
    symtab_size = nsyms * 16

    # 第一轮：先按占位大小算出各段偏移，再回填
    cstring_off = text_off + text_size
    data_off = PAGE
    linkedit_off = PAGE * 2
    symoff = linkedit_off
    stroff = symoff + symtab_size
    file_end = stroff + len(strtab)

    text_vmsize = data_off
    data_vmsize = 0x100
    linkedit_vmsize = file_end - linkedit_off

    uuid_bytes = bytes([
        0x1A, 0x2B, 0x3C, 0x4D, 0x5E, 0x6F, 0x70, 0x81,
        0x92, 0xA3, 0xB4, 0xC5, 0xD6, 0xE7, 0xF8, 0x09,
    ])

    commands = []
    # __TEXT
    commands.append(lc_segment64("__TEXT", 0, text_vmsize, 0, cstring_off + len(cstring), [
        {"name": "__text", "addr": text_off, "size": text_size, "offset": text_off,
         "flags": 0x80000400},
        {"name": "__cstring", "addr": cstring_off, "size": len(cstring), "offset": cstring_off,
         "flags": 0x00000002},
    ], initprot=5, maxprot=5))
    # __DATA
    commands.append(lc_segment64("__DATA", text_vmsize, data_vmsize, data_off, data_vmsize, [
        {"name": "__data", "addr": text_vmsize, "size": data_vmsize, "offset": data_off},
    ], initprot=3, maxprot=3))
    # __LINKEDIT
    commands.append(lc_segment64("__LINKEDIT", text_vmsize + data_vmsize, linkedit_vmsize,
                                 linkedit_off, linkedit_vmsize, [], initprot=1, maxprot=1))

    # 自身 ID 与依赖
    commands.append(lc_dylib(0xD, "@rpath/sample-tweak.dylib", (1, 0, 0), (1, 0, 0)))
    commands.append(lc_dylib(0xC, "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate", (0, 9, 99), (0, 9, 0)))
    commands.append(lc_dylib(0xC, "/usr/lib/libobjc.A.dylib", (228, 0, 0), (1, 0, 0)))
    commands.append(lc_dylib(0xC, "/System/Library/Frameworks/UIKit.framework/UIKit"))
    commands.append(lc_dylib(0xC, "/System/Library/Frameworks/Foundation.framework/Foundation"))
    commands.append(lc_dylib(0xC, "/System/Library/Frameworks/CoreLocation.framework/CoreLocation"))
    commands.append(lc_dylib(0x80000018, "/usr/lib/libSystem.B.dylib"))     # 弱加载
    commands.append(lc_dylib(0x8000001F, "/usr/lib/libz.dylib"))           # 重导出
    commands.append(lc_string(0x8000001C, "@loader_path/../Frameworks"))   # LC_RPATH
    # LC_BUILD_VERSION：iOS 15.0 / SDK 17.0
    commands.append(struct.pack("<IIIIII", 0x32, 24, 2, 0x000F0000, 0x00110000, 0))
    commands.append(struct.pack("<II", 0x1B, 24) + uuid_bytes)
    commands.append(struct.pack("<IIIIII", 0x2, 24, symoff, nsyms, stroff, len(strtab)))

    cmds_blob = b"".join(commands)
    sizeofcmds = len(cmds_blob)
    ncmds = len(commands)

    # 偏移可能因为命令变长而移动：重新计算一次并校验
    real_text_off = align(32 + sizeofcmds, 16)

    header = struct.pack("<IIIIIIII",
                         MH_MAGIC_64, CPU_TYPE_ARM64, 0, MH_DYLIB,
                         ncmds, sizeofcmds,
                         MH_NOUNDEFS | MH_DYLDLINK | MH_TWOLEVEL | MH_PIE, 0)

    out = bytearray()
    out += header
    out += cmds_blob
    out = out.ljust(text_off, b"\0")
    out += code
    out += cstring
    out = out.ljust(data_off, b"\0")
    out += b"SampleTweak\0" + b"\0" * (data_vmsize - 12)
    out = out.ljust(linkedit_off, b"\0")

    symtab = b""
    for (strx, ntype, nsect, ndesc, nvalue) in entries:
        symtab += struct.pack("<IBBHQ", strx, ntype, nsect, ndesc, nvalue)
    out += symtab
    out += strtab
    return bytes(out), real_text_off


def main():
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "InkDev", "Resources", "SampleAssets", "sample-tweak.dylib")
    data = build()
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "wb") as handle:
        handle.write(data)
    print("写入 %s（%d 字节）" % (target, len(data)))
    print("arm64 Mach-O DYLIB · 依赖 CydiaSubstrate · 符号 %d 个 · 字符串 %d 条" %
          (len(SYMBOLS_UNDEFINED) + len(SYMBOLS_DEFINED), len(STRINGS)))


if __name__ == "__main__":
    main()
