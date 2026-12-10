import Foundation
import Testing
@testable import ActionMonitorCore

@Test func everyLanguageProvidesEveryInterfaceString() {
    for language in AppLanguage.allCases {
        for key in L10n.allCases {
            let rendered = language.text(key, "5")
            #expect(!rendered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!rendered.contains("{v}"))
        }
        #expect(language.text(.cadence, "5").contains("5"))
    }
}

@Test func languageSelectorTranslatesItsOwnLabelAndChoices() {
    let cases: [(AppLanguage, String, [String])] = [
        (.zhHans, "语言", ["简体中文", "繁体中文", "英语", "日语"]),
        (.zhHant, "語言", ["簡體中文", "繁體中文", "英語", "日語"]),
        (.en, "Language", ["Simplified Chinese", "Traditional Chinese", "English", "Japanese"]),
        (.ja, "言語", ["簡体字中国語", "繁体字中国語", "英語", "日本語"])
    ]
    for (language, label, choices) in cases {
        #expect(language.text(.language) == label)
        #expect(AppLanguage.allCases.map { language.name(of: $0) } == choices)
    }
}

@Test func languagePreferencePersistsAcrossLoads() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(AppLanguage.load(from: defaults) == .zhHans)
    for language in AppLanguage.allCases {
        language.save(to: defaults)
        let reopened = try #require(UserDefaults(suiteName: suite))
        #expect(AppLanguage.load(from: reopened) == language)
    }
    defaults.set("unknown", forKey: "appLanguage")
    #expect(AppLanguage.load(from: defaults) == .zhHans)
}
