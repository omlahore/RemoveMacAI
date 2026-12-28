import AppKit
import Observation
import SwiftUI

enum Page: Hashable {
  case overview, graph, saved, intelligence, group(TweakGroup), background, storage, changes, pro

  var title: String {
    switch self {
    case .overview: return "Overview"
    case .graph: return "Knowledge Graph"
    case .saved: return "Saved About You"
    case .intelligence: return "Apple Intelligence"
    case .group(let g): return g.title
    case .background: return "Background Items"
    case .storage: return "Storage"
    case .changes: return "Undo"
    case .pro: return "RemoveMacAI Pro"
    }
  }

  var symbol: String {
    switch self {
    case .overview: return "gauge.with.dots.needle.33percent"
    case .graph: return "rectangle.stack"
    case .saved: return "person.text.rectangle"
    case .intelligence: return "apple.intelligence"
    case .group(let g): return g.symbol
    case .background: return "gearshape.2"
    case .storage: return "internaldrive"
    case .changes: return "arrow.uturn.backward"
    case .pro: return "star.circle"
    }
  }
}

/// What the app is doing after Apply.
enum RunState: Equatable {
  case working(String)
  case approveProfile(remove: Bool)
  case finished(problems: [String], freed: Int64?)

  var blocksDismissal: Bool {
    if case .finished = self { return false }
    return true
  }
}

@MainActor @Observable
final class AppModel {
  var page: Page? = .overview
  var sampleGraph: GraphInfo?
  var sampleSaved: SavedProfile.Report? { didSet { sampleSavedID += 1 } }
  private(set) var sampleSavedID = 0
  var samplePro: Pro.State?
  var sampleUpdatesAsked = true
  var cachedPro = Pro.State()
  var proState: Pro.State { samplePro ?? cachedPro }

  // What the Mac looks like now.
  var snapshot = Snapshot(profile: .init(), disabledServices: [], dockApps: [], knowledgeGraph: .notApplied)
  var featureStates: [String: FeatureState] = [:]
  var modelBytes: [String: Int64] = [:]
  var uncountedModelsOnDisk: Set<String> = []
  var diskCapacity: Int64?
  var modelsAvailable = true
  var loadingModels = true
  var journal = Engine.Journal()

  // What the person wants.
  var wanted: Set<String> = []
  /// Tweaks the person switched, so a partly applied one is only undone on request.
  var touched: Set<String> = []
  var aiOff = false
  var aiKept: Set<String> = []

  var background: [BackgroundItem] = []
  var backgroundOff: Set<String> = []
  var backgroundLeftovers: Set<String> = []
  var backgroundBusy = false

  var storage: [StorageItem] = []
  var storageChosen: Set<String> = []
  var scanning = false
  var scanned = false
  var cleaning = false
  var cleanMessage: String?
  var cleanProtected = false
  /// A clean-up that got space back with no problems, so the page can mention sponsoring.
  var cleanThanks = false

  var reviewing = false
  var run: RunState?
  private(set) var cancelWait = false

  var showingWelcome = false
  var welcomePage = 0
  static let welcomeSeenKey = "WelcomeSeen"

  /// Everything past Apple Intelligence stays out of the way until it's asked for.
  var showMoreTools = false
  static let moreToolsKey = "ShowMoreTools"

  static weak var shared: AppModel?

  var updateReset: [Tweak] = []

  init() {
    if SampleMode.active {
      samplePro = Pro.State()
      sampleGraph = .init(status: .denied)
      states = Dictionary(uniqueKeysWithValues: Tweaks.all.map { ($0.id, TweakState.notApplied) })
      AppModel.shared = self
      return
    }
    reload(resetChoices: true)
    AppModel.shared = self
    if !UserDefaults.standard.bool(forKey: Self.welcomeSeenKey) { showingWelcome = true }
    showMoreTools = UserDefaults.standard.object(forKey: Self.moreToolsKey) as? Bool
      ?? (!journal.entries.isEmpty || !snapshot.profile.tweaks.isEmpty)
  }

