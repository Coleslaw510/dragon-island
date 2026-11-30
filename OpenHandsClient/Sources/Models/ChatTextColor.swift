import SwiftUI

/// Colours the chat text. "Default" keeps the original look: white on the
/// user bubble, the theme's primary colour on agent bubbles. The tinted
/// options use a darker bubble so the coloured text stays readable.
enum ChatTextColor: String, CaseIterable, Identifiable {
    case `default`
    case blue
    case green
    case purple
    case orange
    case pink

    var id: String { rawValue }

    var title: String {
        switch self {
        case .default: return "Default"
        case .blue: return "Blue"
        case .green: return "Green"
        case .purple: return "Purple"
        case .orange: return "Orange"
        case .pink: return "Pink"
        }
    }

    var isTinted: Bool { self != .default }

    /// The readable colour for message text.
    var textColor: Color {
        switch self {
        case .default: return Theme.textPrimary
        case .blue: return Color(light: 0x1D4ED8, dark: 0x93C5FD)
        case .green: return Color(light: 0x15803D, dark: 0x86EFAC)
        case .purple: return Color(light: 0x6D28D9, dark: 0xC4B5FD)
        case .orange: return Color(light: 0xB45309, dark: 0xFCD34D)
        case .pink: return Color(light: 0xBE185D, dark: 0xF9A8D4)
        }
    }

    /// The bubble fill that sits behind `textColor`.
    var bubbleFill: Color {
        switch self {
        case .default: return Theme.chipFill
        case .blue: return Color(light: 0x1D4ED8, dark: 0x1E3A8A, lightAlpha: 0.10, darkAlpha: 0.45)
        case .green: return Color(light: 0x15803D, dark: 0x14532D, lightAlpha: 0.10, darkAlpha: 0.45)
        case .purple: return Color(light: 0x6D28D9, dark: 0x4C1D95, lightAlpha: 0.10, darkAlpha: 0.45)
        case .orange: return Color(light: 0xB45309, dark: 0x78350F, lightAlpha: 0.10, darkAlpha: 0.45)
        case .pink: return Color(light: 0xBE185D, dark: 0x831843, lightAlpha: 0.10, darkAlpha: 0.45)
        }
    }

    /// A solid swatch used by the picker.
    var swatch: Color {
        switch self {
        case .default: return Theme.textPrimary
        case .blue: return Color(hex: 0x3B82F6)
        case .green: return Color(hex: 0x22C55E)
        case .purple: return Color(hex: 0xA855F7)
        case .orange: return Color(hex: 0xF59E0B)
        case .pink: return Color(hex: 0xEC4899)
        }
    }
}
