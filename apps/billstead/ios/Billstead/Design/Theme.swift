import SwiftUI

extension UIColor {
    convenience init(rgb: Int) {
        self.init(red: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
                  blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
}
enum Theme {
    static let badge: CGFloat = 4, control: CGFloat = 10, sheet: CGFloat = 16
    static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    static let canvas = pair(0xF7F6F2,0x111417)
    static let surface = pair(0xFFFFFF,0x1A1F24)
    static let subtle = pair(0xEFECE6,0x232A31)
    static let ink = pair(0x12171D,0xF2F4F7)
    static let secondary = pair(0x5B6570,0x94A0AD)
    static let line = pair(0xE3DFD7,0x2C353E)
    static let accent = pair(0x0F5E70,0x2FA4BD)
    static let inverse = pair(0xFFFFFF,0x111417)
    static let paid = pair(0x157A4B,0x34C77B)
    static let pending = pair(0xB45309,0xF59E0B)
    static let overdue = pair(0xB91C1C,0xF87171)
    static let signals = [paid,pending,overdue]
    static func display(_ size: CGFloat, latin: Bool = false) -> Font {
        if !latin && LanguageManager.shared.cjk {
            return .system(size: size, weight: .semibold, design: .serif)
        }
        return .custom("SourceSerif4-Semibold", size: size, relativeTo: .title)
    }
    static func printFont(_ size: CGFloat, latin: Bool = false) -> UIFont {
        if latin || !LanguageManager.shared.cjk, let font = UIFont(name: "SourceSerif4-Semibold", size: size) { return font }
        return .systemFont(ofSize: size, weight: .semibold)
    }
}
