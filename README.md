# 墨匠 InkDev

iPhone 上的开发者离线百宝箱：拆 IPA、验证书、读崩溃、转格式、测内存、查越狱插件。
水墨宣纸界面，全简体中文，**完全离线**——源码里没有任何 `URLSession` / 网络请求，也不引入第三方库，只用 Apple 原生框架。

## 六个模块

| 模块 | 能力 |
| --- | --- |
| **① IPA 与 Mach-O 透视镜** | 纯 Swift 解析 ZIP 中央目录并按需解压；读取 `Info.plist`（二进制 / XML）、`PlugIns/*.appex`；解析 Mach-O 64 头：架构、`LC_LOAD_DYLIB`、`LC_BUILD_VERSION`、`LC_ENCRYPTION_INFO_64`（cryptid）、`LC_CODE_SIGNATURE` 内嵌 Entitlements 原文；体积排行。 |
| **② 证书与描述文件核验台** | `.mobileprovision` 提取内嵌 XML（Team、证书、到期倒计时、UDID 搜索）；`.p12` 用 `SecPKCS12Import` 离线验密，读 SHA-1 / SHA-256 与到期；自动比对两者证书指纹。 |
| **③ 崩溃离线诊断** | 解析新版 JSON 分段 `.ips` 与传统 `.crash`，提取进程、系统、异常类型/原因、崩溃线程调用栈、加载镜像，并给出中文排错方向。 |
| **④ 格式工坊 & 真机实验室** | 二进制 plist / XML / JSON 互转导出；JWT 本地拆解；Base64 / URL / Hex / SHA-256 / UUID；URL Scheme 拉起测试与历史；字体导入渲染与 PostScript 名；SF Symbols 搜索复制；屏幕像素/比例/安全区；CoreHaptics 震动波形实测。 |
| **⑤ Jetsam 内存 & 性能探针** | `os_proc_available_memory()` 与 `mach_task_basic_info` 实时读数；阶梯式内存压测与一键释放；CPU / 沙盒磁盘基准；`utsname` 精确机型、热状态、运行时长、可用存储。 |
| **⑥ 插件安检（.deb）** | 纯 Swift 拆 `ar` + `tar`（gz 自带 DEFLATE、xz 走系统 LZMA、旧式 lzma 手写解码）；读 `control` 判 Rootful / Rootless / Roothide；逐行扫 `preinst/postinst/prerm/postrm` 的高危命令；解析 `Filter plist` 的注入对象（SpringBoard、UIKit、银行与社交 App）；复用 Mach-O 解析器查钥匙串 / 剪贴板 / 起进程 / 硬编码 IP；列出 LaunchDaemons、`/usr/bin`、`/System` 等敏感落点，给出红 / 黄 / 绿评级与中文解释。 |

## 会教人的设计

- 每个模块顶部有 **3 步操作指引**（去哪里找 `.ips`、`.p12`、`.ipa`）。
- 每个模块内置 **加载示例样本**：一份真实结构的示例 IPA（含 appex、Framework、Mach-O、Entitlements、描述文件）、一对真实匹配的 `.p12` + `.mobileprovision`（密码 `inkdev`）、一份 `EXC_BAD_ACCESS` 的 `.ips`、一个带高危 `postinst` 与 SpringBoard 注入的 `sample-tweak.deb`。
- 出现 `cryptid`、`get-task-allow`、`LC_LOAD_DYLIB`、`Jetsam`、`0x8badf00d`、`SafeArea`、`Rootful / Rootless`、`Filter plist`、`postinst` 等术语时，旁边都有可点开的 **白话卡**：这是什么 / 有什么用 / 自签或开发要注意什么。

## 构建

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project InkDev.xcodeproj -scheme InkDev \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

CI：`.github/workflows/build.yml`（`runs-on: macos-15-intel`），出 `InkDev-unsigned.ipa` 并发 Release。

## 生成资源

- `Tools/make_icon.py`：1024×1024 水墨圆相 + 朱砂印章图标。
- `Tools/make_samples.py`：用标准库与 `openssl` 生成内置示例（不需要联网）。
- `Tools/make_sample_deb.py`：手工拼 ar + tar.gz / tar.xz / tar.lzma，生成示例 `sample-tweak.deb` 与测试用 fixture（含一份干净包）。

## 说明

- Bundle ID：`com.lin.inkdev`，App 名称：墨匠，最低 iOS 16.0，arm64。
- 自签安装前先删除手机上的旧版本。
- 本工具不联网、不上传，证书密码只在内存中使用，不保存。
