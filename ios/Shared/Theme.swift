import SwiftUI
import UIKit

// Done Like Dinner's palette, carried over from the web app: pine green for every action, campfire ochre for the
// brand mark, on birch-bark neutrals. One colour, one meaning: status colours (allergy, dislike, served, loved)
// are never decoration. Every text/background pair meets 7:1 contrast in both appearances, as on the web.

extension Color {
    fileprivate init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

enum Palette {
    static let background = Color(light: 0xDCD9CC, dark: 0x131711)
    static let surface = Color(light: 0xEBE8DE, dark: 0x1C211A)
    static let field = Color(light: 0xD6D2C4, dark: 0x262C23)
    static let ink = Color(light: 0x1C211B, dark: 0xECEFE6)
    static let muted = Color(light: 0x313A2F, dark: 0xB6BFAD)
    static let line = Color(light: 0xC4C0AE, dark: 0x323A2E)
    static let pine = Color(light: 0x264729, dark: 0xA8CF9E)
    static let onPine = Color(light: 0xFFFFFF, dark: 0x11200E)
    static let pineSoft = Color(light: 0xDFE8DA, dark: 0x243320)
    static let ochre = Color(light: 0xC7862A, dark: 0xE5B25A)
    /// Ochre dark enough to read as text on the light background.
    static let ochreInk = Color(light: 0x7A4F12, dark: 0xE5B25A)

    static let allergyBG = Color(light: 0xF8E3DF, dark: 0x4A1C17)
    static let allergyInk = Color(light: 0x8E1A0E, dark: 0xFFBDB2)
    static let dislikeBG = Color(light: 0xF6E6D5, dark: 0x43280F)
    static let dislikeInk = Color(light: 0x783708, dark: 0xFFC895)
    static let servedBG = Color(light: 0xE2E9F3, dark: 0x1B2A44)
    static let servedInk = Color(light: 0x1D3F7A, dark: 0xB9CCFF)
    static let likeBG = Color(light: 0xDCECEA, dark: 0x13312E)
    static let likeInk = Color(light: 0x0E4A45, dark: 0x9EE0D6)
    static let drinkInk = Color(light: 0x553900, dark: 0xFFD88A)

    // The brand's fixed colours (icon, onboarding), the same in both appearances.
    static let forest = Color(red: 0x26 / 255, green: 0x47 / 255, blue: 0x29 / 255)
    static let birch = Color(red: 0xF2 / 255, green: 0xEE / 255, blue: 0xE3 / 255)
    static let campfire = Color(red: 0xD9 / 255, green: 0x9A / 255, blue: 0x3A / 255)
}

/// The kinds of flag the app raises, each with its fixed colours and symbol.
enum Flag: Hashable {
    case allergy, dislike, served, favorite, drink, like, planned

    var background: Color {
        switch self {
        case .allergy: return Palette.allergyBG
        case .dislike: return Palette.dislikeBG
        case .served: return Palette.servedBG
        case .favorite, .like: return Palette.likeBG
        case .drink: return Palette.field
        case .planned: return Palette.pineSoft
        }
    }

    var ink: Color {
        switch self {
        case .allergy: return Palette.allergyInk
        case .dislike: return Palette.dislikeInk
        case .served: return Palette.servedInk
        case .favorite, .like: return Palette.likeInk
        case .drink: return Palette.drinkInk
        case .planned: return Palette.pine
        }
    }

    var symbol: String {
        switch self {
        case .allergy: return "exclamationmark.triangle.fill"
        case .dislike: return "hand.thumbsdown.fill"
        case .served: return "arrow.counterclockwise"
        case .favorite: return "heart.fill"
        case .drink: return "wineglass"
        case .like: return "heart"
        case .planned: return "calendar"
        }
    }
}

extension Font {
    /// Display type: the system serif (New York), echoing the web app's Iowan Old Style.
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif, weight: weight)
    }
}
