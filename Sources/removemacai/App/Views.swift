import AppKit
import SwiftUI

struct ContentView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    NavigationSplitView {
      Sidebar()
        .navigationSplitViewColumnWidth(min: 210, ideal: 244)
    } detail: {
      GeometryReader { geometry in
        DetailView(page: model.page ?? .overview)
          .id(model.page)
          .disabled(model.reloading)
          .opacity(model.loaded ? 1 : 0)
          .accessibilityHidden(!model.loaded)
          .overlay { if !model.loaded { ProgressView() } }
          .frame(width: geometry.size.width, height: geometry.size.height)
          .background(AppStyle.background)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if model.pendingCount > 0 { PendingBar() }
      }
    }
    .alert("The macOS update reset \(model.updateReset.count) of your settings",
           isPresented: Binding(get: { !model.updateReset.isEmpty }, set: { if !$0 { model.updateReset = [] } })) {
      Button("Put Them Back") { model.putBackUpdateReset() }
      if Pro.forSale {
        Button("See RemoveMacAI Pro") { model.page = .pro }
      }
      Button("Not Now", role: .cancel) {}
    } message: {
      Text("At login, Pro reapplies settings an update reset. Profile changes still need your approval.")
    }
    .sheet(isPresented: $model.showingWelcome) { WelcomeSheet() }
    .sheet(isPresented: $model.reviewing) { ReviewSheet() }
    .sheet(isPresented: Binding(get: { model.run != nil && !SampleMode.active }, set: { if !$0 { model.dismissRun() } })) {
      RunSheet()
    }
  }
}

struct DetailView: View {
  let page: Page

  var body: some View {
    switch page {
    case .overview: OverviewView()
    case .graph: KnowledgeGraphView()
    case .saved: SavedProfileView()
    case .intelligence: IntelligenceView()
    case .group(let group): TweakGroupView(group: group)
    case .background: BackgroundView()
    case .storage: StorageView()
    case .changes: ChangesView()
    case .pro: ProView()
    }
  }
}

// MARK: - Sidebar

struct Sidebar: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    List(selection: $model.page) {
      row(.overview)
      row(.graph)
      row(.saved)
      if model.showMoreTools {
        Section("Turn Off") {
          row(.intelligence, badge: model.aiPending ? Text("1") : nil)
          ForEach([TweakGroup.privacy, .annoyances, .apps], id: \.self) { group in
            row(.group(group), badge: count(group))
          }
          row(.background)
        }
        Section("Customize") {
          ForEach([TweakGroup.finder, .windows, .typing], id: \.self) { group in
            row(.group(group), badge: count(group))
          }
        }
        Section("Clean Up") {
          row(.storage)
          row(.changes)
        }
      } else {
        row(.intelligence, badge: model.aiPending ? Text("1") : nil)
        row(.changes)
      }
    }
    .listStyle(.sidebar)
    .tint(.gray).accentColor(.gray)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        Button { model.setMoreTools(!model.showMoreTools) } label: {
          Label(model.showMoreTools ? "Hide More Tools" : "Show More Tools", systemImage: "square.grid.2x2")
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Button { model.page = .pro } label: {
          Label("RemoveMacAI Pro", systemImage: Page.pro.symbol)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .background(model.page == .pro ? Color.secondary.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
        Button { model.openWelcome() } label: {
          Label("How RemoveMacAI Works", systemImage: "questionmark.circle")
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
    }
  }

  func row(_ page: Page, badge: Text? = nil) -> some View {
    HStack {
      Label { Text(L(page.title)).foregroundStyle(.primary) } icon: {
        Image(systemName: page.symbol).foregroundColor(.secondary)
      }
      Spacer(minLength: 4)
      if let badge { badge.font(.caption).foregroundStyle(.secondary) }
    }
    .foregroundStyle(.secondary)
    .listItemTint(.fixed(.gray))
    .listRowBackground(RoundedRectangle(cornerRadius: 6)
      .fill(model.page == page ? Color.secondary.opacity(0.2) : .clear))
    .background(NeutralSidebarSelection())
    .tag(page)
  }

  func count(_ group: TweakGroup) -> Text? {
    let c = model.switchedOn(in: group)
    return c.on > 0 ? Text("\(c.on) of \(c.total)") : nil
  }
}

/// Keep native List selection, keyboard navigation and accessibility, but draw
/// our neutral row background instead of AppKit's system-accent highlight.
private struct NeutralSidebarSelection: NSViewRepresentable {
  final class Probe: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      var ancestor = superview
      while let view = ancestor {
        if let table = view as? NSTableView {
          table.selectionHighlightStyle = .none
          return
        }
        ancestor = view.superview
      }
    }
  }
  func makeNSView(context: Context) -> Probe { Probe() }
  func updateNSView(_ view: Probe, context: Context) {}
}

