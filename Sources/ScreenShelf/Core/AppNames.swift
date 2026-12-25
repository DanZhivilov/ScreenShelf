import Foundation

enum AppNames {
    static let known: [String: String] = [
        "com.microsoft.VSCode": "vscode",
        "com.todesktop.230313mzl4w4u92": "cursor",
        "com.apple.dt.Xcode": "xcode",
        "com.apple.Terminal": "terminal",
        "com.googlecode.iterm2": "iterm",
        "dev.warp.Warp-Stable": "warp",
        "ru.keepcoder.Telegram": "telegram",
        "org.telegram.desktop": "telegram",
        "net.whatsapp.WhatsApp": "whatsapp",
        "desktop.WhatsApp": "whatsapp",
        "com.apple.MobileSMS": "messages",
        "com.hnc.Discord": "discord",
        "com.tinyspeck.slackmacgap": "slack",
        "com.apple.Safari": "safari",
        "com.google.Chrome": "chrome",
        "company.thebrowser.Browser": "arc",
        "org.mozilla.firefox": "firefox",
        "com.apple.finder": "finder",
        "com.apple.Notes": "notes",
        "com.apple.Preview": "preview",
        "com.figma.Desktop": "figma",
        "com.anthropic.claudefordesktop": "claude",
        "com.apple.systempreferences": "settings",
        "com.apple.Translate": "translate",
    ]

    /// Names that a plain capital letter doesn't fix.
    private static let titles: [String: String] = [
        "vscode": "VS Code", "iterm": "iTerm", "whatsapp": "WhatsApp", "pycharm": "PyCharm",
    ]

    /// The app name for display: "safari" → "Safari".
    static func title(_ short: String) -> String {
        titles[short] ?? short.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    static func short(bundleID: String?, name: String?) -> String {
        if let bundleID {
            if let known = known[bundleID] { return known }
            if bundleID.hasPrefix("com.jetbrains.pycharm") { return "pycharm" }
        }
        let cleaned = Namer.sanitize(name ?? "")
        return cleaned.isEmpty ? "app" : String(cleaned.prefix(20))
    }
}
