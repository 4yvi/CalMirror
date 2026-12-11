import Foundation

/// Tiny two-language helper: Russian if the system language is Russian, English otherwise.
let isRussian = Locale.preferredLanguages.first?.hasPrefix("ru") ?? false

func tr(_ en: String, _ ru: String) -> String {
    return isRussian ? ru : en
}