// MARK: - Bottom bar and review

struct PendingBar: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(.tint)
      VStack(alignment: .leading, spacing: 1) {
        Text(model.pendingCount == 1 ? "1 change ready" : "\(model.pendingCount) changes ready")
          .font(.callout.weight(.medium))
        Text("Nothing has changed yet. You'll see the full list first.")
          .font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      Button("Discard") { model.discard() }
      Button("Review and Apply…") { model.reviewing = true }
        .buttonStyle(PrimaryActionStyle())
        .keyboardShortcut(.defaultAction)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 10)
    .background(.bar)
    .overlay(alignment: .top) { Divider() }
  }
}

struct ReviewSheet: View {
  @Environment(AppModel.self) private var model
  @State private var plan: Plan?
  @State private var showCommands = false

  init(showCommands: Bool = false) { _showCommands = State(initialValue: showCommands) }

  var changeCount: Int {
    guard let plan else { return 0 }
    return plan.apply.count + plan.revert.count + (model.aiPending ? 1 : 0)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 10) {
        Text(changeCount == 1 ? "Review 1 change" : "Review \(changeCount) changes").font(.system(size: 23, weight: .semibold))
        Text("Undo puts every setting back. Deleted models download again when a feature needs them.")
          .font(.caption).foregroundStyle(.secondary)
        if plan?.profile != nil {
          Text("macOS may ask for your password.").font(.caption).foregroundStyle(.secondary)
        }
      }
      .padding(.horizontal, 24)
      .padding(.top, 22)
      .padding(.bottom, 14)
      Divider()
      if let plan {
        List {
          if model.aiPending || !plan.models.isEmpty {
            Section("Apple Intelligence") {
              if model.aiPending, let kept = model.targetAI {
                Label(
                  kept.isEmpty
                    ? "Turn off every feature"
                    : kept.count == 1 ? "Turn off everything except 1 kept feature" : "Turn off everything except \(kept.count) kept features",
                  systemImage: "apple.intelligence")
              } else if model.aiPending {
                Label("Turn Apple Intelligence back on. macOS downloads its models again when a feature needs them.", systemImage: "arrow.uturn.backward")
              }
              if model.aiPending, let kept = model.targetAI, Catalog.removesSharedModel(keeping: kept) {
                Label("Other apps that use Apple's on-device model can't use it after this. To leave it on this Mac, keep a feature that needs it, such as Writing Tools.", systemImage: "info.circle")
                  .fixedSize(horizontal: false, vertical: true)
              }
              if !plan.models.isEmpty {
                let bytes = model.modelBytes(plan.models)
                Label {
                  HStack {
                    Text(bytes.map { $0 > 0 ? String(localized: "Delete the models, about \(UISize.of($0))") : L("Ask macOS to finish removing leftover model files") } ?? L("Delete the models"))
                    Spacer()
                    Text("macOS can download them again").font(.caption).foregroundStyle(.secondary)
                  }
                } icon: {
                  Image(systemName: "trash")
                }
              }
            }
          }
          if !plan.apply.isEmpty {
            Section("Turn on or off") {
              ForEach(plan.apply) { t in ChangeRow(tweak: t, adding: true, showCommands: showCommands) }
            }
          }
          if !plan.revert.isEmpty {
            Section("Put back") {
              ForEach(plan.revert) { t in ChangeRow(tweak: t, adding: false, showCommands: showCommands) }
            }
          }
          if let profile = plan.profile {
            Section("What happens when you click Apply") {
              if profile.isEmpty {
                step(1, "Changing settings")
                step(2, "System Settings opens so you can remove the RemoveMacAI profile. We show you where.")
              } else {
                step(1, "Settings that don't need the profile change right away.")
                step(2, "System Settings opens and you install the RemoveMacAI profile. We show you where.")
                if !plan.models.isEmpty { step(3, "The models are deleted and you get a summary.") }
              }
            }
          }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      Divider()
      HStack {
        Toggle("Show exact settings", isOn: $showCommands)
          .toggleStyle(.checkbox)
          .help("Shows the command or profile key behind each change")
        Spacer()
        Button("Cancel", role: .cancel) { model.reviewing = false }
          .keyboardShortcut(.cancelAction)
        Button(changeCount == 1 ? "Apply Change" : "Apply \(changeCount) Changes") { model.apply() }
          .buttonStyle(PrimaryActionStyle())
          .keyboardShortcut(.defaultAction)
          .disabled(plan?.isEmpty ?? true)
      }
      .controlSize(.large)
      .padding(16)
    }
    .frame(width: 730, height: 560)
    .background(AppStyle.background)
    .task {
      let wanted = model.wanted
      let ai = model.targetAI
      let snapshot = model.snapshot
      let undo = model.touched
      if SampleMode.active {
        plan = Plan(apply: model.pendingTweaks.filter(\.apply).map(\.tweak),
                    revert: model.pendingTweaks.filter { !$0.apply }.map(\.tweak),
                    profile: model.pendingTweaks.contains { $0.tweak.inProfile } || model.aiPending
                      ? Profile.Contents(ai: ai, tweaks: wanted) : nil)
      } else {
        plan = await Task.detached { Plan.make(wanted: wanted, ai: ai, undo: undo, snapshot: snapshot) }.value
      }
    }
  }

