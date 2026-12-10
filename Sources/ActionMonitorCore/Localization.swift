import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case zhHans, zhHant, en, ja

    public static func load(from defaults: UserDefaults) -> Self {
        defaults.string(forKey: "appLanguage").flatMap(Self.init(rawValue:)) ?? .zhHans
    }

    public func save(to defaults: UserDefaults) { defaults.set(rawValue, forKey: "appLanguage") }

    public func name(of option: Self) -> String {
        switch option {
        case .zhHans: text(.simplified)
        case .zhHant: text(.traditional)
        case .en: text(.english)
        case .ja: text(.japanese)
        }
    }

    public func text(_ key: L10n, _ value: String? = nil) -> String {
        let row = key.translations
        let template = switch self {
        case .zhHans: row.hans
        case .zhHant: row.hant
        case .en: row.en
        case .ja: row.ja
        }
        return value.map { template.replacingOccurrences(of: "{v}", with: $0) } ?? template
    }

    public func coreName(_ name: String) -> String {
        switch name {
        case "Efficiency": text(.efficiency)
        case "Performance": text(.performance)
        case "Super": text(.superCore)
        default: name
        }
    }
}

public enum L10n: CaseIterable, Sendable {
    case language, simplified, traditional, english, japanese, settings
    case back, coreCount, threadCount, efficiency, performance, superCore
    case thermal, nominal, fair, serious, critical, unknown
    case cpuUsage, cpuTemp, unavailable, memory, available, appMemory
    case wired, compressed, power, system, battery, charging
    case discharging, external, full, level, cadence, quit
    case menuStyle, icon, memoryPercent, cpuPower, combined, refresh
    case seconds, login, bundleHint, approval, notFound, loginError
    case closePanel, openPanel, quitApp, history

    fileprivate var translations: (hans: String, hant: String, en: String, ja: String) {
        switch self {
        case .language: ("语言", "語言", "Language", "言語")
        case .simplified: ("简体中文", "簡體中文", "Simplified Chinese", "簡体字中国語")
        case .traditional: ("繁体中文", "繁體中文", "Traditional Chinese", "繁体字中国語")
        case .english: ("英语", "英語", "English", "英語")
        case .japanese: ("日语", "日語", "Japanese", "日本語")
        case .settings: ("设置", "設定", "Settings", "設定")
        case .back: ("返回监控", "返回監控", "Back to monitor", "モニターに戻る")
        case .coreCount: ("{v} 核", "{v} 核心", "{v} cores", "{v} コア")
        case .threadCount: ("{v} 线程", "{v} 執行緒", "{v} threads", "{v} スレッド")
        case .efficiency: ("能效", "節能", "Efficiency", "高効率")
        case .performance: ("性能", "效能", "Performance", "高性能")
        case .superCore: ("超级", "超級", "Super", "スーパー")
        case .thermal: ("系统热状态：{v}", "系統溫度狀態：{v}", "Thermal state: {v}", "システムの熱状態：{v}")
        case .nominal: ("正常", "正常", "Normal", "正常")
        case .fair: ("温热", "溫熱", "Warm", "やや高温")
        case .serious: ("偏高", "偏高", "Hot", "高温")
        case .critical: ("过热", "過熱", "Overheating", "過熱")
        case .unknown: ("未知", "未知", "Unknown", "不明")
        case .cpuUsage: ("CPU 占用率", "CPU 使用率", "CPU usage", "CPU 使用率")
        case .cpuTemp: ("CPU 温度", "CPU 溫度", "CPU temperature", "CPU 温度")
        case .unavailable: ("暂不可用", "暫時無法使用", "Unavailable", "取得できません")
        case .memory: ("内存使用", "記憶體使用量", "Memory usage", "メモリ使用量")
        case .available: ("可用 {v} GB", "可用 {v} GB", "Available: {v} GB", "使用可能：{v} GB")
        case .appMemory: ("应用", "應用程式", "App memory", "アプリメモリ")
        case .wired: ("联动", "固定記憶體", "Wired memory", "確保されているメモリ")
        case .compressed: ("压缩", "已壓縮", "Compressed memory", "圧縮メモリ")
        case .power: ("功耗", "耗電功率", "Power", "消費電力")
        case .system: ("整机", "整機", "System", "システム")
        case .battery: ("电池", "電池", "Battery", "バッテリー")
        case .charging: ("充电中", "充電中", "Charging", "充電中")
        case .discharging: ("使用电池", "使用電池", "On battery", "バッテリー使用中")
        case .external: ("外接电源", "外接電源", "External power", "外部電源")
        case .full: ("已充满", "已充飽", "Fully charged", "充電完了")
        case .level: ("电量", "電量", "Charge level", "バッテリー残量")
        case .cadence: ("每 {v} 秒刷新", "每 {v} 秒更新", "Refresh every {v} s", "{v} 秒ごとに更新")
        case .quit: ("退出", "結束", "Quit", "終了")
        case .menuStyle: ("菜单栏显示", "選單列顯示", "Menu bar display", "メニューバー表示")
        case .icon: ("仅图标", "僅圖示", "Icon only", "アイコンのみ")
        case .memoryPercent: ("内存使用率", "記憶體使用率", "Memory utilization", "メモリ使用率")
        case .cpuPower: ("CPU 功耗", "CPU 耗電功率", "CPU power", "CPU 消費電力")
        case .combined: ("温度 + CPU", "溫度 + CPU", "Temperature + CPU", "温度 + CPU")
        case .refresh: ("面板刷新", "面板更新", "Panel refresh", "パネル更新")
        case .seconds: ("{v} 秒", "{v} 秒", "{v} s", "{v} 秒")
        case .login: ("登录时启动", "登入時啟動", "Launch at login", "ログイン時に起動")
        case .bundleHint: ("请从已签名的 ActionMonitor.app 设置登录项。", "請從已簽署的 ActionMonitor.app 設定登入項目。", "Open the signed ActionMonitor.app to configure login items.", "署名済みの ActionMonitor.app でログイン項目を設定できます。")
        case .approval: ("在系统设置中批准登录项", "在系統設定中允許登入項目", "Approve in System Settings", "システム設定でログイン項目を許可")
        case .notFound: ("系统尚未找到此登录项。", "系統尚未找到此登入項目。", "The system could not find this login item.", "ログイン項目が見つかりません。")
        case .loginError: ("登录项更新失败（{v}）", "登入項目更新失敗（{v}）", "Unable to update login item ({v})", "ログイン項目を更新できません（{v}）")
        case .closePanel: ("关闭面板", "關閉面板", "Close panel", "パネルを閉じる")
        case .openPanel: ("打开面板", "開啟面板", "Open panel", "パネルを開く")
        case .quitApp: ("退出 ActionMonitor", "結束 ActionMonitor", "Quit ActionMonitor", "ActionMonitor を終了")
        case .history: ("CPU 占用趋势，最近 60 个采样点", "CPU 使用趨勢，最近 60 個取樣點", "CPU usage over the last 60 samples", "直近 60 回の CPU 使用率")
        }
    }
}
