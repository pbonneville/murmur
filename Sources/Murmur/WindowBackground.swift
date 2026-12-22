import AppKit
import SwiftUI

/// What's behind the flock in the normal window.
enum WindowBackground: String, CaseIterable, Identifiable {
    /// Frosted glass (the default): what's behind the window shows through,
    /// blurred and tinted with the window color.
    case glass
    /// The window color, solid: looks the same in every recording.
    case solid

    var id: String { rawValue }
    var title: String {
        switch self {
        case .glass: "Frosted glass"
        case .solid: "Solid"
        }
    }

    /// The saved choice. Earlier versions had solid black and a deep navy
    /// fade ("black", "gradient") instead of a color to pick.
    static var saved: WindowBackground {
        switch UserDefaults.standard.string(forKey: "windowBackground") {
        case "black", "gradient": .solid
        case let name?: WindowBackground(rawValue: name) ?? .glass
        case nil: .glass
        }
    }
}

/// The window background's color, kept as "#RRGGBB".
struct WindowColor: Equatable {
    static let black = WindowColor(hex: "#000000")!
    let hex: String
    let color: Color

    init?(hex: String) {
        let digits = hex.trimmingCharacters(in: .whitespaces).drop { $0 == "#" }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let n = Int(digits, radix: 16) else { return nil }
        self.hex = "#" + digits.uppercased()
        color = Color(.sRGB, red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }

    init?(_ color: Color) {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        self.init(hex: String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2]))
    }

    static var saved: WindowColor {
        if let color = UserDefaults.standard.string(forKey: "windowColor").flatMap(WindowColor.init(hex:)) { return color }
        return UserDefaults.standard.string(forKey: "windowBackground") == "gradient" ? WindowColor(hex: "#090F29")! : .black
    }
}
