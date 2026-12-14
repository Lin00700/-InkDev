# 墨匠 InkDev v2.1

iPhone 上的 **iOS 本机开发者实验室**：拆 IPA、查安全、析 Mach-O、对双包、验签名、读崩溃、符号化 dSYM、编辑配置、查 SQLite、管文件、看系统、测网络、调 API、安检插件与动态库、归档报告。

水墨宣纸界面，全简体中文，**零第三方依赖**，只使用 Apple 原生框架。

## 六大模块 · 12 项专业能力

| 模块 | 分段 | 能力 |
| --- | --- | --- |
| **① 透视** | 单包 / 安全扫描 / Mach-O / 双包对比 | 单包解析；IPA 深度安全扫描（敏感 API、硬编码 URL/IP、异常 Entitlements、注入与反调试痕迹，证据 + 置信度 + 上下文分级）；Mach-O 高级分析（完整 Load Commands、nlist64 导入/导出符号、节区、ARM64 指令构成、依赖树）；双包版本对比（Bundle/版本、Framework、权限、文件增删与体积、签名与 UUID）。 |
| **② 验签** | 单份验签 / 多份对比 | 描述文件与 p12 解析、证书倒计时、Bundle ID 匹配、UDID 授权检查；多份签名材料并排对比。 |
| **③ 诊断** | 崩溃解析 / AI 助手 | 批量导入 `.ips` / `.crash`、异常分类、完整线程栈、本地 dSYM 符号化（LC_SYMTAB 地址映射、UUID 校验）、中文诊断报告；AI 技术诊断助手（OpenAI 兼容接口，Key 存 Keychain）。 |
| **④ 工坊** | 配置编辑 / SQLite / 文件管理 | Plist（XML/二进制）↔ JSON ↔ XML、可视化键值编辑、Entitlements 对比、URL Scheme 校验、批量替换；SQLite 只读浏览（表/索引/分页/只读 SQL/CSV·JSON 导出）；IPA·DEB 文件管理（多容器、目录树、体积排行、SHA-256、重复检测、单文件与整包导出）。 |
| **⑤ 探针** | 系统监控 / 网络·DNS / API 实验室 | CPU（整机 + 每核 + 本进程）、内存、电池、热状态、存储、压测与历史；DNS A/AAAA/CNAME/TXT/MX/NS、IPv4/IPv6、HTTP 状态、TLS 证书链、TCP 延迟与丢包；GET/POST/PUT/DELETE、Header、JSON 体、耗时、历史回放。 |
| **⑥ 安检** | DEB 安检 / DYLIB 检测 / 报告中心 | 六维行为矩阵（系统文件修改 / 网络下载 / 开机自启 / SpringBoard / 可疑动态库 / 剪贴板与敏感数据）与置信度；独立 `.dylib` 检测（胖二进制与 arm64 / arm64e / x86_64 切片、LC_ID_DYLIB 与全部 LC_LOAD / WEAK / REEXPORT 依赖并区分越狱注入框架、Substrate / fishhook / Dobby / Frida / Logos 等 Hook 痕迹、钥匙串 / 剪贴板 / 通讯录 / 相册 / 定位 / 相机 / 麦克风与 dlopen·posix_spawn、网址·域名·硬编码 IP 外联线索、区段熵加壳判断、六项风险等级与白话解释）；报告归档与 HTML / JSON / PDF 导出。 |

## 隐私与联网边界

- **IPA / DEB / DYLIB / 证书 / 描述文件 / 崩溃日志 / SQLite / dSYM：100% 本机解析**，绝不上传原始文件或二进制。
- **默认离线**：App 启动与所有解析模块零网络请求。
- 只有三处在用户**主动点按**后才联网：AI 对话（测试 / 发送）、网络与 DNS 诊断（查询 / 测试）、API 实验室（发送）。
- API Key 存在本机钥匙串，界面只显示前后四位；p12 密码只在内存中使用。
- CI 有静态守卫：联网代码只允许出现在 `AIDiagnosis.swift`、`NetworkDiagnostics.swift`、`APILab.swift`。

## 内置示例

- 示例 IPA（含 appex / Framework / Mach-O / Entitlements / 描述文件）与 v2 对比包。
- 匹配 UUID 的示例 dSYM（可对示例崩溃做符号化）。
- 三份不同异常的 `.ips`（野指针 / SIGABRT / 看门狗）。
- `.p12` + `.mobileprovision`（密码 `inkdev`）。
- 高危 `postinst` + SpringBoard 注入的 `sample-tweak.deb`。
- 真实 Mach-O 动态库 `sample-tweak.dylib`（CydiaSubstrate 依赖 + MSHookMessageEx + 剪贴板 / 钥匙串 + 示例域名，全部无害）。
- 3 张表、带索引与中文数据的 `sample.sqlite`。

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

## 核心引擎测试（Linux Swift）

`Tests/main.swift` 覆盖 SHA-256、ZIP 读写往返、字符串与地址提取、权限审计、Mach-O 解析、双包对比、签名匹配、配置转换、报告 HTML、dSYM 符号化、文件树与重复检测、崩溃分类，共 165 项断言（含 56 项 DYLIB 检测）；`Tests/run-tests.sh` 用 Linux Swift 6.0.3 编译运行。

## 资源生成

- `Tools/make_icon.py`：1024×1024 水墨圆相 + 朱砂印章图标。
- `Tools/make_samples.py`：生成 IPA / 证书 / 描述文件 / 崩溃示例。
- `Tools/make_sample_deb.py`：手工拼 ar + tar.gz / xz / lzma 的 DEB 示例。
- `Tools/make_v2_samples.py`：生成 v2 IPA、匹配 dSYM、批量崩溃与 SQLite 示例。
- `Tools/make_sample_dylib.py`：手工拼 arm64 Mach-O 动态库（加载命令 / 符号表 / 字符串），生成 `sample-tweak.dylib`。

## 说明

- Bundle ID：`com.lin.inkdev`，App 名称：墨匠，最低 iOS 16.0，arm64，版本 2.1.0。
- 自签安装前先删除手机上的旧版本。
- 工具不建立账号、不上传统计；联网只发生在上述三处用户主动操作。
