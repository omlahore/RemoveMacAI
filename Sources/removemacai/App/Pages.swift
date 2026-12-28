import AppKit
import SwiftUI

// MARK: - Overview

struct OverviewView: View {
  @Environment(AppModel.self) private var model
  @State private var graph = GraphInfo(status: .loading)
  @State private var graphLoads = 0

  var quietStatus: Bool {
    model.currentAI?.isEmpty == true && model.unusedModelsBlocked && model.modelTotal == 0
      && !model.loadingModels && model.modelsAvailable
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        if model.currentAI != nil, graph.scan != nil {
          KnowledgeGraphHero(info: graph)
          Divider()
          if quietStatus { QuietStatus() } else { StatusHero() }
        } else {
          StatusHero()
          Button("See what macOS keeps in Knowledge Graph.") { model.page = .graph }
            .buttonStyle(RoseLinkStyle())
        }
        if model.snapshot.profile.retries { OldProfileNotice() }
        Divider()
        if model.showMoreTools { tools } else {
          Button("Show More Tools") { model.setMoreTools(true) }
            .buttonStyle(RoseLinkStyle())
        }
        UpdatesQuestion()
        SafetyCard { model.openWelcome() }
        Text("Apple Intelligence removal builds on [pared](https://github.com/4evy/pared) by 4evy.")
          .font(.caption).foregroundStyle(.secondary).tint(AppStyle.link)
      }
      .padding(36).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity)
    }
    .navigationTitle("Overview")
    .task(id: model.graphRefresh) { await loadGraph() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await loadGraph() }
    }
    .toolbar {
      ToolbarItem { Button { model.reload(resetChoices: true); Task { await loadGraph() } } label: { Label("Reload", systemImage: "arrow.clockwise") } }
    }
  }

  func loadGraph() async {
    graphLoads += 1
    let load = graphLoads
    let info: GraphInfo
    if let sample = model.sampleGraph { info = sample } else { info = await GraphInfo.load() }
    if load == graphLoads { graph = info }
  }

  var tools: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Elsewhere on this Mac").font(.system(size: 15, weight: .semibold)).padding(.bottom, 10)
      summary("Settings changed", String(localized: "\(model.appliedCount) of \(model.availableCount)"), "Browse settings") {
        model.page = .group(TweakGroup.allCases.first { model.switchedOn(in: $0).on > 0 } ?? .privacy)
      }
      summary("Apps running in the background", model.background.count.formatted(), "See what they are") { model.page = .background }
      summary("Space you can get back", model.scanned ? UISize.of(model.storage.reduce(0) { $0 + $1.bytes }) : L("Not checked"), "Open Storage") {
        model.page = .storage
        if !model.scanned && !model.scanning { model.scan() }
      }
      Text("Or start with a preset").font(.headline).padding(.top, 20)
      ForEach(Preset.allCases, id: \.self) { preset in
        HStack(spacing: 16) {
          VStack(alignment: .leading, spacing: 4) {
            Text(L(preset.title)).fontWeight(.medium)
            Text(L(preset.summary)).font(.callout).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
            Text("\(Tweaks.preset(preset).count) settings and Apple Intelligence off")
              .font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Button("Review…") { model.choose(preset); model.reviewing = true }
            .controlSize(.large)
        }.padding(.vertical, 12)
        Divider()
      }
      Footer("A preset adds to what's already applied and changes nothing until you review it.").padding(.top, 8)
    }
  }

  func summary(_ title: LocalizedStringKey, _ value: String, _ link: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Text(title).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        Text(value).monospacedDigit().fontWeight(.medium).fixedSize()
        Button(action: action) { Text(link) }.buttonStyle(RoseLinkStyle())
      }.padding(.vertical, 13)
      Divider()
    }
  }
}

/// Asked once: most people never choose Check for Updates, so they never hear
/// about a new version. Off unless they say yes.
struct UpdatesQuestion: View {
  @Environment(AppModel.self) private var model
  @AppStorage("UpdatesAsked") private var asked = false