  func setMoreTools(_ on: Bool) {
    showMoreTools = on
    if !SampleMode.active { UserDefaults.standard.set(on, forKey: Self.moreToolsKey) }
    if !on, let page, page != .overview, page != .graph, page != .saved, page != .intelligence, page != .changes, page != .pro { self.page = .overview }
  }

  private var weeklyUpdatesEnabled = SampleMode.active ? false : Updates.weekly
  private(set) var changingWeeklyUpdates = false
  var weeklyUpdates: Bool {
    get { weeklyUpdatesEnabled }
    set {
      guard !SampleMode.active, !changingWeeklyUpdates else { return }
      changingWeeklyUpdates = true
      Task.detached {
        let problem = Updates.setWeekly(newValue)
        let enabled = Updates.weekly
        await MainActor.run {
          self.weeklyUpdatesEnabled = enabled
          self.changingWeeklyUpdates = false
          if problem == nil && enabled { UserDefaults.standard.set(true, forKey: "UpdatesAsked") }
          if let problem {
            let alert = NSAlert()
            alert.messageText = String(localized: "RemoveMacAI couldn't check for updates.")
            alert.informativeText = problem
            alert.runModal()
          }
        }
      }
    }
  }

  func openWelcome() {
    welcomePage = 0
    showingWelcome = true
  }

  func closeWelcome() {
    showingWelcome = false
    if !SampleMode.active { UserDefaults.standard.set(true, forKey: Self.welcomeSeenKey) }
  }

  // MARK: reading

  var currentAI: Set<String>? { snapshot.profile.on && snapshot.profile.ai ? snapshot.profile.kept : nil }
  var targetAI: Set<String>? { aiOff ? aiKept : nil }

  /// Each tweak's state, read once per reload; the views ask for it on every redraw.
  var states: [String: TweakState] = [:]

  private var reloadGeneration = 0
  private(set) var reloading = false
  private(set) var loaded = SampleMode.active