  func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      StepBadge(number: n)
      Text(text).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct ChangeRow: View {
  let tweak: Tweak
  let adding: Bool
  var showCommands = false

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        Image(systemName: adding ? "plus.circle.fill" : "arrow.uturn.backward.circle.fill")
          .foregroundStyle(adding ? AppStyle.accent : .orange)
        Text(L(tweak.title))
        if tweak.inProfile {
          Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
            .help("Kept in place by the RemoveMacAI profile")
        }
        Spacer()
      }
      if let caveat = tweak.caveat {
        Label(L(caveat), systemImage: "exclamationmark.triangle")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if showCommands {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(tweak.changes.indices, id: \.self) { i in
            Text(tweak.changes[i].command)
              .font(.caption.monospaced())
              .foregroundStyle(.secondary)
              .textSelection(.enabled)
          }
        }
        .padding(.leading, 26)
      }
    }
    .padding(.vertical, 2)
  }
}

// MARK: - Running

struct RunSheet: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      switch model.run {
      case .working(let text)?:
        VStack(spacing: 16) {
          ProgressView().controlSize(.large)
          Text(L(text)).font(.headline)
          Text("Cancel stops the remaining steps after the current step finishes.")
            .foregroundStyle(.secondary).multilineTextAlignment(.center)
          Button("Cancel") { model.cancel() }.disabled(model.cancelWait)
            .keyboardShortcut(.cancelAction)
        }
        .padding(40)
        .frame(width: 420)
      case .approveProfile(let remove)?:
        ApproveProfileView(remove: remove)
      case .finished(let problems, let freed)?:
        FinishedView(problems: problems, freed: freed)
      case nil:
        EmptyView()
      }
    }
    .interactiveDismissDisabled(model.run?.blocksDismissal == true)
  }
}

struct ApproveProfileView: View {
  @Environment(AppModel.self) private var model
  let remove: Bool
  @State private var showContents = false
  @State private var showTrouble = false

  init(remove: Bool, showContents: Bool = false, showTrouble: Bool = false) {
    self.remove = remove
    _showContents = State(initialValue: showContents)
    _showTrouble = State(initialValue: showTrouble)
  }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
      VStack(alignment: .leading, spacing: 6) {
        Text(remove ? "Remove the profile in System Settings" : "One last step in System Settings")
          .font(.system(size: 23, weight: .semibold))
        Text(remove
          ? "macOS needs you to remove the RemoveMacAI profile yourself. System Settings is open."
          : "macOS needs you to install the RemoveMacAI profile yourself. System Settings is open.")
          .foregroundStyle(.secondary)
      }
      Label("General › Device Management", systemImage: "gearshape").foregroundStyle(.secondary)
        .accessibilityLabel(remove
          ? "System Settings, General, Device Management. Select the RemoveMacAI profile and click the minus button to remove it."
          : "System Settings, General, Device Management. Double-click the RemoveMacAI profile under Downloaded, then click Install.")
      Divider()
      VStack(alignment: .leading, spacing: 24) {
          if remove {
            stepRow(1, "Select RemoveMacAI", "It's under General › Device Management.", active: true)
            stepRow(2, "Click the minus button, then Remove", "Enter your password if macOS asks.", active: false)
          } else {
            stepRow(1, "Double-click RemoveMacAI under Downloaded", "It's in General › Device Management.", active: true)
            stepRow(2, "Click Install, then enter your password", "macOS may call the profile unsigned. That's normal, because RemoveMacAI makes it on your Mac.", active: false)
          }
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(remove ? "Waiting for you to remove it…" : "Waiting for you to install it…").foregroundStyle(.secondary)
          }
          .padding(.top, 2)
      }
      if !remove {
        DisclosureGroup("What's in this profile?", isExpanded: $showContents) {
          VStack(alignment: .leading, spacing: 8) {
            Text(L(Explain.profile.1))
              .fixedSize(horizontal: false, vertical: true)
            Button("Show the Profile File") { NSWorkspace.shared.activateFileViewerSelecting([Profile.file]) }
              .buttonStyle(RoseLinkStyle())
          }
          .font(.callout)
          .foregroundStyle(.secondary)
          .padding(.top, 6)
        }
      }
      DisclosureGroup("Something went wrong", isExpanded: $showTrouble) {
        Text(remove
          ? "If System Settings says the profile couldn't be removed, click Cancel here. Other settings may already have changed. Undo puts them back. You can report this on GitHub with Help › Report a Problem."
          : "If System Settings says the profile couldn't be installed, click Cancel here. Other settings may already have changed. Undo puts them back. You can report this on GitHub with Help › Report a Problem.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 6)
      }
        }
        .padding(28)
      }
      Divider()
      HStack {
        Button("Cancel") { model.cancel() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Show System Settings") { Commands.openProfileSettings() }
          .buttonStyle(PrimaryActionStyle())
      }
      .controlSize(.large).padding(20).background(.bar)
    }
    .frame(width: 730, height: 560)
    .background(AppStyle.background)
  }

  func stepRow(_ n: Int, _ title: LocalizedStringKey, _ detail: LocalizedStringKey?, active: Bool, done: Bool = false) -> some View {
    HStack(alignment: .top, spacing: 10) {
      StepBadge(number: n, done: done, active: active)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.callout.weight(done ? .regular : .semibold))
          .foregroundStyle(done ? .secondary : .primary)
          .fixedSize(horizontal: false, vertical: true)
        if let detail {
          Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }
}

