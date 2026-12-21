import AppKit
import SwiftUI

enum AppStyle {
  static var direction: LayoutDirection {
    Locale.Language(identifier: Bundle.main.preferredLocalizations.first ?? "en").characterDirection == .rightToLeft ? .rightToLeft : .leftToRight
  }
  static let accent = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 192/255, green: 67/255, blue: 121/255, alpha: 1)
      : NSColor(srgbRed: 170/255, green: 47/255, blue: 100/255, alpha: 1)
  })
  static let link = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.94, green: 0.56, blue: 0.71, alpha: 1)
      : NSColor(srgbRed: 170/255, green: 47/255, blue: 100/255, alpha: 1)
  })
  static let warning = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.89, green: 0.71, blue: 0.43, alpha: 1)
      : NSColor(srgbRed: 0.50, green: 0.34, blue: 0, alpha: 1)
  })
  static let background = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.125, green: 0.125, blue: 0.133, alpha: 1) : .white
  })
  static let heading = Font.system(size: 25, weight: .semibold)
}

struct PageHeading: View {
  let title: String
  var body: some View {
    Text(L(title)).font(AppStyle.heading).fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8)
      .accessibilityAddTraits(.isHeader)
  }
}

extension View {
  func pageForm(_ title: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      PageHeading(title: title).padding(.horizontal, 36).padding(.top, 28)
      formStyle(.grouped).scrollContentBackground(.hidden)
    }.frame(maxWidth: 920, maxHeight: .infinity, alignment: .top).frame(maxWidth: .infinity).background(AppStyle.background)
  }
}

enum SampleMode {
  static let active: Bool = {
    #if DEBUG
      return ProcessInfo.processInfo.environment["REMOVEMACAI_SNAPSHOTS"] != nil
    #else
      return false
    #endif
  }()
}

struct PrimaryActionStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  var prominent = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: prominent ? 16 : 14, weight: .semibold))
      .foregroundStyle(enabled ? Color.white : Color.secondary)
      .padding(.horizontal, 16)
      .frame(maxWidth: prominent ? .infinity : nil, minHeight: prominent ? 46 : 36)
      .background(enabled ? AppStyle.accent : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
      .brightness(configuration.isPressed ? -0.08 : 0)
      .contentShape(RoundedRectangle(cornerRadius: 7))
  }
}

struct RoseLinkStyle: ButtonStyle {
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.foregroundStyle(enabled ? AppStyle.link : .secondary)
      .opacity(configuration.isPressed ? 0.7 : 1)
      .contentShape(Rectangle())
  }
}

enum ProLayout {
  static func sideBySide(_ width: CGFloat) -> Bool { width >= 570 }
}