  var body: some View {
    if !(SampleMode.active ? model.sampleUpdatesAsked : asked) && !model.weeklyUpdates {
      HStack(alignment: .top, spacing: 14) {
        Image(systemName: "arrow.down.circle")
          .font(.title2).foregroundStyle(.tint).frame(width: 28)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text("Hear about new versions?").font(.headline)
          Text("macOS updates switch things back on, and new versions of RemoveMacAI keep up with them. Once a week the app can ask GitHub for the latest version number. It sends nothing about your Mac.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 6) {
          Button("Check Every Week") {
            model.weeklyUpdates = true
          }
          .disabled(model.changingWeeklyUpdates)
          .buttonStyle(PrimaryActionStyle())
          Button("No Thanks") { asked = true }
            .buttonStyle(RoseLinkStyle())
        }
      }
      .padding(16)
      .card()
    }
  }
}

/// The profile has the old download block, which holds up macOS updates.
struct OldProfileNotice: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Install the new profile before you update macOS", systemImage: "exclamationmark.triangle")
        .font(.headline)
      Text("The profile on this Mac is from an older version of RemoveMacAI. With it, a macOS update can look stuck for about 2 hours. Install the new one at least 3 hours before you update.")
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 14) {
        Button("Install the New Profile…") { model.installNewProfile() }
          .buttonStyle(PrimaryActionStyle())
        Link("Read more on GitHub", destination: URL(string: "https://github.com/omlahore/RemoveMacAI/issues/109")!)
          .buttonStyle(RoseLinkStyle())
          .font(.callout)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .card()
  }
}

/// Apple Intelligence's state, how much space it takes, and the main action.
struct StatusHero: View {
  @Environment(AppModel.self) private var model

  var off: Bool { model.currentAI != nil }
  var keepsSome: Bool { model.currentAI?.isEmpty == false }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(!off ? "Apple Intelligence is on" : keepsSome ? "Apple Intelligence is partly off" : "Apple Intelligence is off")
        .font(AppStyle.heading).fixedSize(horizontal: false, vertical: true)
      Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if !off, !model.loadingModels, let total = model.modelTotal, total > 0, let disk = model.diskCapacity {
        ProgressView(value: Double(total), total: Double(max(disk, total)))
          .tint(.secondary)
          .accessibilityLabel("\(UISize.of(total)) of models out of \(UISize.of(disk)) of storage")
      }
      if off {
        if model.hasLeftoverModels {
          Button("Delete the Leftover Models…") { model.deleteLeftoverModels() }.buttonStyle(PrimaryActionStyle())
        }
        Button("Change What's Kept On") { model.page = .intelligence }.buttonStyle(RoseLinkStyle())
      } else {
        Button("Turn It Off…") { model.chooseAppleIntelligence(); model.reviewing = true }
          .buttonStyle(PrimaryActionStyle()).controlSize(.large)
        if model.showMoreTools {
          Button("Turn Off with Recommended Settings…") { model.choose(.recommended); model.reviewing = true }
            .buttonStyle(RoseLinkStyle())
        }
        Text("You'll see every change first.").font(.callout).foregroundStyle(.secondary)
        Button("Choose What to Turn Off") { model.page = .intelligence }.buttonStyle(RoseLinkStyle())
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  var subtitle: String {
    if model.loadingModels { return String(localized: "Checking how much space its models take…") }
    if !model.modelsAvailable { return L("Apple's asset service didn't answer, so the sizes are unknown.") }
    guard let total = model.modelTotal, let needed = model.keptModelBytes, let leftover = model.leftoverBytes else {
      return L("Models on disk") + " · " + L("Not counted")
    }
    if off {
      let keptModels = String(localized: "The features you kept need \(UISize.of(needed)) of models.")
      if !model.unusedModelsBlocked {
        var summary = L("Models on disk") + "  " + UISize.of(total)
        if leftover > 0 {
          summary += " · " + String(localized: "Frees about \(UISize.of(leftover))")
        }
        return needed > 0 ? keptModels + "\n" + summary : summary
      }
      if leftover > 0 {
        let left = String(localized: "\(UISize.of(leftover)) of models are still on disk. macOS won't download more.")
        guard let kept = model.currentAI, !kept.isEmpty else { return left }
        return needed > 0
          ? String(localized: "Features kept on: \(kept.count). They need \(UISize.of(needed)) of models, and the other \(UISize.of(leftover)) can go.")
          : String(localized: "Features kept on: \(kept.count).") + " " + left
      }
      if let kept = model.currentAI, !kept.isEmpty {
        let summary = kept.count == 1
          ? String(localized: "1 feature is kept on. Everything else is off and its models are gone.")
          : String(localized: "\(kept.count) features are kept on. Everything else is off and its models are gone.")
        return needed > 0 ? summary + " " + keptModels : summary
      }
      return String(localized: "Its models are gone and macOS won't download them again.")
    }
    if total > 0 { return String(localized: "Its models take \(UISize.of(total)) on this Mac, whether you use them or not.") }
    return String(localized: "Its features are on. RemoveMacAI can turn off the ones you don't use.")
  }
}

struct QuietStatus: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    HStack(spacing: 14) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text("AI models removed. Downloads blocked.").fontWeight(.medium)
        Text("Apple Intelligence is off").font(.callout).foregroundStyle(.secondary)
      }
      Spacer(minLength: 12)
      Button("Change What's Kept On") { model.page = .intelligence }.buttonStyle(RoseLinkStyle())
    }
  }
}

