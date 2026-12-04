import Foundation

/// 一条术语白话卡：这是什么 / 有什么用 / 自签或开发要注意什么
struct Term: Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
    let plain: String
    let usage: String
    let note: String
    let aliases: [String]

    init(_ id: String,
         _ title: String,
         _ category: String,
         _ plain: String,
         _ usage: String,
         _ note: String,
         aliases: [String] = []) {
        self.id = id
        self.title = title
        self.category = category
        self.plain = plain
        self.usage = usage
        self.note = note
        self.aliases = aliases
    }
}

/// 全 App 共用的术语库。查找时忽略大小写，并支持别名。
enum TermLibrary {

    static let all: [Term] = [
        // MARK: 签名与权限
        Term("entitlements", "Entitlements（权限声明）", "签名",
             "一串写在签名里的「权限清单」，像一张列明这个 App 被允许做什么的通行证：能不能后台跑、能不能用 VPN、能不能读写共享文件夹，都靠它。",
             "系统在安装和启动时读它。它被签名保护，改了它签名就失效。App 内的权限（如推送、App Group）必须与描述文件里的一致，否则装不上或运行时被系统拒绝。",
             "自签时最容易踩的坑：描述文件里没有的权限，即使 info 里写了也用不了；全能签里「启用权限」和你证书的 App ID 必须对得上。"),
        Term("get-task-allow", "get-task-allow（可调试）", "权限",
             "一个布尔开关，意思是「允许调试器附加到这个 App 上」。",
             "Xcode 用开发证书打的包是 true；App Store 和 TestFlight 的发布包是 false。",
             "自签包一般需要 true 才能被调试器/Xcode 查看，但很多签名工具会把它改成 false 发布。装完闪退时先看这一项和证书是否匹配。",
             aliases: ["get-task-allow"]),
        Term("application-identifier", "application-identifier（应用标识）", "权限",
             "由「团队 ID + Bundle ID」拼成的唯一身份，例如 ABCDE12345.com.lin.inkdev。",
             "系统靠它把 App、钥匙串、App Group、推送绑定在一起。",
             "自签时它必须和描述文件里的 App ID 完全一致，否则签名工具报「不匹配」。"),
        Term("team-identifier", "TeamIdentifier（团队 ID）", "签名",
             "苹果分配给开发者账号的 10 位编号（ABCDE12345）。",
             "用来区分「谁的证书」。企业签、个人签、共享证书的 Team ID 都不一样。",
             "下载别人的描述文件时，Team ID 要和证书一致；换证书重签，Team ID 会变。"),
        Term("networkextension", "networkextension（网络扩展）", "权限",
             "允许 App 创建系统级 VPN / 内容过滤扩展的权限。",
             "只有带这个权限的描述文件 + 证书，才能让「设置 → VPN」里出现你的 App。",
             "自签要在证书的 App ID 里勾上 Network Extensions，且主 App 与扩展两个 Bundle ID 都要有。否则开启 VPN 会立刻断开。",
             aliases: ["com.apple.developer.networking.networkextension"]),
        Term("increased-memory-limit", "increased-memory-limit（提高内存上限）", "权限",
             "让 App 能申请超过系统默认上限的内存（旧机型约 2GB，开启后接近 3GB）。",
             "对图片处理、视频、模拟器类 App 有用。",
             "需要带该权限的描述文件，自签证书不一定支持；开了也不等于无限，系统仍会 Jetsam 杀后台。",
             aliases: ["com.apple.developer.kernel.increased-memory-limit"]),
        Term("extended-virtual-addressing", "extended-virtual-addressing（扩大虚拟地址）", "权限",
             "允许 App 使用超过 4GB 的虚拟地址空间（64 位设备默认受限）。",
             "给大型 JIT、模拟器、数据库类 App 用。",
             "与 increased-memory-limit 常一起出现，同样依赖描述文件支持。",
             aliases: ["com.apple.developer.kernel.extended-virtual-addressing"]),
        Term("app-groups", "App Groups（共享容器）", "权限",
             "几个 App / 扩展共享的文件夹和钥匙串区域。",
             "输入法主 App 和键盘扩展靠它传词库、设置；插件和主程序靠它传数据。",
             "重签时主 App 与每个扩展都要勾同一个 group ID，否则扩展读不到数据（输入法会变空白）。",
             aliases: ["com.apple.security.application-groups"]),
        Term("aps-environment", "aps-environment（推送环境）", "权限",
             "标明推送用开发环境（development）还是生产环境（production）。",
             "决定 APNs token 发到哪个服务器。",
             "自签包通常没推送；能看到这个键说明签名里带了推送权限，但仍需服务器证书匹配。"),
        Term("keychain-access-groups", "keychain-access-groups（钥匙串分组）", "权限",
             "限定 App 能访问哪几个钥匙串分组。",
             "让同一团队的多款 App 共享登录状态 / 密钥。",
             "重签后分组会变成新证书的前缀，旧的登录态就失效了，需要重新登录。"),
        Term("data-protection", "default-data-protection（数据保护级别）", "权限",
             "规定文件加密的时机：完全保护（锁屏即加密）或仅首次解锁后。",
             "安全类 App 会要求 NSFileProtectionComplete。",
             "自签一般不用改；做后台任务时选错级别会导致锁屏后读不到文件。",
             aliases: ["com.apple.developer.default-data-protection"]),

        // MARK: Mach-O
        Term("macho", "Mach-O（可执行文件格式）", "Mach-O",
             "iOS/macOS 上可执行文件和动态库的「集装箱格式」，开头是魔数，后面一格格装着头信息、代码段、链接信息、签名。",
             "App 的主二进制、嵌入式框架、.dylib、插件都是 Mach-O。看懂它就能判断架构、依赖、加密状态。",
             "解包 IPA 时重点看：是否 arm64、cryptid 是否 0（未加密）、依赖了哪些系统库。"),
        Term("arm64", "arm64（64 位 ARM 架构）", "Mach-O",
             "iPhone 5s 以后所有真机使用的 CPU 指令集架构。",
             "App Store 要求至少包含 arm64。模拟器用的是 x86_64 / arm64-simulator，不能装到真机。",
             "自签前先确认主二进制包含 arm64，只有 x86_64 的包在手机上装不了。"),
        Term("fat-binary", "Fat / Universal（胖二进制）", "Mach-O",
             "一个文件里打包了多种架构（例如 arm64 + x86_64），像夹心饼干。",
             "老式通用包、部分模拟器包会这样；每个架构都有自己的 Mach-O 头。",
             "看到 Fat 头不用慌，本工具会自动列出每个架构并解析第一个 arm64。"),
        Term("lc-load-dylib", "LC_LOAD_DYLIB（依赖动态库）", "Mach-O",
             "一条加载命令，告诉系统「启动前必须先加载这个动态库」。",
             "比如 @rpath/MyKit.framework/MyKit、/usr/lib/libz.dylib。",
             "第三方 SDK 会大量出现。自签越狱插件时缺库会启动即崩（dyld: Library not loaded）。",
             aliases: ["LC_LOAD_DYLIB", "LC_LOAD_WEAK_DYLIB", "LC_REEXPORT_DYLIB"]),
        Term("lc-build-version", "LC_BUILD_VERSION（最低系统版本）", "Mach-O",
             "记录编译时使用的 SDK 版本和最低支持的 iOS 版本（minos）。",
             "系统靠它决定旧手机能不能装、能不能跑。",
             "与 Info.plist 的 MinimumOSVersion 一起看；minos 高于你的手机系统就会装不上。",
             aliases: ["LC_BUILD_VERSION", "LC_VERSION_MIN_IPHONEOS"]),
        Term("cryptid", "cryptid（加密标志）", "Mach-O",
             "LC_ENCRYPTION_INFO_64 里的一个数字：1 表示二进制被 FairPlay 加密，0 表示未加密。",
             "从 App Store 下载的 App 是加密的（1），越狱机 dump 出来的是 0。",
             "自签/重签只处理签名，不负责解密。cryptid = 1 的包重签后依然无法运行，需要先脱壳。",
             aliases: ["LC_ENCRYPTION_INFO_64", "LC_ENCRYPTION_INFO"]),
        Term("lc-code-signature", "LC_CODE_SIGNATURE（代码签名位置）", "Mach-O",
             "指向文件尾部 __LINKEDIT 段里签名数据的偏移和大小。",
             "签名数据是一棵 SuperBlob，里面藏着证书、权限（entitlements）和哈希。",
             "重签就是替换这块数据。它损坏时表现为「Invalid signature」或安装失败。",
             aliases: ["LC_CODE_SIGNATURE"]),
        Term("codesign", "代码签名（Code Signing）", "签名",
             "苹果用密码学给 App 盖的章：证明这个包是谁做的、有没有被改过、被授予了哪些权限。",
             "没有有效签名的 App 无法在未越狱手机上运行；自签就是用你自己的证书重新盖章。",
             "自签证书只有 7 天（免费账号）或 1 年（付费账号），过期后 App 打不开，需要重签。"),
        Term("embedded-provision", "embedded.mobileprovision", "签名",
             "被打进 .app 包里的描述文件副本，和签名一起使用。",
             "系统启动 App 时会核对它：设备 UDID 在不在列表里、证书是否匹配、有没有过期。",
             "换签名工具重签时它会被替换；如果包内缺失或过期，装上也打不开。"),

        // MARK: 描述文件与证书
        Term("mobileprovision", "mobileprovision（描述文件）", "证书",
             "苹果签发的「授权书」：允许哪些设备、用哪张证书、运行哪个 App ID、开放哪些权限、什么时候过期。",
             "它由 CMS（PKCS#7）包裹一段 XML plist，所以直接打开像乱码，本工具会自动剥壳。",
             "自签前必查：有效期、UDID、证书是否匹配。三样缺一，全能签就会报错。"),
        Term("p12", "p12 / PKCS#12（证书包）", "证书",
             "把「私钥 + 证书 + 中间证书」装进一个文件，并用密码加密，常见后缀 .p12 或 .pfx。",
             "签名时必须有私钥，所以 p12 是签名的核心材料，比描述文件更要保密。",
             "导入时要输密码；输错只报「密码错误」。分享给别人等于把签名权交出去。"),
        Term("udid", "UDID（设备唯一编号）", "证书",
             "每台 iPhone/iPad 出厂唯一的 40 位（新机型 24 位）编号。",
             "开发/ Ad Hoc 描述文件里列出允许安装的设备 UDID。",
             "自签证书一般会把你的 UDID 加进描述文件；换手机后旧描述文件就不适用了。"),
        Term("certificate-expiry", "证书有效期", "证书",
             "证书上写明「从某日到某日有效」。苹果开发证书默认 1 年，免费账号 7 天。",
             "过期后签名失效，App 一打开就闪退。",
             "本工具会算倒计时；到期前重签即可，不需要重新下载 App。"),
        Term("developer-certificates", "DeveloperCertificates（开发者证书列表）", "证书",
             "描述文件里内嵌的一张或多张 DER 格式证书，签名时用哪张由它决定。",
             "比对 p12 里的证书指纹就能判断「这套证书和描述文件配不配对」。",
             "指纹不一致是最常见的自签失败原因：拿了别人的描述文件配自己的证书。"),
        Term("provisions-all-devices", "ProvisionsAllDevices（企业签）", "证书",
             "描述文件里的一个开关，true 表示不限制设备（企业证书）。",
             "企业签可以给任意手机安装，但苹果严查，容易掉签。",
             "自签时看到 true 说明这是企业描述文件；个人证书不会有这一项。"),

        // MARK: 崩溃
        Term("ips", "IPS（崩溃报告格式）", "崩溃",
             "iOS 15 之后「设置 → 隐私与安全性 → 分析与改进 → 分析数据」里保存的崩溃日志，后缀 .ips。",
             "文件由两段 JSON 组成：第一段是简要信息（App 名、系统、时间），第二段是完整的异常、线程和镜像。",
             "导出后可以直接用本工具打开；它比旧 .crash 文本更结构化，但字段是英文缩写。", 
             aliases: [".ips"]),
        Term("crash-log", "Crash / .crash（旧式崩溃日志）", "崩溃",
             "iOS 14 及更早、或 Xcode 从设备导出的纯文本崩溃报告。",
             "包含 Exception Type、Crashed Thread、线程调用栈和 Binary Images。",
             "文本格式随系统版本略有差异，本工具按关键字逐段解析。", 
             aliases: [".crash"]),
        Term("exc-bad-access", "EXC_BAD_ACCESS", "崩溃",
             "App 访问了一块「不属于自己、或不存在的内存」，最常见的是对象已经释放还被使用（野指针）。",
             "典型场景：闭包捕获了已销毁的对象、多线程同时改同一个数组、weak 引用读成空还强行解包。",
             "看崩溃线程最上面一帧的符号名，八成是代码逻辑问题；开启 Zombie Objects 能定位被过度释放的对象。",
             aliases: ["EXC_BAD_ACCESS"]),
        Term("kern-invalid-address", "KERN_INVALID_ADDRESS", "崩溃",
             "EXC_BAD_ACCESS 的具体子类型：访问的地址无效（例如 0x0，空指针）。",
             "常和「地址 0x0000000000000000」一起出现。",
             "如果地址是很小的数（0x8、0x10），基本是往空对象里取属性；地址很大则可能是野指针。",
             aliases: ["KERN_INVALID_ADDRESS"]),
        Term("sigsegv", "SIGSEGV / SIGBUS", "崩溃",
             "操作系统发给 App 的两个致命信号：SIGSEGV 是非法内存访问，SIGBUS 是地址对齐或硬件错误。",
             "Swift 里的数组越界、强制解包 nil、C 指针误用都会触发。",
             "重点看 faulting thread 的第 0 帧和第 1 帧，那里就是出错代码。",
             aliases: ["SIGSEGV", "SIGBUS"]),
        Term("0x8badf00d", "0x8badf00d（启动超时）", "崩溃",
             "读作「ate bad food」，是 iOS 看门狗（Watchdog）杀进程时留下的暗号。",
             "主线程在限定时间内没完成启动、或长时间卡住不响应，就会被系统强杀。",
             "常见原因：启动时同步读大文件 / 等网络 / 大量计算。把耗时工作挪到后台队列，界面先出来。",
             aliases: ["0x8badf00d"]),
        Term("0xc00010ff", "0xc00010ff（过热）", "崩溃",
             "设备过热保护杀进程的代码。",
             "高温下系统会降低性能，极端时直接杀掉耗电大的 App。",
             "不是代码 bug；让设备降温、避免边充电边跑重负载即可。",
             aliases: ["0xc00010ff"]),
        Term("0xdead10cc", "0xdead10cc（后台被挂起）", "崩溃",
             "App 在后台时仍持有系统资源（如数据库锁、文件协调器），被系统强制终止。",
             "常见于后台下载、CoreData 写入、SQLite 长事务。",
             "在进入后台时结束文件访问、释放锁，或用 beginBackgroundTask 正确申请后台时间。",
             aliases: ["0xdead10cc"]),
        Term("jetsam", "Jetsam（内存回收）", "崩溃",
             "iOS 的内存管理员：系统内存紧张时，按优先级杀掉后台 App，报告里写作「Jetsam / memorystatus」。",
             "被杀时通常没有普通崩溃栈，只有 termination reason：0x8badf00d 之外常见的还有 0xc00010ff、1。",
             "优化内存峰值（大图降采样、及时释放缓存），或用本工具的内存探针测出真实天花板。",
             aliases: ["Jetsam", "memorystatus"]),
        Term("watchdog", "Watchdog（看门狗）", "崩溃",
             "系统内置的监督者，负责发现「卡死」的 App 并强杀。",
             "启动超时、主线程阻塞、后台任务超时都会触发。",
             "崩溃日志里出现 0x8badf00d 就是它干的；用 Instruments 的 Time Profiler 找主线程卡点。"),
        Term("dyld", "dyld（动态链接器）", "崩溃",
             "系统在 App 启动前运行的「装载器」，负责把依赖的动态库都加载进来。",
             "库缺失、架构不匹配、签名不合法时，App 在 main 之前就崩了。",
             "报错形如 dyld: Library not loaded: @rpath/XXX；自签时嵌入框架的签名要一起重签。",
             aliases: ["dyld"]),
        Term("dsym", "dSYM（符号文件）", "崩溃",
             "编译时生成的调试符号文件，能把崩溃地址翻译成「文件名 + 行号」。",
             "线上崩溃统计必须上传对应版本的 dSYM 才能还原调用栈。",
             "自己开发的 App 可在 Xcode Organizer 里找到；没有 dSYM 时只能看到地址和系统库符号。",
             aliases: ["dSYM"]),
        Term("uuid", "UUID（镜像唯一标识）", "崩溃",
             "每次编译生成的二进制唯一编号，崩溃日志的每个镜像都带一个。",
             "用来确认「这份崩溃到底是不是这个版本的包」。",
             "日志里的 UUID 要和 dSYM 的 UUID 一致，否则符号化对不上。"),

        // MARK: 格式与工具
        Term("bplist", "bplist（二进制 plist）", "格式",
             "苹果的二进制属性列表格式，开头是 bplist00，把字典、数组、字符串、数字紧凑地存起来。",
             "iOS App 的 Info.plist 通常是二进制，体积小、读取快。",
             "文本编辑器打开是乱码；用本工具可转成可读的 XML 或 JSON 再编辑。"),
        Term("xml-plist", "XML Plist", "格式",
             "用 XML 写成的属性列表，标签是 <dict> <key> <string> 等。",
             "描述文件内部、Xcode 工程文件、部分配置都是这种格式。",
             "可读性好但体积大；改完注意不要破坏 XML 结构。"),
        Term("jwt", "JWT（JSON Web Token）", "格式",
             "由三段 Base64URL 用点连起来的令牌：头.载荷.签名。",
             "登录、接口鉴权常用；载荷里是明文 JSON（只是编码，不是加密）。",
             "本工具纯本地拆解；签名验证需要密钥，离线只做格式检查。"),
        Term("base64url", "Base64URL", "格式",
             "把 + / 换成 - _、去掉 = 补位的 Base64，方便放进 URL 和文件名。",
             "JWT、URL Scheme 参数常见。",
             "解码前要先把 - _ 还原成 + / 并补齐 =，否则会解不出来。"),
        Term("sha256", "SHA-256（哈希指纹）", "格式",
             "把任意数据压成 32 字节固定长度的「指纹」，改一个字节指纹就完全不同。",
             "证书指纹、文件校验、签名都用它。",
             "指纹只能比对，不能还原原文；证书比对要确保比的是同一段 DER 数据。"),
        Term("url-scheme", "URL Scheme（应用跳转）", "真机",
             "App 注册的「网址前缀」，例如 weixin://、shortcuts://，点了就能唤起对应 App。",
             "用于分享、支付回调、快捷指令联动。",
             "iOS 会先问系统有没有 App 注册它；本工具可离线测试已安装 App 是否响应。"),
        Term("postscript-name", "PostScript 名（字体名）", "真机",
             "字体文件内部真正的名字，代码里引用字体要用它，而不是文件名。",
             "例如 PingFangSC-Regular、SourceHanSerifSC-Bold。",
             "导入字体后先看这个名，再用 UIFont(name:size:) 或 SwiftUI .custom(名字) 渲染。"),
        Term("sf-symbols", "SF Symbols（系统图标）", "真机",
             "苹果提供的几千个矢量图标，随系统版本增加。",
             "用 Image(systemName: \"名字\") 直接调用，自动适配粗细与配色。",
             "不是所有名字在 iOS 16 都有；用到新图标时要判断系统版本或用 availability 兜底。"),
        Term("safe-area", "Safe Area（安全区）", "真机",
             "屏幕上不被刘海、灵动岛、圆角、Home 指示条遮挡的可用区域。",
             "布局要以它为边界，否则内容会被遮住或点不到。",
             "本工具会读出上下左右精确的边距数值，方便你在代码里对齐。"),
        Term("point-scale", "Point 与 Scale（点与倍率）", "真机",
             "代码里的坐标单位是 point，屏幕上实际像素 = point × scale（2x 或 3x）。",
             "iPhone 15 Pro 是 393×852 pt、3x，实际像素 1179×2556。",
             "做像素级对比图、截图测量时会用到；设计稿一般按 pt 标注。"),
        Term("haptics", "CoreHaptics / Taptic（震动）", "真机",
             "iPhone 的线性马达可以按强度和「锐度」播放细腻震动，不只是「嗡」一下。",
             "成功/失败提示、游戏打击感、滚轮刻度都用它。",
             "CoreHaptics 仅 iPhone 支持，iPad 上没有马达；模拟器也不会震。"),

        // MARK: 越狱插件与 .deb
        Term("deb-format", ".deb（Debian 安装包）", "越狱插件",
             "iOS 越狱插件最常见的安装包格式：外面是一个 ar 归档，里面装着 debian-binary（格式声明）、control.tar（元数据与安装脚本）和 data.tar（真正要装的文件）。",
             "Sileo / Zebra 下载的插件都是这个格式；用 Filza 也能直接看到 .deb 文件。tar 部分可能再用 gz / xz / lzma 压一层。",
             "把它解到电脑上会用 ar x 和 tar xf；本工具在手机上直接拆，不需要越狱，也不会安装它。"),
        Term("rootful", "Rootful（根文件系统越狱）", "越狱插件",
             "老式越狱方式：越狱后系统根目录 / 是可写的，插件文件直接装进 /Library、/usr 等真实系统路径。",
             "checkra1n、unc0ver、Taurine 等属于这一类，插件的 Architecture 通常写 iphoneos-arm。",
             "Rootful 的插件装到 rootless 越狱上会写错位置或直接失败；装之前先看包里的路径。"),
        Term("rootless", "Rootless（/var/jb 越狱）", "越狱插件",
             "新式越狱方式：系统分区仍然只读，越狱会在 /var/jb 造一个「影子根目录」，插件都装在里面。",
             "Dopamine、palera1n rootless 属于这一类，插件的 Architecture 通常写 iphoneos-arm64，路径以 /var/jb/ 开头。",
             "rootless 包不能装到 rootful 设备上；反过来 rootful 包也常常装不上。包里的路径和架构声明对不上时尤其要小心。"),
        Term("roothide", "Roothide（RootHide 越狱）", "越狱插件",
             "RootHide 是在 rootless 基础上再隐藏越狱痕迹的方案，插件用 arm64e 架构，路径同样在 /var/jb 下，但注入方式不同。",
             "适合需要「App 检测不到越狱」的场景，插件的 Architecture 通常写 iphoneos-arm64e。",
             "普通 rootless 环境装 roothide 包可能注入失败；重签和注入工具也要用 RootHide 专用版本。"),
        Term("filter-plist", "Filter plist（注入过滤器）", "越狱插件",
             "和 dylib 同名的 plist，告诉注入框架「这个库只加载到哪些 App / 哪些可执行文件 / 哪几个类」。",
             "Filter.Bundles 没写就是所有 App 都注入；写了 com.apple.springboard 就是进桌面进程；写了某个银行 App，就是能看见那个 App 的界面。",
             "看插件安不安全，先看它注入谁：只进设置或计算器，和进银行、微信，是完全不同的风险等级。"),
        Term("postinst", "postinst / preinst（安装脚本）", "越狱插件",
             "dpkg 在安装前后执行的 shell 脚本：preinst 在解包前、postinst 在解包后、prerm / postrm 在卸载前后。",
             "它们以 root 身份运行，能改任何文件、装开机自启、下载执行外部内容——权限和你本人一样大。",
             "正版插件也常用 postinst 刷新桌面（uicache / killall SpringBoard）；但如果出现 curl、rm -rf、chmod +s、写 LaunchDaemons，就值得停下来。"),
        Term("springboard", "SpringBoard（桌面进程）", "越狱插件",
             "iOS 的桌面与窗口管理进程，负责主屏、状态栏、锁屏、App 切换。它崩了，整台手机就停在白苹果或黑屏。",
             "很多插件注入 SpringBoard 来改状态栏、锁屏、手势；这也是最影响稳定性的注入点。",
             "注入 SpringBoard 的插件冲突概率最高；装之前最好确认它只做一件事，出问题时知道怎么卸载。"),
        Term("substrate", "MobileSubstrate / ElleKit（注入框架）", "越狱插件",
             "越狱环境里的「钩子框架」：按 Filter plist 把插件的 dylib 加载进目标进程，并替换函数实现。",
             "老越狱用 Cydia Substrate，新越狱多用 ElleKit / libhooker；插件会依赖 mobilesubstrate 或在 Depends 里写 ellekit。",
             "框架本身是中性的，风险来自被注入的库做了什么。看到 MSHookFunction、fishhook 只说明它在挂钩，不代表恶意。"),
        Term("launchdaemons", "LaunchDaemons（开机自启服务）", "越狱插件",
             "系统的后台服务目录：放在这里的 plist 会让程序开机就以 root 运行，不打开 App 也在后台。",
             "正规插件很少需要；破解、挖矿、远控类程序特别喜欢往这里写。",
             "包里的文件落到 /Library/LaunchDaemons 或 /var/jb/Library/LaunchDaemons，就要看清它启动的是什么、连到哪里。"),

        // MARK: 设备与内存
        Term("available-memory", "os_proc_available_memory（可用内存）", "性能",
             "系统告诉当前 App「你还能再申请多少字节内存」，没超过它之前一般不会被杀。",
             "比 ProcessInfo.physicalMemory 更有用，后者是整机内存，不代表你能用。",
             "做内存压测时用它当刹车：剩余低于 100MB 就停手，否则可能被 Jetsam 杀掉。"),
        Term("jetsam-limit", "内存天花板（Jetsam Limit）", "性能",
             "每台设备、每种证书权限下，App 实际能占用的内存上限。",
             "老机型 2GB 左右，新机型 3~6GB，带 increased-memory-limit 会更高。",
             "本工具的阶梯压测会逐步申请内存并记录最高点，测完自动释放。"),
        Term("mach-task-info", "mach_task_basic_info（进程内存）", "性能",
             "内核提供的当前进程内存统计：常驻大小（resident_size）、虚拟大小、用户/系统时间。",
             "用来画内存曲线、判断是否泄漏。",
             "resident_size 才是真正占用的物理内存，virtual_size 通常会大很多。"),
        Term("thermal-state", "thermalState（热状态）", "性能",
             "系统给出的温度压力等级：nominal / fair / serious / critical。",
             "serious 以上系统会降频，跑分和游戏帧率都会掉。",
             "做性能测试前先看它，过热时测出的数据偏低是正常的。"),
        Term("utsname", "utsname（设备型号代号）", "性能",
             "C 结构体，machine 字段给出硬件代号，如 iPhone15,2、iPad13,8。",
             "比 UIDevice.model（只给 iPhone/iPad）精确得多。",
             "型号代号需要一张对照表才能翻译成市场名（iPhone 15 Pro 等），本工具内置了常见机型。"),
        Term("storage", "可用存储（volumeAvailableCapacity）", "性能",
             "设备剩余可用空间，系统会预留一部分，App 能用的比「关于本机」显示的略少。",
             "大文件导出、缓存清理前先查。",
             "本工具用 importantUsage 口径读取，和设置里「iPhone 储存空间」接近。")
    ]

