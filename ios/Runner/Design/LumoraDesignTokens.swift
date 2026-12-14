import SwiftUI

/// Official LUMORA Brand Color & Typography Tokens for native iOS views.
/// Single source of truth matching Flutter LumoraTokens and Android LumoraThemeTokens.
enum LumoraDesignTokens {
  static let obsidianBlack = Color(hex: 0x080A0F)
  static let graphite = Color(hex: 0x151A24)
  static let elevatedSurface = Color(hex: 0x202633)
  static let champagneGold = Color(hex: 0xD6B779)
  static let titaniumSilver = Color(hex: 0xD8DCE5)
  static let electricViolet = Color(hex: 0x8B6CFF)
  static let pureWhite = Color(hex: 0xFFFFFF)
  static let mutedGrey = Color(hex: 0x929BAA)

  static let deepBlack = Color(hex: 0x050609)
  static let secondarySurface = Color(hex: 0x10131B)
  static let border = Color(hex: 0x292D38)
  static let disabled = Color(hex: 0x515866)
  static let success = Color(hex: 0x22C55E)
  static let error = Color(hex: 0xFF5252)
  static let warning = Color(hex: 0xF5B942)

  static let fontFamily = "Manrope"
}

private extension Color {
  init(hex: UInt32) {
    let r = Double((hex >> 16) & 0xFF) / 255.0
    let g = Double((hex >> 8) & 0xFF) / 255.0
    let b = Double(hex & 0xFF) / 255.0
    self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
  }
}