extension View {
  func card() -> some View {
    background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
  }
}

// MARK: - Apple Intelligence

struct IntelligenceView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    Form {
      Section {
        Toggle(isOn: $model.aiOff) {
          VStack(alignment: .leading, spacing: 3) {
            Text("Turn off Apple Intelligence").font(.headline)
            Text("Switches off the features below, deletes their models and stops macOS downloading them again. Turn it back on any time and macOS re-downloads what it needs.")
              .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
        .toggleStyle(.switch)
        if model.aiOff, Catalog.availableFeatures.allSatisfy({ !model.aiKept.contains($0.id) }) {
          Label("Everything below turns off. To turn off only some of it, switch on the features you want to keep.", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(AppStyle.warning).fixedSize(horizontal: false, vertical: true)
        }
        if model.aiOff, Catalog.removesSharedModel(keeping: model.aiKept) {
          Label("Other apps that use Apple's on-device model can't use it after this. To leave it on this Mac, keep a feature that needs it, such as Writing Tools.", systemImage: "info.circle")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      } footer: {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Footer("macOS asks you to install a configuration profile for this, and Undo puts everything back. This part builds on pared by 4evy, which first mapped Apple's asset service and model sets.")
          InfoButton(title: Explain.profile.0, text: Explain.profile.1)
        }
      }

      Section {
        let featureCount = Catalog.availableFeatures.count
        let keptCount = Catalog.availableFeatures.filter { model.aiKept.contains($0.id) }.count
        if model.aiOff, keptCount > 0, keptCount * 2 >= featureCount {
          Label("\(keptCount) of \(featureCount) features are switched on here, so they stay on with their models. Switch off the ones you don't use.", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(AppStyle.warning).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Catalog.availableFeatures, id: \.id) { feature in
          Toggle(isOn: Binding(
            get: { model.aiKept.contains(feature.id) },
            set: { if $0 { model.aiKept.insert(feature.id) } else { model.aiKept.remove(feature.id) } }
          )) {
            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: 6) {
                Text(L(feature.title))
                Text(L(stateText(feature.id))).font(.caption).foregroundStyle(.secondary)
              }
              if let blurb = FeatureBlurbs.text[feature.id] {
                Text(L(blurb)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
              }
            }
          }
          .disabled(!model.aiOff)
        }
      } header: {
        HStack {
          Text("Keep anything you use")
          Spacer()
          if model.aiOff { Text("Switch on to keep").font(.caption).foregroundStyle(.secondary).textCase(nil) }
        }
      } footer: {
        Footer("A kept feature keeps the models it needs, so less space comes back.")
      }

      Section {
        if model.loadingModels {
          HStack { ProgressView().controlSize(.small); Text("Asking Apple's asset service…").foregroundStyle(.secondary) }
        } else if !model.modelsAvailable {
          Text("Apple's asset service didn't answer, so the sizes are unknown.").foregroundStyle(.secondary)
        } else {
          ForEach(Catalog.availableModelSets, id: \.name) { set in
            LabeledContent(L(set.title)) {
              if let bytes = model.modelBytes[set.name] {
                Text(bytes > 0 ? UISize.of(bytes) : L("None")).foregroundStyle(bytes > 0 ? .primary : .secondary)
              } else { Text("Not counted").foregroundStyle(.secondary) }
            }
          }
          let total = model.modelTotal
          LabeledContent("Total") { Text(total.map(UISize.of) ?? L("Not counted")).fontWeight(.semibold) }
          if let kept = model.currentAI, model.hasLeftoverModels {
            HStack {
              if total != nil, let leftover = model.leftoverBytes {
                Text(kept.isEmpty
                  ? "Apple Intelligence is off, but these models are still on disk."
                  : "The features you kept don't need \(UISize.of(leftover)) of these models.")
                  .foregroundStyle(.secondary)
              }
              Spacer()
              Button("Delete Models") { model.deleteLeftoverModels() }
            }
          }
        }
      } header: {
        HStack(spacing: 6) {
          Text("Models on disk")
          InfoButton(title: Explain.models.0, text: Explain.models.1)
        }
      } footer: {
        Footer("macOS deletes the files on its own schedule, so Storage settings can count them for a while after removal.")
      }
    }
    .pageForm("Apple Intelligence")
    .navigationTitle("Apple Intelligence")
  }

  func stateText(_ id: String) -> String {
    switch model.featureStates[id] {
    case .lockedOff?: return "· Off, kept off by the profile"
    case .off?: return "· Off"
    case .on?: return "· On"
    default: return model.loadingModels ? "· Checking…" : ""
    }
  }
}

// MARK: - Tweak groups

struct TweakGroupView: View {
  @Environment(AppModel.self) private var model
  let group: TweakGroup

