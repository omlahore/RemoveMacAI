import SwiftUI

/// The first-run introduction: what the app does and doesn't do, how the
/// profile step works, and where to start. Shown once, and again from
/// Help > How RemoveMacAI Works or the Overview.
struct WelcomeSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openURL) private var openURL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var start: Start = .appleIntelligence

  enum Start: CaseIterable, Identifiable {
    case appleIntelligence, recommended, own
    var id: Self { self }
  }

  var body: some View {
    @Bindable var model = model
    VStack(spacing: 0) {
      ScrollView {
        Group {
        switch model.welcomePage {
        case 0: intro
        case 1: howItWorks
        default: chooseStart
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: model.welcomePage == 1 ? .top : .center)
      .padding(.horizontal, 36)
      .padding(.top, 30)
      .padding(.bottom, 24)
      }
      footer
    }
    .frame(width: 680, height: 540)
    .background(AppStyle.background)
    .disabled(model.reloading)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: model.welcomePage)
  }

  var intro: some View {
    VStack(spacing: 22) {
      VStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage)
          .resizable().frame(width: 72, height: 72)
          .accessibilityHidden(true)
        Text(model.currentAI == nil ? "Apple Intelligence is on" : model.currentAI?.isEmpty == true ? "Apple Intelligence is off" : "Apple Intelligence is partly off")
          .font(.title.weight(.bold))
          .multilineTextAlignment(.center)
        Text("Turn off its features and delete its models.")
          .font(.body).foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .frame(maxWidth: 500)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 10) {
        ForEach(Promises.all) { PromiseCard(promise: $0) }
      }
      Button("How RemoveMacAI Works") { model.welcomePage = 1 }.buttonStyle(RoseLinkStyle())
      Button("See what macOS keeps in Knowledge Graph.") { model.closeWelcome(); model.page = .graph }.buttonStyle(RoseLinkStyle())

    }
  }

  var howItWorks: some View {
    VStack(alignment: .leading, spacing: 20) {
      VStack(spacing: 6) {
        Text("How it works").font(.title.weight(.bold))
        Text("Three steps, and you can stop at any of them.").foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity)
      HStack(alignment: .top, spacing: 12) {
        stepCard(1, "Choose", "Pick a preset or switch single things off. Each one says what it does.")
        stepCard(2, "Review", "You see the full list and how much space comes back. Nothing has changed yet.")
        stepCard(3, "Approve", "macOS asks you to install a profile in System Settings. Only you can make that click.", highlight: true)
      }
      .fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 20) {
        SettingsGuide()
        VStack(alignment: .leading, spacing: 10) {
          Text("Why does macOS ask for a profile?").font(.headline)
          Text("macOS only lets these settings stay locked through a configuration profile, the same thing schools and companies use to manage their Macs. You can read what's in it before you install it.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Text("Remove it any time in System Settings › General › Device Management, or with Undo in RemoveMacAI.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Button("Watch the demo") { openURL(URL(string: "https://github.com/omlahore/RemoveMacAI#readme")!) }
            .buttonStyle(RoseLinkStyle())
        }
        .font(.callout)
      }
      VStack(alignment: .leading, spacing: 10) {
        Text("More tools, if you want them").font(.headline)
        Text("Stop analytics and ads, quiet the pop-ups, change Finder and Dock settings, switch off other apps' background items and get disk space back. You don't need any of it to remove Apple Intelligence.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Button("Show More Tools") { model.setMoreTools(true); model.closeWelcome() }
      }
    }
  }

  var chooseStart: some View {
    VStack(spacing: 14) {
      VStack(spacing: 6) {
        Text("Where do you want to start?").font(.title.weight(.bold))
        Text("You can change any of this later. Nothing changes until you review it.").foregroundStyle(.secondary)
      }
      .padding(.bottom, 6)
      ForEach(Start.allCases) { option in
        Button { start = option } label: { startRow(option) }
          .buttonStyle(.plain)
          .accessibilityAddTraits(start == option ? .isSelected : [])
      }
    }
  }

  func startRow(_ option: Start) -> some View {
    let selected = start == option
    return HStack(alignment: .top, spacing: 14) {
      Image(systemName: selected ? "largecircle.fill.circle" : "circle")
        .font(.title3)
        .foregroundStyle(selected ? AppStyle.accent : Color.secondary)
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Text(title(option)).font(.headline)
          if option == .appleIntelligence {
            Text("Most people").font(.caption.weight(.semibold)).foregroundStyle(.green)
              .padding(.horizontal, 7).padding(.vertical, 2)
              .background(Capsule().fill(Color.green.opacity(0.15)))
          }
        }
        Text(summary(option)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if !detail(option).isEmpty {
          Text(detail(option)).font(.caption).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(16)
    .contentShape(Rectangle())
    .background(RoundedRectangle(cornerRadius: 12).fill(selected ? AppStyle.accent.opacity(0.10) : Color.secondary.opacity(0.07)))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? AppStyle.accent : .clear, lineWidth: 2))
  }

  func title(_ option: Start) -> String {
    switch option {
    case .appleIntelligence: return String(localized: "Just Apple Intelligence")
    case .recommended: return L(Preset.recommended.title)
    case .own: return String(localized: "I'll choose myself")
    }
  }

  func summary(_ option: Start) -> String {
    switch option {
    case .appleIntelligence: return String(localized: "Turn off its features and delete its models.")
    case .recommended: return L(Preset.recommended.summary)
    case .own: return L("Each switch selects the action beside it. Review changes before applying them.")
    }
  }

  func detail(_ option: Start) -> String {
    let kept = option == .recommended ? model.aiKept : []
    let size = model.plannedModelBytes(keeping: kept).flatMap { $0 > 0 ? UISize.of($0) : nil }
    switch option {
    case .appleIntelligence: return size.map { String(localized: "Frees about \($0)") } ?? ""
    case .recommended:
      let models = size.map { String(localized: " and \($0) of models") } ?? ""
      return String(localized: "\(Tweaks.preset(.recommended).count) settings") + models
    case .own: return ""
    }
  }

  func stepCard(_ n: Int, _ title: LocalizedStringKey, _ text: LocalizedStringKey, highlight: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      StepBadge(number: n)
      Text(title).font(.headline)
      Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(14)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: 12).fill(highlight ? AppStyle.accent.opacity(0.10) : Color.secondary.opacity(0.07)))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(highlight ? AppStyle.accent.opacity(0.5) : .clear))
  }

  var footer: some View {
    HStack {
      if model.welcomePage == 0 {
        Button("Skip") { finish(nil) }
          .keyboardShortcut(.cancelAction)
      } else {
        Button("Back") { model.welcomePage -= 1 }
      }
      Spacer()
      HStack(spacing: 7) {
        ForEach(0..<3) { i in
          Circle().fill(i == model.welcomePage ? AppStyle.accent : Color.secondary.opacity(0.3)).frame(width: 8, height: 8)
        }
      }
      .accessibilityElement()
      .accessibilityLabel("Step \(model.welcomePage + 1) of 3")
      Spacer()
      if model.welcomePage == 0 {
        Button(model.currentAI == nil ? "Turn It Off…" : "Change What's Kept On") { finish(model.currentAI == nil ? .appleIntelligence : .own) }
          .buttonStyle(PrimaryActionStyle()).keyboardShortcut(.defaultAction)
      } else if model.welcomePage < 2 {
        Button("Continue") { model.welcomePage += 1 }
          .buttonStyle(PrimaryActionStyle())
          .keyboardShortcut(.defaultAction)
      } else {
        Button(start == .own ? "Start Choosing" : "Show Me the Changes") { finish(start) }
          .buttonStyle(PrimaryActionStyle())
          .keyboardShortcut(.defaultAction)
      }
    }
    .controlSize(.large)
    .padding(.horizontal, 24)
    .padding(.vertical, 16)
  }

  func finish(_ choice: Start?) {
    model.closeWelcome()
    switch choice {
    case .appleIntelligence?:
      model.chooseAppleIntelligence()
    case .recommended?:
      model.setMoreTools(true)
      model.choose(.recommended)
    case .own?:
      model.setMoreTools(true)
      model.page = .intelligence
      return
    case nil:
      return
    }
    // A second sheet can't open while this one is still closing.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.reviewing = true }
  }
}
