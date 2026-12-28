import SwiftUI

/// Small pieces that explain things: help popovers, numbered steps, the
/// safety promises and a drawing of the System Settings profile screen.

struct InfoButton: View {
  let title: String
  let text: String
  @State private var shown = false

  var body: some View {
    Button { shown.toggle() } label: {
      Image(systemName: "info.circle").foregroundStyle(.secondary)
    }
    .buttonStyle(.plain)
    .help(L(title))
    .accessibilityLabel("About \(L(title))")
    .popover(isPresented: $shown, arrowEdge: .bottom) {
      VStack(alignment: .leading, spacing: 6) {
        Text(L(title)).font(.headline)
        Text(L(text)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      .padding(14)
      .frame(width: 300, alignment: .leading)
    }
  }
}

enum Explain {
  static let profile = (
    "Configuration profile",
    "macOS only lets these settings stay locked through a configuration profile, the same thing schools and companies use to manage Macs. RemoveMacAI shows you what's in it, and you install it yourself in System Settings. Remove it there any time, or with Undo."
  )
  static let models = (
    "Apple Intelligence models",
    "The files Apple Intelligence runs on, downloaded by macOS whether you use the features or not. Deleting them frees the space. If you turn a feature back on, macOS downloads what it needs again."
  )
  static let locked = (
    "Kept off by the profile",
    "This setting is held off by the RemoveMacAI profile, so a macOS update or a stray click can't turn it back on. Undo removes the profile and gives you the switch back."
  )
}

struct StepBadge: View {
  let number: Int
  var done = false
  var active = true

  var body: some View {
    ZStack {
      Circle().fill(done ? Color.green : (active ? AppStyle.accent : Color.secondary.opacity(0.25)))
      if done {
        Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
      } else {
        Text("\(number)").font(.caption.weight(.bold).monospacedDigit())
          .foregroundStyle(active ? Color.white : Color.secondary)
      }
    }
    .frame(width: 22, height: 22)
    .accessibilityHidden(true)
  }
}

struct Promise: Identifiable {
  let id = UUID()
  let symbol: String
  let title: String
  let detail: String
  var tint: Color = .accentColor
}

enum Promises {
  static let all: [Promise] = [
    Promise(symbol: "eye", title: "You see every change first", detail: "Nothing happens until you review the list and click Apply."),
    Promise(symbol: "arrow.uturn.backward", title: "Undo", detail: "Undo puts every setting back. Deleted models download again when a feature needs them."),
    Promise(symbol: "checkmark.shield", title: "Your Mac stays protected", detail: "System Integrity Protection stays on. Nothing inside /System is touched.", tint: .green),
    Promise(symbol: "wifi.slash", title: "No account, no analytics", detail: "The code is public on GitHub.", tint: .green),
  ]
}

struct PromiseCard: View {
  let promise: Promise

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: promise.symbol)
        .font(.title2)
        .foregroundStyle(.secondary)
        .frame(width: 28)
      VStack(alignment: .leading, spacing: 3) {
        Text(L(promise.title)).font(.headline)
        Text(L(promise.detail)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .combine)
  }
}

struct SafetyCard: View {
  @Environment(\.openURL) private var openURL
  var showWelcome: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Safe by design", systemImage: "checkmark.shield.fill")
        .font(.headline)
        .foregroundStyle(.green)
      Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
        GridRow {
          check("You review every change before it happens")
          check("Undo restores settings")
        }
        GridRow {
          check("System Integrity Protection stays on")
          check("No account, no analytics")
        }
      }
      HStack(spacing: 18) {
        Button("Read the code on GitHub") { openURL(URL(string: "https://github.com/omlahore/RemoveMacAI")!) }
        Button("How RemoveMacAI works") { showWelcome() }
      }
      .buttonStyle(RoseLinkStyle())
      .font(.callout)
    }
  }

  func check(_ text: LocalizedStringKey) -> some View {
    Label {
      Text(text).foregroundStyle(.primary)
    } icon: {
      Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.green)
    }
    .font(.callout)
  }
}

struct SettingsGuide: View {
  var remove = false
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Label("System Settings", systemImage: "gearshape").font(.headline)
      Text("General › Device Management").foregroundStyle(.secondary)
      Divider()
      Label("RemoveMacAI", systemImage: "checkmark.shield").font(.headline)
      Text(remove ? "Select, then click −" : "Double-click to review").foregroundStyle(.secondary)
      Text(remove ? "Remove “RemoveMacAI”?" : "“RemoveMacAI” wants to install").font(.callout).foregroundStyle(.secondary)
    }
    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(remove
      ? "System Settings, General, Device Management. Select the RemoveMacAI profile and click the minus button to remove it."
      : "System Settings, General, Device Management. Double-click the RemoveMacAI profile under Downloaded, then click Install.")
  }
}