  var tweaks: [Tweak] { Tweaks.all.filter { $0.group == group } }
  var graphTweak: Tweak? { tweaks.first { $0.id == KnowledgeGraph.key && $0.supported } }

  var body: some View {
    Form {
      if let graphTweak {
        Section { KnowledgeGraphPrivacyRow(tweak: graphTweak) }
      }

      Section {
        ForEach(tweaks.filter { $0.id != graphTweak?.id }) { TweakRow(tweak: $0) }
      } header: {
        Text(group == .privacy ? L("Each switch selects the action beside it. Review changes before applying them.") : L(group.summary)).font(.body).foregroundStyle(.secondary).textCase(nil)
      } footer: {
        if tweaks.contains(where: \.inProfile) {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Footer("Settings with a lock are kept in place by the RemoveMacAI profile, which you install in System Settings.")
            InfoButton(title: Explain.locked.0, text: Explain.locked.1)
          }
        }
      }
    }
    .pageForm(group.title)
    .navigationTitle(L(group.title))
    .toolbar {
      ToolbarItem {
        Menu {
          Button("Select All") { for t in tweaks where t.supported { model.toggle(t, true) } }
          Button("Select Recommended") {
            for t in tweaks {
              let recommended = t.presets.contains(.recommended)
              if model.state(t) == .partial && !recommended {
                model.leave(t)
              } else {
                model.toggle(t, recommended || model.state(t) == .applied)
              }
            }
          }
          Button("Deselect All") { for t in tweaks { model.toggle(t, false) } }
        } label: {
          Label("Select", systemImage: "checklist")
        }
      }
    }
  }
}

struct TweakRow: View {
  @Environment(AppModel.self) private var model
  let tweak: Tweak