  func reload(resetChoices: Bool) {
    guard !SampleMode.active else { return }
    reloadGeneration += 1
    let generation = reloadGeneration
    let graphState = states[KnowledgeGraph.key] ?? .notApplied
    reloading = true
    Task {
      let result = await Task.detached(priority: .userInitiated) {
        let journal = Engine.loadJournal()
        let snapshot = Snapshot(knowledgeGraph: graphState)
        let states = Dictionary(uniqueKeysWithValues: Tweaks.all.map { ($0.id, snapshot.state($0)) })
        let disk = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey]).volumeTotalCapacity
        return (journal, snapshot, states, Pro.load(), disk.map(Int64.init))
      }.value
      guard generation == reloadGeneration else { return }
      (journal, snapshot, states, cachedPro, diskCapacity) = result
      reloading = false
      loaded = true
      if resetChoices {
        wanted = Set(states.filter { $0.value == .applied }.map(\.key))
        touched = []
        aiOff = currentAI != nil
        aiKept = snapshot.profile.ai ? snapshot.profile.kept : []
      }
      if UserDefaults.standard.object(forKey: Self.moreToolsKey) == nil {
        showMoreTools = !journal.entries.isEmpty || !snapshot.profile.tweaks.isEmpty
      }
      checkUpdateReset()
      loadBackground()
      loadModels(generation: generation)
      loadKnowledgeGraph()
    }
  }

  private var graphReads = 0

  func loadKnowledgeGraph() {
    guard !SampleMode.active else { return }
    let tweak = Tweaks.tweak(KnowledgeGraph.key)
    let supported = tweak?.supported == true
    graphReads += 1
    let read = graphReads
    Task {
      let result = await Task.detached {
        let journal = Engine.loadJournal()
        let state = supported ? KnowledgeGraph.state(journaled: journal.entries[KnowledgeGraph.key] != nil) : nil
        return (state, journal, Pro.load())
      }.value
      guard read == graphReads else { return }
      journal = result.1
      cachedPro = result.2
      guard let state = result.0, let tweak else { return }
      snapshot.knowledgeGraph = state
      states[tweak.id] = state
      if !touched.contains(tweak.id) {
        if state == .applied { wanted.insert(tweak.id) } else { wanted.remove(tweak.id) }
      }
    }
  }

  private func loadModels(generation: Int) {
    guard !SampleMode.active else { return }
    loadingModels = true
    Task.detached(priority: .userInitiated) {
      let available = Models.available()
      var bytes: [String: Int64] = [:]
      if available {
        for set in Catalog.availableModelSets { if let b = Models.bytes(set.name) { bytes[set.name] = b } }
      }
      let states = Dictionary(uniqueKeysWithValues: Catalog.availableFeatures.map { ($0.id, Settings.state($0)) })
      let sizes = bytes
      let uncounted = Set(Catalog.availableModelSets.map(\.name).filter {
        available && sizes[$0] == nil && Models.present($0)
      })
      await MainActor.run {
        guard generation == self.reloadGeneration else { return }
        self.modelsAvailable = available
        self.modelBytes = sizes
        self.uncountedModelsOnDisk = uncounted
        self.featureStates = states
        self.loadingModels = false
      }
    }
  }

  var modelTotal: Int64? { modelBytes(Catalog.availableModelSets.map(\.name)) }

  /// As in Plan.make, unchanged choices leave any earlier leftovers alone.
  func plannedModelBytes(keeping kept: Set<String>) -> Int64? {
    guard !loadingModels, modelsAvailable else { return nil }
    guard snapshot.profile.contents?.ai != kept else { return 0 }
    return modelBytes(Catalog.setsToRemove(keeping: kept))
  }

  /// A missing size need not hide a model the asset service or its folder still reports.
  var hasLeftoverModels: Bool {
    guard !loadingModels, modelsAvailable else { return false }
    return snapshot.profile.removableModels.contains {
      (modelBytes[$0] ?? 0) > 0 || uncountedModelsOnDisk.contains($0)
    }
  }

  /// Count exactly the candidates used by the leftover deletion controls.
  var leftoverBytes: Int64? { modelBytes(snapshot.profile.removableModels) }

  /// Sum the sizes of the model sets required by kept features, counting shared sets once.
  var keptModelBytes: Int64? {
    guard let kept = currentAI else { return 0 }
    let needed = Set(Catalog.availableFeatures.filter { kept.contains($0.id) }.flatMap(\.modelSets))
    return modelBytes(Array(needed))
  }

  var unusedModelsBlocked: Bool {
    guard let kept = currentAI else { return false }
    return snapshot.profile.removableModels == Catalog.setsToRemove(keeping: kept)
  }

  /// The size of these sets, or nil for a missing reading or overflow.
  func modelBytes(_ sets: [String]) -> Int64? { Models.total(sets, read: { self.modelBytes[$0] }) }

  func loadBackground() {
    guard !SampleMode.active else { return }
    Task.detached(priority: .userInitiated) {
      let items = BackgroundItems.scan()
      let labels = BackgroundItems.disabledLabels()
      let off = Set(items.filter { BackgroundItems.isDisabled($0, labels) }.map(\.id))
      let leftovers = Set(items.filter(\.isLeftover).map(\.id))
      await MainActor.run {
        self.background = items
        self.backgroundOff = off
        self.backgroundLeftovers = leftovers
      }
    }
  }

  func state(_ tweak: Tweak) -> TweakState { states[tweak.id] ?? (tweak.supported ? .notApplied : .unsupported) }

  func isOn(_ tweak: Tweak) -> Bool { wanted.contains(tweak.id) }

  func toggle(_ tweak: Tweak, _ on: Bool) {
    guard !on || tweak.changes != [.knowledgeGraph] || proState.on() else { return }
    guard wanted.contains(tweak.id) != on else { return }
    touched.insert(tweak.id)
    if on { wanted.insert(tweak.id) } else { wanted.remove(tweak.id) }
  }

  /// Drops any choice made for the tweak, so it stays as it is on the Mac.
  func leave(_ tweak: Tweak) {
    wanted.remove(tweak.id)
    touched.remove(tweak.id)
  }

  /// Whether leaving the tweak unwanted undoes it.
  func undoes(_ tweak: Tweak) -> Bool {
    let s = state(tweak)
    guard !wanted.contains(tweak.id), s != .notApplied, s != .managed, s != .unsupported else { return false }
    return s != .partial || touched.contains(tweak.id)
  }

  func choose(_ preset: Preset) {
    wanted.formUnion(Tweaks.preset(preset).filter { $0.changes != [.knowledgeGraph] || proState.on() }.map(\.id))
    aiOff = true
  }

  func chooseAppleIntelligence() {
    aiOff = true
    aiKept = []
  }

  var appliedCount: Int { states.values.filter { $0 == .applied }.count }
  /// Changes when the knowledge graph views should count again.
  var graphRefresh: [String] { [String(appliedCount), String(describing: states[KnowledgeGraph.key]), String(run == nil), String(describing: sampleGraph)] }
  var availableCount: Int { Tweaks.all.filter { let s = state($0); return s != .unsupported && s != .managed }.count }

  /// Tweaks whose wanted state differs from the Mac.
  var pendingTweaks: [(tweak: Tweak, apply: Bool)] {
    Tweaks.all.compactMap { t in
      let s = state(t)
      guard s != .managed && s != .unsupported else { return nil }
      if wanted.contains(t.id) && s != .applied { return (t, true) }
      if undoes(t) { return (t, false) }
      return nil
    }
  }

  var aiPending: Bool { targetAI != currentAI }
  var pendingCount: Int { pendingTweaks.count + (aiPending ? 1 : 0) }

  func pending(in group: TweakGroup) -> Int { pendingTweaks.filter { $0.tweak.group == group }.count }

  /// Switches on in a group, out of the ones that can change, for the sidebar.
  func switchedOn(in group: TweakGroup) -> (on: Int, total: Int) {
    let tweaks = Tweaks.all.filter { $0.group == group && state($0) != .unsupported && state($0) != .managed }
    return (tweaks.filter { wanted.contains($0.id) }.count, tweaks.count)
  }

  func checkUpdateReset() {
    guard !SampleMode.active else { return }
    let current = states
    Task {
      updateReset = await Task.detached {
        Pro.resetByUpdate { current[$0.id] ?? .notApplied }
      }.value
    }
  }

  func putBackUpdateReset() {
    updateReset.forEach { toggle($0, true) }
    updateReset = []
    DispatchQueue.main.async { self.reviewing = true }
  }

  func discard() { reload(resetChoices: true) }

  func installNewProfile() {
    if pendingCount == 0 { apply() } else { reviewing = true }
  }


  // MARK: applying

  func apply() {
    guard !SampleMode.active else { return }
    let wanted = wanted, ai = targetAI, undo = touched, snapshot = snapshot
    reviewing = false
    run = .working("Changing settings")
    cancelWait = false
    Task.detached(priority: .userInitiated) {
      let plan = Plan.make(wanted: wanted, ai: ai, undo: undo, snapshot: snapshot)
      if await self.finishCancellation() { return }
      var problems = Engine.runLocal(plan)
      if await self.finishCancellation(problems) { return }
      if Engine.journalBlocked != nil {
        let outcome = RunState.finished(problems: problems, freed: nil)
        await MainActor.run {
          self.run = outcome
          self.reload(resetChoices: true)
        }
        return
      }
      var freed: Int64? = nil
      var approved = true
      if let target = plan.profile {
        if !target.isEmpty {
          do { try Profile.present(target) } catch {
            problems.append(String(localized: "Could not write the profile: \(String(describing: error))"))
            let outcome = RunState.finished(problems: problems, freed: nil)
            await MainActor.run {
              self.run = outcome
              self.reload(resetChoices: true)
            }
            return
          }
          try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        await MainActor.run {
          self.run = .approveProfile(remove: target.isEmpty)
          Commands.openProfileSettings()
        }
        approved = await self.waitFor { target.isEmpty ? !Profile.installed().on : Profile.matches(target) }
        if !approved {
          problems.append(
            target.isEmpty
              ? String(localized: "The profile is still installed. Remove RemoveMacAI in System Settings > General > Device Management.")
              : String(localized: "The profile wasn't approved, so the locked settings and Apple Intelligence didn't change."))
        }
      }
      if await self.finishCancellation(problems) { return }
      // Models only go once the profile blocks their download.
      if approved && !plan.models.isEmpty && Profile.installed().ai
        && plan.profile.map({ Profile.matches($0) }) != false {
        await MainActor.run { self.run = .working("Deleting Apple Intelligence models") }
        let result = Self.deleteModels(plan.models)
        problems += result.problems
        freed = result.freed
      }
      let outcome = RunState.finished(problems: problems, freed: freed)
      await MainActor.run {
        self.run = outcome
        self.reload(resetChoices: true)
      }
    }
  }

  nonisolated static func deleteModels(_ sets: [String]) -> (problems: [String], freed: Int64?) {
    guard Models.available() else { return ([String(localized: "Apple's asset service didn't answer, so the models stay for now.")], nil) }
    var problems: [String] = []
    var removing = sets
    do {
      let split = try Models.matching(sets)
      removing = split.matched
      problems += split.skipped.map { String(localized: "\(L(Catalog.modelSet($0.0)?.title ?? $0.0)) stayed: \(L($0.1))") }
    } catch { return (["\(error)"], nil) }
    let before = Models.total(removing)
    do {
      let result = try Commands.removeModels(removing, before: before)
      problems += result.failures.map { "\(L(Catalog.modelSet($0.0)?.title ?? $0.0)): \(L($0.1))" }
      if !result.verified { problems.append(String(localized: "Removal couldn't be confirmed yet. Check again in a minute.")) }
      return (problems, result.deletedBytes)
    } catch {
      return (problems + ["\(error)"], nil)
    }
  }

  /// Polls until the condition holds, Cancel is pressed, or ten minutes pass.
  nonisolated func waitFor(_ condition: @escaping () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(600)
    while Date() < deadline {
      if condition() { return true }
      if await MainActor.run(body: { self.cancelWait }) { return false }
      try? await Task.sleep(nanoseconds: 700_000_000)
    }
    return false
  }

  func cancel() { cancelWait = true }

  private func finishCancellation(_ problems: [String] = []) -> Bool {
    guard cancelWait else { return false }
    run = .finished(problems: problems + [L("Cancelled. Completed changes remain. Use Undo to restore settings.")], freed: nil)
    reload(resetChoices: true)
    return true
  }

  /// Deletes models left on disk while Apple Intelligence is already off.
  func deleteLeftoverModels() {
    guard !SampleMode.active else { return }
    let candidates = snapshot.profile.removableModels
    guard !candidates.isEmpty else { return }
    cancelWait = false
    run = .working("Deleting Apple Intelligence models")
    Task.detached(priority: .userInitiated) {
      if await self.finishCancellation() { return }
      // The snapshot limits the selection. Each reset checks the live profile again.
      let sets = candidates.filter { Models.present($0) }
      let result = Self.deleteModels(sets)
      let outcome = RunState.finished(problems: result.problems, freed: result.freed)
      await MainActor.run {
        self.run = outcome
        self.reload(resetChoices: false)
      }
    }
  }

  func dismissRun() { run = nil }

  // MARK: undo

  func undoEverything() {
    guard !SampleMode.active else { return }
    run = .working("Undoing changes")
    cancelWait = false
    Task.detached(priority: .userInitiated) {
      var problems = Engine.revertAll()
      if await self.finishCancellation(problems) { return }
      if Profile.installed().on {
        await MainActor.run {
          self.run = .approveProfile(remove: true)
          Commands.openProfileSettings()
        }
        if !(await self.waitFor { !Profile.installed().on }) {
          problems.append(String(localized: "The profile is still installed. Remove RemoveMacAI in System Settings > General > Device Management."))
        }
      }
      let outcome = RunState.finished(problems: problems, freed: nil)
      await MainActor.run {
        self.run = outcome
        self.reload(resetChoices: true)
      }
    }
  }

  // MARK: background items

  func trashBackground(_ item: BackgroundItem) {
    guard !SampleMode.active else { return }
    backgroundBusy = true
    Task.detached(priority: .userInitiated) {
      let problems = BackgroundItems.trash([item])
      await MainActor.run {
        self.backgroundBusy = false
        self.loadBackground()
        self.journal = Engine.loadJournal()
        if !problems.isEmpty { self.run = .finished(problems: problems, freed: nil) }
      }
    }
  }

  func setBackground(_ item: BackgroundItem, off: Bool) {
    guard !SampleMode.active else { return }
    backgroundBusy = true
    Task.detached(priority: .userInitiated) {
      let problems = BackgroundItems.set([item], disabled: off)
      await MainActor.run {
        self.backgroundBusy = false
        self.loadBackground()
        self.journal = Engine.loadJournal()
        if !problems.isEmpty { self.run = .finished(problems: problems, freed: nil) }
      }
    }
  }

  // MARK: storage

  func scan() {
    guard !SampleMode.active else { return }
    scanning = true
    cleanMessage = nil
    cleanProtected = false
    cleanThanks = false
    Task.detached(priority: .userInitiated) {
      let items = Storage.scan()
      await MainActor.run {
        self.storage = items
        self.storageChosen = Set(items.filter { ["derived-data", "installers", "ios-firmware", "simulators"].contains($0.id) }.map(\.id))
        self.scanning = false
        self.scanned = true
      }
    }
  }

  var chosenSummary: String { StorageSelection.summary(storage.filter { storageChosen.contains($0.id) }) }

  var chosenBytes: Int64 { storage.filter { storageChosen.contains($0.id) }.reduce(0) { $0 + $1.bytes } }

  func clean() {
    guard !SampleMode.active else { return }
    let chosen = storage.filter { storageChosen.contains($0.id) }
    cleaning = true
    Task.detached(priority: .userInitiated) {
      let result = Storage.clean(chosen)
      let items = Storage.scan()
      var parts: [String] = []
      if result.movedBytes > 0 { parts.append(String(localized: "Moved \(UISize.of(result.movedBytes)) to the Trash. Empty the Trash to free the space.")) }
      let permanent = chosen.filter(\.permanent)
      if !permanent.isEmpty && result.problems.isEmpty {
        parts.append(String(localized: "Deleted \(permanent.map { L($0.title) }.joined(separator: L(" and ")))."))
      }
      var message = parts.joined(separator: " ")
      if result.protected > 0 {
        message += " " + (result.protected == 1
          ? String(localized: "1 item macOS protects stayed where it was.")
          : String(localized: "\(result.protected) items macOS protects stayed where they were."))
      }
      if !result.problems.isEmpty { message += "\n" + result.problems.joined(separator: "\n") }
      let finalMessage = message
      let thanks = result.problems.isEmpty && result.protected == 0 && (result.movedBytes > 0 || !permanent.isEmpty)
      await MainActor.run {
        self.cleaning = false
        self.storage = items
        self.storageChosen = []
        self.cleanMessage = finalMessage
        self.cleanProtected = result.protected > 0
        self.cleanThanks = thanks
      }
    }
  }
}