struct FinishedView: View {
  @Environment(AppModel.self) private var model
  let problems: [String]
  let freed: Int64?

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 16) {
      ZStack {
        Circle().fill((problems.isEmpty ? Color.green : Color.orange).opacity(0.15)).frame(width: 64, height: 64)
        Image(systemName: problems.isEmpty ? "checkmark" : "exclamationmark.triangle.fill")
          .font(.system(size: 28, weight: .bold))
          .foregroundStyle(problems.isEmpty ? Color.green : Color.orange)
      }
      .accessibilityHidden(true)
      Text(problems.isEmpty ? "All done" : "Finished, with a few problems").font(.system(size: 23, weight: .semibold))
      if let freed, freed > 0 {
        Text("Deleted \(UISize.of(freed)) of Apple Intelligence models. macOS clears the files on its own schedule, so Storage settings may show the old size for a while.")
          .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 420)
          .fixedSize(horizontal: false, vertical: true)
      }
      if !problems.isEmpty {
        ScrollView {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(problems, id: \.self) { Text("• " + localizedMessage($0)).textSelection(.enabled) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: 440, maxHeight: 160)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
      }
      if problems.contains(where: { $0.hasSuffix(KnowledgeGraph.needsAccess) }) {
        FullDiskAccessButton(alignment: .center)
      }
      if problems.isEmpty && Pro.forSale && !model.proState.on() {
        VStack(spacing: 6) {
          Text("At login, Pro reapplies settings an update reset. Profile changes still need your approval.")
            .multilineTextAlignment(.center).frame(maxWidth: 420)
            .fixedSize(horizontal: false, vertical: true)
          Button("See RemoveMacAI Pro") {
            model.dismissRun()
            model.page = .pro
          }
          .buttonStyle(RoseLinkStyle())
        }
      }
      if problems.isEmpty && !model.proState.on() {
        VStack(spacing: 6) {
          Text("I make RemoveMacAI by myself in my spare time. If it was useful to you, you can sponsor it on GitHub.")
            .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 420)
            .fixedSize(horizontal: false, vertical: true)
          Link("Sponsor on GitHub", destination: URL(string: "https://github.com/sponsors/omlahore")!)
          .buttonStyle(RoseLinkStyle())
        }
      }
      VStack(spacing: 2) {
        Toggle("Check for updates every week", isOn: Bindable(model).weeklyUpdates)
          .disabled(model.changingWeeklyUpdates)
        Text("It asks GitHub for the latest version number and sends nothing about your Mac.")
          .font(.caption).foregroundStyle(.secondary)
      }
      Text("Undo restores settings")
        .font(.callout).foregroundStyle(.secondary)
        }
        .padding(28)
      }
      Divider()
      HStack(spacing: 10) {
        Button("See What Changed") {
          model.dismissRun()
          model.page = .changes
        }
        Button("Done") { model.dismissRun() }
          .buttonStyle(PrimaryActionStyle())
          .keyboardShortcut(.defaultAction)
      }
      .controlSize(.large)
      .padding(20).frame(maxWidth: .infinity).background(.bar)
    }
    .frame(width: 560, height: 540)
    .background(AppStyle.background)
  }
}

struct FullDiskAccessButton: View {
  var hint = true
  var alignment: HorizontalAlignment = .leading
  var primary = false

  var body: some View {
    VStack(alignment: alignment, spacing: 4) {
      if primary {
        Button("Open Privacy & Security") { Commands.openFullDiskAccessSettings() }.buttonStyle(PrimaryActionStyle())
      } else {
        Button("Open Privacy & Security") { Commands.openFullDiskAccessSettings() }
      }
      if hint {
        Text("Then click Full Disk Access and turn on RemoveMacAI.").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}