  var body: some View {
    let state = model.state(tweak)
    let wanted = model.isOn(tweak)
    Toggle(isOn: Binding(get: { wanted }, set: { model.toggle(tweak, $0) })) {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(L(tweak.title))
          if tweak.inProfile {
            Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
              .help("Kept in place by the RemoveMacAI profile")
          }
          if let note = pendingNote(state: state, wanted: wanted, undoes: model.undoes(tweak)) {
            Text(L(note)).font(.caption.weight(.medium)).foregroundStyle(.tint)
          }
        }
        Text(L(tweak.detail)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let caveat = tweak.caveat {
          Label(L(caveat), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(AppStyle.warning)
        }
        if state == .managed {
          Text("Managed by another profile on this Mac.").font(.caption).foregroundStyle(.secondary)
        } else if state == .unsupported {
          Text("Needs macOS \(tweak.since.0).\(tweak.since.1) or newer.").font(.caption).foregroundStyle(.secondary)
        } else if state == .partial {
          Text("Partly applied. It stays as it is unless you switch it.").font(.caption).foregroundStyle(.secondary)
        }
      }
      .padding(.vertical, 2)
    }
    .toggleStyle(.switch)
    .disabled(state == .managed || state == .unsupported)
  }

  func pendingNote(state: TweakState, wanted: Bool, undoes: Bool) -> String? {
    if wanted && state != .applied { return "Applies on review" }
    if undoes { return "Undoes on review" }
    return nil
  }
}

// MARK: - Background items

struct BackgroundView: View {
  @Environment(AppModel.self) private var model
  @State private var trashing: BackgroundItem?

  var body: some View {
    Form {
      Section {
        if model.background.isEmpty {
          Text("No background items from other apps.").foregroundStyle(.secondary)
        }
        ForEach(model.background) { item in
          HStack(spacing: 10) {
            Toggle(isOn: Binding(
              get: { !model.backgroundOff.contains(item.id) },
              set: { model.setBackground(item, off: !$0) }
            )) {
              VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                  Text(item.owner)
                  if item.system {
                    Text("All users").font(.caption2.weight(.medium)).padding(.horizontal, 5).padding(.vertical, 1)
                      .background(Capsule().fill(.quaternary))
                  }
                }
                Text(item.label).font(.caption.monospaced()).foregroundStyle(.secondary)
                Text(item.program).font(.caption2.monospaced()).foregroundStyle(.secondary)
                  .lineLimit(1).truncationMode(.middle)
                if model.backgroundLeftovers.contains(item.id) {
                  Label("What it runs is gone, so it's left over from a deleted app.", systemImage: "questionmark.folder").font(.caption).foregroundStyle(.secondary)
                } else if item.warning != nil {
                  Label(String(localized: "Not an updater. Turning it off can stop \(item.owner) working."), systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(AppStyle.warning)
                }
              }
            }
            .toggleStyle(.switch)
            if model.backgroundLeftovers.contains(item.id) {
              Button { trashing = item } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Move to Trash").accessibilityLabel("Move to Trash")
            }
          }
          .disabled(model.backgroundBusy)
        }
      } header: {
        Text("Updaters, helpers and agents other apps installed. They run whether or not their app is open. Switching one off takes effect at once. Updaters are safe to switch off; a helper can be what makes its app work, such as a VPN or Docker.")
          .font(.body).foregroundStyle(.secondary).textCase(nil)
      } footer: {
        Footer("Items marked All users ask for your password. Apple's own background services are protected by System Integrity Protection, so RemoveMacAI leaves them alone.")
      }
    }
    .pageForm("Background Items")
    .navigationTitle("Background Items")
    .confirmationDialog(
      "Move this leftover background item to the Trash?",
      isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }),
      presenting: trashing
    ) { item in
      Button("Move to Trash") { model.trashBackground(item) }
    } message: { item in
      Text(String(localized: "\(item.label) runs something that is no longer on this Mac. It goes to the Trash, so you can drag it back to restore it. Items marked All users ask for your password."))
    }
    .toolbar {
      ToolbarItem {
        Button { model.loadBackground() } label: { Label("Reload", systemImage: "arrow.clockwise") }
      }
    }
  }
}