    private static let index: [String: Term] = {
        var map: [String: Term] = [:]
        for term in all {
            map[term.id.lowercased()] = term
            map[term.title.lowercased()] = term
            for alias in term.aliases {
                map[alias.lowercased()] = term
            }
        }
        return map
    }()

    /// 精确或别名查找
    static func term(for key: String) -> Term? {
        let lower = key.lowercased()
        if let hit = index[lower] { return hit }
        // 权限键常见形如 com.apple.developer.xxx：按后缀匹配
        for term in all {
            for alias in term.aliases where alias.lowercased() == lower { return term }
            if let last = lower.split(separator: ".").last,
               term.id.lowercased() == String(last) {
                return term
            }
        }
        return nil
    }

    /// 模糊查找：用于术语列表搜索
    static func search(_ text: String) -> [Term] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return all }
        return all.filter { term in
            term.title.lowercased().contains(query)
                || term.plain.lowercased().contains(query)
                || term.usage.lowercased().contains(query)
                || term.category.lowercased().contains(query)
                || term.aliases.contains(where: { $0.lowercased().contains(query) })
        }
    }

    static func terms(in category: String) -> [Term] {
        all.filter { $0.category == category }
    }

    static let categories: [String] = {
        var seen: [String] = []
        for term in all where !seen.contains(term.category) {
            seen.append(term.category)
        }
        return seen
    }()

    /// 把异常类型映射到术语
    static func crashTerm(for exceptionType: String) -> Term? {
        let upper = exceptionType.uppercased()
        if upper.contains("BAD_ACCESS") { return term(for: "EXC_BAD_ACCESS") }
        if upper.contains("SIGSEGV") { return term(for: "SIGSEGV") }
        if upper.contains("SIGBUS") { return term(for: "SIGBUS") }
        if upper.contains("JETSAM") { return term(for: "Jetsam") }
        if upper.contains("WATCHDOG") { return term(for: "0x8badf00d") }
        return nil
    }
}
