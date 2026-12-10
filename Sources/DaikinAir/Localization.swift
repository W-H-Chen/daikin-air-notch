import Combine
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case zh
    case en

    var id: Self { self }

    var title: String {
        switch self {
        case .zh: return "中文"
        case .en: return "English"
        }
    }
}

@MainActor
final class L10n: ObservableObject {
    static let shared = L10n()

    nonisolated(unsafe) private static var activeCode: AppLanguage = {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .zh
    }()

    @Published var language: AppLanguage {
        didSet {
            Self.activeCode = language
            UserDefaults.standard.set(language.rawValue, forKey: "appLanguage")
        }
    }

    private init() {
        let saved = AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .zh
        self.language = saved
        Self.activeCode = saved
    }

    nonisolated static var current: AppLanguage {
        activeCode
    }

    nonisolated static func t(_ zh: String, _ en: String) -> String {
        activeCode == .zh ? zh : en
    }
}

enum ChangelogTag {
    case added
    case fixed
    case improved

    var title: String {
        switch self {
        case .added: return L10n.t("新增", "Added")
        case .fixed: return L10n.t("修复", "Fixed")
        case .improved: return L10n.t("优化", "Improved")
        }
    }
}

struct ChangelogItem: Identifiable {
    let id = UUID()
    let tag: ChangelogTag
    let zh: String
    let en: String

    var text: String {
        L10n.t(zh, en)
    }
}

struct ChangelogRelease: Identifiable {
    let version: String
    let date: String
    let items: [ChangelogItem]

    var id: String { version }

    var releaseURL: URL {
        URL(string: "https://github.com/W-H-Chen/daikin-air-notch/releases/tag/\(version)")!
    }

    static let all: [ChangelogRelease] = [
        ChangelogRelease(
            version: "v1.23",
            date: "2026-12-10",
            items: [
                ChangelogItem(
                    tag: .added,
                    zh: "设置「其他」新增中英文语言切换（中文 / English），全应用与刘海面板实时响应",
                    en: "Added live Chinese / English language switch in Settings → Other across the entire app"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "独立窗口设置「外观」新增主题切换（跟随系统 / 浅色 / 深色）与程序坞图标显示开关",
                    en: "Added standalone window Theme picker (System / Light / Dark) and Show Dock Icon switch"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "新增本地「近期更新」与「鼓励一下」无标题栏弹窗，采用 macOS 26 渐进模糊滚动遮罩与液态玻璃胶囊按钮",
                    en: "Added local Changelog and Support modals with macOS 26 soft scroll edge blur and Liquid Glass capsule buttons"
                ),
                ChangelogItem(
                    tag: .fixed,
                    zh: "修复「关于」页底部 Star 提示条顶部圆角为直角，精简顶部图标与快捷按钮布局",
                    en: "Fixed About Star banner top corners to sharp 90° angles and streamlined action buttons"
                )
            ]
        ),
        ChangelogRelease(
            version: "v1.22",
            date: "2026-12-10",
            items: [
                ChangelogItem(
                    tag: .added,
                    zh: "连接设置顶部新增当前连接状态（局域网 / Cloud / 离线）与动态数据源选择器",
                    en: "Added live connection status (LAN / Cloud / Offline) and dynamic data source picker"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "支持添加并管理多个局域网地址与多个 IoTCloud MQTT 账号，保存时实时验证并展示加载状态",
                    en: "Support multiple LAN endpoints and multiple IoTCloud MQTT accounts with live verification on save"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "IoTCloud 新增中国节点与美国节点切换，优化默认用户名交互体验",
                    en: "Added China / US regional node switching for IoTCloud with streamlined default username input"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "设置「其他」新增原生开机自启开关（SMAppService），设置分类新增「关于」页面",
                    en: "Added native Launch at Login toggle (SMAppService) and About tab in Settings"
                ),
                ChangelogItem(
                    tag: .fixed,
                    zh: "修复构建打包过程中 Finder 偶发缓存空白应用图标的问题",
                    en: "Fixed Finder occasionally caching a blank app icon during builds"
                )
            ]
        ),
        ChangelogRelease(
            version: "v1.21",
            date: "2026-12-10",
            items: [
                ChangelogItem(
                    tag: .added,
                    zh: "全面升级 macOS 26+ 原生液态玻璃组件，状态栏弹窗支持正常 / 高斯模糊 / 液态玻璃背景",
                    en: "Adopted native macOS 26+ Liquid Glass UI with Standard / Blur / Liquid Glass popover backgrounds"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "刘海空气面板支持纯黑 / 渐变 / 光学折射液态玻璃三种风格及滑块精细调节",
                    en: "Notch Air Panel with Pure Black, Gradient, and live-refraction Liquid Glass styles"
                ),
                ChangelogItem(
                    tag: .added,
                    zh: "独立窗口切换「空气数据」与「设置」时平滑自适应伸缩尺寸，统一像素级边距对齐",
                    en: "Adaptive window sizing when toggling between Air Data and Settings with pixel-aligned margins"
                ),
                ChangelogItem(
                    tag: .improved,
                    zh: "新增 SQLite WAL 模式与历史曲线内存缓存，大幅降低轮询与渲染开销",
                    en: "Enabled SQLite WAL mode and in-memory chart caching for lower CPU and GPU usage"
                ),
                ChangelogItem(
                    tag: .fixed,
                    zh: "修复独立窗口切换设置页时偶发的布局闪退问题",
                    en: "Fixed a layout crash when switching between Air Data and Settings in the standalone window"
                )
            ]
        )
    ]
}