// MARK: - Storage

struct StorageView: View {
  @Environment(AppModel.self) private var model
  @State private var confirming = false

  /// Selected items that are deleted right away instead of going to the Trash.
  var permanentChosen: [String] {
    model.storage.filter { model.storageChosen.contains($0.id) && $0.permanent }.map(\.title)
  }

  var body: some View {
    Form {
      if !model.scanned {
        Section {
          Text("Find space you can get back").font(.headline)
          Text("Looks for old installers, aerial videos, Xcode leftovers, app caches and Time Machine snapshots. Nothing moves until you choose.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          if model.scanning { ProgressView() } else { Button("Scan") { model.scan() }.buttonStyle(PrimaryActionStyle()) }
        }
      } else {
        if model.storage.isEmpty { Text("Nothing to clean up.").foregroundStyle(.secondary) }
        Section("Moves to Trash") {
          ForEach(model.storage.filter { !$0.permanent }) { storageRow($0) }
        }
        if model.storage.contains(where: \.permanent) {
          Section {
            ForEach(model.storage.filter(\.permanent)) { storageRow($0) }
          } header: {
            Label("Deletes immediately", systemImage: "exclamationmark.triangle")
          } footer: {
            Footer("Files go to the Trash, so they aren't gone until you empty it. Simulators and snapshots are deleted right away.")
          }
        }
        if let message = model.cleanMessage {
          Section {
            Text(message).foregroundStyle(.secondary).textSelection(.enabled)
            if model.cleanThanks && !model.proState.on() {
              Link("Sponsor on GitHub", destination: URL(string: "https://github.com/sponsors/omlahore")!)
          .buttonStyle(RoseLinkStyle())
            }
            if model.cleanProtected {
              Text("macOS kept some files out of reach. Full Disk Access can let RemoveMacAI move them.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
              FullDiskAccessButton()
            }
          }
        }
      }
    }
    .pageForm(model.scanned ? "Choose what to remove" : "Storage")
    .navigationTitle("Storage")
    .toolbar {
      ToolbarItem {
        if model.scanning { ProgressView().controlSize(.small) }
        else { Button("Scan Again") { model.scan() }.disabled(model.cleaning) }
      }
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if model.scanned {
        HStack(spacing: 16) {
          Text(model.storageChosen.isEmpty ? "Nothing selected" : "Selected: \(model.chosenSummary)").monospacedDigit()
          Spacer()
          if model.cleaning { ProgressView().controlSize(.small) }
          Button(permanentChosen.isEmpty ? "Move to Trash…" : "Remove…") { confirming = true }
            .buttonStyle(PrimaryActionStyle())
            .disabled(model.storageChosen.isEmpty || model.cleaning)
        }
        .padding(.horizontal, 36).padding(.vertical, 20).frame(maxWidth: 920).frame(maxWidth: .infinity)
        .background(.bar).overlay(alignment: .top) { Divider() }
      }
    }
    .confirmationDialog(
      permanentChosen.isEmpty ? "Move the selected items to the Trash?" : "Remove the selected items?",
      isPresented: $confirming
    ) {
      Button(permanentChosen.isEmpty ? "Move to Trash" : "Remove") { model.clean() }
    } message: {
      Text(String(localized: "About \(model.chosenSummary). Items only an administrator can move ask for your password.")
        + (permanentChosen.isEmpty ? "" : " " + String(localized: "\(permanentChosen.map(L).joined(separator: L(" and "))) are deleted right away, not moved to the Trash.")))
    }
  }

  func storageRow(_ item: StorageItem) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Toggle(isOn: Binding(
        get: { model.storageChosen.contains(item.id) },
        set: { if $0 { model.storageChosen.insert(item.id) } else { model.storageChosen.remove(item.id) } }
      )) {
        VStack(alignment: .leading, spacing: 4) {
          Text(L(item.title)).fontWeight(.medium)
          Text(L(item.detail)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          if let caveat = item.caveat {
            Label(localizedMessage(caveat), systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      .toggleStyle(.checkbox).disabled(model.cleaning)
      Spacer(minLength: 8)
      Text(item.kind == .snapshots
        ? (item.count == 1 ? L("1 snapshot") : String(localized: "\(item.count) snapshots"))
        : UISize.of(item.bytes)).monospacedDigit().fixedSize()
    }.padding(.vertical, 4)
  }
}

// MARK: - Undo

struct ChangesView: View {
  @Environment(AppModel.self) private var model
  @State private var confirming = false

  var body: some View {
    Form {
      Section("Profile") {
        if model.snapshot.profile.on {
          LabeledContent("RemoveMacAI profile", value: L("Installed"))
          if model.currentAI != nil { Label("Apple Intelligence off", systemImage: "apple.intelligence") }
          ForEach(model.snapshot.profile.tweaks.sorted(), id: \.self) { id in
            Label(Tweaks.tweak(id).map { L($0.title) } ?? id, systemImage: "lock.fill")
          }
        } else {
          Text("Not installed.").foregroundStyle(.secondary)
        }
      }
      Section("Other changes") {
        let entries = model.journal.entries.sorted { $0.value.date > $1.value.date }
        if entries.isEmpty {
          Text("None.").foregroundStyle(.secondary)
        }
        ForEach(entries, id: \.key) { key, entry in
          LabeledContent {
            Text(entry.date, style: .date).foregroundStyle(.secondary)
          } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(title(entry.tweak))
              Text(key).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
          }
        }
      }
    }
    .pageForm("Undo")
    .safeAreaInset(edge: .bottom, spacing: 0) {
      HStack(spacing: 16) {
        Text("Puts every setting back as it was before RemoveMacAI changed it, and removes the profile.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer()
        Button("Undo Everything…", role: .destructive) { confirming = true }
          .buttonStyle(PrimaryActionStyle())
          .disabled(!model.snapshot.profile.on && model.journal.entries.isEmpty)
      }.padding(20).frame(maxWidth: 920).frame(maxWidth: .infinity).background(.bar)
    }
    .navigationTitle("Undo")
    .confirmationDialog("Undo everything RemoveMacAI changed?", isPresented: $confirming) {
      Button("Undo Everything", role: .destructive) { model.undoEverything() }
    } message: {
      Text("macOS asks you to remove the profile in System Settings. Deleted models download again when a feature needs them, and files in the Trash stay there.")
    }
  }

  func title(_ id: String) -> String {
    if let t = Tweaks.tweak(id) { return L(t.title) }
    if let item = model.background.first(where: { $0.id == id }) { return String(localized: "Background item: \(item.owner)") }
    return id
  }
}

struct Footer: View {
  let text: LocalizedStringKey
  init(_ text: LocalizedStringKey) { self.text = text }

  var body: some View {
    Text(text)
      .font(.callout)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// What each Apple Intelligence feature does, in a line, so people know what
/// they keep or lose.
enum FeatureBlurbs {
  static let text: [String: String] = [
    "siri": "The voice assistant. Keeping it also keeps Apple's large on-device model.",
    "chatgpt": "Lets Siri and Writing Tools hand requests to ChatGPT.",
    "writing-tools": "Rewrites, proofreads and summarizes text you select.",
    "genmoji": "Makes new emoji from a description.",
    "image-playground": "Generates pictures from a prompt.",
    "mail": "Summarizes emails and suggests replies in Mail.",
    "notification-summaries": "Condenses a stack of notifications into one line.",
    "messages-summaries": "Summarizes long conversations in Messages.",
    "safari-summaries": "Summarizes web pages in Safari.",
    "notes-summaries": "Summarizes recordings and transcripts in Notes.",
    "inline-predictions": "Suggests the rest of a word or sentence as you type.",
    "spatial-photos": "Turns flat photos into 3D spatial scenes.",
    "photos-clean-up": "Removes objects from photos in Photos.",
    "xcode-completion": "Predicts code as you type in Xcode.",
  ]
}
