import Foundation

enum TweakState: Equatable {
  case applied, notApplied, partial
  /// Another profile (usually an MDM) controls the setting.
  case managed
  /// This version of macOS doesn't have the setting.
  case unsupported
}

/// What the Mac looks like right now, read once per refresh.
struct Snapshot {
  var profile = Profile.installed()
  var disabledServices = Engine.disabledServices()
  var dockApps = Engine.dockApps()
  var knowledgeGraph: TweakState?

  func state(_ tweak: Tweak) -> TweakState {
    guard tweak.supported else { return .unsupported }
    if tweak.changes.contains(where: { managedElsewhere($0, tweak) }) { return .managed }
    if tweak.changes == [.musicLaunches] { return MusicLaunch.state(disabled: disabledServices) }
    if tweak.changes == [.knowledgeGraph] { return knowledgeGraph ?? KnowledgeGraph.state() }
    let done = tweak.changes.filter(applied).count
    return done == tweak.changes.count ? .applied : done == 0 ? .notApplied : .partial
  }

  func applied(_ change: Change) -> Bool {
    switch change {
    case .restriction(let key):
      return Prefs.isForced("com.apple.applicationaccess", key)
        && PlistValue.bool(false).matches(Prefs.read("com.apple.applicationaccess", key))
    case .forced(let domain, let key, let value):
      return Prefs.isForced(domain, key) && value.matches(Prefs.read(domain, key))
    case .pref(let domain, let key, let value, let host):
      return value.matches(Prefs.read(domain, key, currentHost: host))
    case .service(let label):
      return disabledServices.contains(label)
    case .musicLaunches:
      return MusicLaunch.state(disabled: disabledServices) == .applied
    case .dockRemove(let ids):
      return dockApps.isDisjoint(with: ids)
    case .showLibrary:
      return !Engine.libraryHidden()
    case .knowledgeGraph:
      return (knowledgeGraph ?? KnowledgeGraph.state()) == .applied
    }
  }

  /// A setting forced by something other than our profile can't be changed here.
  func managedElsewhere(_ change: Change, _ tweak: Tweak) -> Bool {
    let ours = profile.on && profile.tweaks.contains(tweak.id)
    switch change {
    case .restriction(let key): return !ours && Prefs.isForced("com.apple.applicationaccess", key)
    case .forced(let domain, let key, _): return !ours && Prefs.isForced(domain, key)
    case .pref(let domain, let key, _, _): return Prefs.isForced(domain, key)
    default: return false
    }
  }

  var appliedTweaks: Set<String> { Set(Tweaks.all.filter { state($0) == .applied }.map(\.id)) }
}

/// Everything one press of Apply does.
struct Plan {
  var apply: [Tweak] = []
  var revert: [Tweak] = []
  /// The profile to install, when it has to change. An empty one means remove it.
  var profile: Profile.Contents?
  /// Model sets to remove once the profile is in place.
  var models: [String] = []

  var isEmpty: Bool { apply.isEmpty && revert.isEmpty && profile == nil && models.isEmpty }

  /// From the tweaks that should end up applied and what Apple Intelligence
  /// should look like (nil leaves it alone, a set turns it off except those).
  /// A partly applied tweak is often the person's own setting, so it is only
  /// undone when named in `undo`.
  static func make(
    wanted: Set<String>, ai: Set<String>?, undo: Set<String> = [], snapshot s: Snapshot = Snapshot(),
    state read: ((Tweak) -> TweakState)? = nil
  ) -> Plan {
    let stateOf = read ?? s.state
    var plan = Plan()
    func keepsPartial(_ tweak: Tweak) -> Bool { stateOf(tweak) == .partial && !undo.contains(tweak.id) }
    for tweak in Tweaks.all {
      let state = stateOf(tweak)
      guard state != .managed && state != .unsupported else { continue }
      if wanted.contains(tweak.id) && state != .applied {
        plan.apply.append(tweak)
      } else if !wanted.contains(tweak.id) && state != .notApplied && !keepsPartial(tweak) {
        plan.revert.append(tweak)
      }
    }
    let profileTweaks = Set(Tweaks.all.filter {
      $0.inProfile && stateOf($0) != .managed && $0.supported
        && (wanted.contains($0.id) || (keepsPartial($0) && s.profile.tweaks.contains($0.id)))
    }.map(\.id))
    let target = Profile.Contents(ai: ai, tweaks: profileTweaks)
    let current = s.profile.contents ?? Profile.Contents(ai: nil, tweaks: [])
    if target != current { plan.profile = target }
    // Models go when Apple Intelligence is being turned off now. Leftovers
    // from an earlier run are `removemacai off`'s job.
    if let kept = ai, ai != current.ai {
      plan.models = Catalog.setsToRemove(keeping: kept).filter { Models.present($0) }
    }
    return plan
  }
}

enum Engine {
  // MARK: journal

  /// The value each setting had before RemoveMacAI changed it.
  struct Journal: Codable {
    var entries: [String: Entry] = [:]

    struct Entry: Codable {
      var tweak: String
      var date: Date
      var previous: Previous
    }

    enum Previous: Codable {
      case pref(PlistValue?)
      case service(disabled: Bool)
      case dock([DockTile])
      case hidden(Bool)
      case background(disabled: Bool)
    }
  }

  struct DockTile: Codable {
    let index: Int
    let plist: Data
  }

  /// Where the journal lives; the self-test points it at a temporary folder.
  static var folder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/RemoveMacAI")

  /// Why the journal can't be trusted, when an unreadable one couldn't be
  /// moved aside. Nothing changes then, so the next save can't overwrite it.
  static var journalBlocked: String?
  static var journalURL: URL { folder.appendingPathComponent("journal.json") }
  static var saveProblem: String { String(localized: "Could not save the undo history. No further changes were made.") }

  /// The journal, or an empty one. One that can't be read is moved aside
  /// first, so the next save doesn't overwrite the only record of what to undo.
  static func loadJournal() -> Journal {
    journalBlocked = nil
    do {
      let data = try Data(contentsOf: journalURL)
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      if let journal = try? decoder.decode(Journal.self, from: data) { return journal }
      let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
      let aside = folder.appendingPathComponent("journal-unreadable-\(stamp)-\(UUID().uuidString.prefix(8)).json")
      try FileManager.default.moveItem(at: journalURL, to: aside)
      FileHandle.standardError.write(Data("warning: \(journalURL.path) could not be read, so it was kept as \(aside.path). Undo can't restore what it recorded.\n".utf8))
      return Journal()
    } catch CocoaError.fileReadNoSuchFile {
      return Journal()
    } catch {
      journalBlocked = String(localized: "Could not read the undo history: \(error.localizedDescription). No changes were made.")
      return Journal()
    }
  }

  @discardableResult
  static func save(_ journal: Journal) -> Bool {
    guard journalBlocked == nil else { return false }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try encoder.encode(journal).write(to: journalURL, options: .atomic)
      return true
    } catch {
      journalBlocked = saveProblem
      return false
    }
  }

  static func locked(_ work: () -> [String]) -> [String] {
    do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    catch { return [saveProblem] }
    let file = open(folder.appendingPathComponent("journal.lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
    guard file >= 0 else { return [saveProblem] }
    defer { close(file) }
    guard flock(file, LOCK_EX) == 0 else { return [saveProblem] }
    defer { flock(file, LOCK_UN) }
    return work()
  }

  // MARK: reading the system

  static let uid = getuid()
  /// The self-test substitutes launchd; it never changes the real services.
  static var launchctl: ([String]) -> Shell.Result = { Shell.run("/bin/launchctl", $0) }

  /// Services the user's session has switched off.
  static func disabledServices() -> Set<String> {
    let out = launchctl(["print-disabled", "gui/\(uid)"]).output
    var labels = Set<String>()
    for line in out.split(separator: "\n") {
      let parts = line.components(separatedBy: "=>")
      guard parts.count == 2 else { continue }
      let label = parts[0].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
      let value = parts[1].trimmingCharacters(in: .whitespaces)
      if value == "disabled" || value == "true" { labels.insert(label) }
    }
    return labels
  }

  static var dockTiles: () -> [[String: Any]] = {
    Prefs.read("com.apple.dock", "persistent-apps") as? [[String: Any]] ?? []
  }

  static func bundleID(_ tile: [String: Any]) -> String? {
    (tile["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
  }

  static func dockApps() -> Set<String> { Set(dockTiles().compactMap(bundleID)) }

  static var library: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library") }

  static func libraryHidden() -> Bool {
    (try? library.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? true
  }

  static var setLibraryHidden: (Bool) -> Bool = { hidden in
    var values = URLResourceValues()
    values.isHidden = hidden
    var url = library
    return (try? url.setResourceValues(values)) != nil
  }

  static var writePref: (String, String, PlistValue?, Bool) -> Bool = { Prefs.write($0, $1, $2, currentHost: $3) }
  static var writeDock: ([[String: Any]]) -> Bool = { tiles in
    CFPreferencesSetAppValue("persistent-apps" as CFString, tiles as CFArray, "com.apple.dock" as CFString)
    return CFPreferencesAppSynchronize("com.apple.dock" as CFString)
  }

  // MARK: changing it

  static func disableService(_ label: String, tweak: String, journal: inout Journal) -> [String] {
    let key = Change.service(label).key
    let recorded = journal.entries[key] != nil
    if journal.entries[key] == nil {
      journal.entries[key] = .init(
        tweak: tweak, date: Date(), previous: .service(disabled: disabledServices().contains(label)))
    }
    guard save(journal) else { return [saveProblem] }
    let target = "gui/\(uid)/\(label)"
    let disabled = launchctl(["disable", target])
    guard disabled.ok else {
      if !recorded && !disabledServices().contains(label) { journal.entries[key] = nil }
      guard save(journal) else { return [saveProblem] }
      return ["could not disable \(label): \(disabled.output.trimmed)"]
    }
    if launchctl(["print", target]).ok {
      let stopped = launchctl(["bootout", target])
      if !stopped.ok { return ["disabled \(label), but could not stop it: \(stopped.output.trimmed)"] }
    }
    return []
  }

  static func restoreService(_ label: String, journal: inout Journal) -> [String] {
    let key = Change.service(label).key
    if case .service(let wasDisabled)? = journal.entries[key]?.previous, wasDisabled {
      journal.entries[key] = nil
      return []
    }
    let target = "gui/\(uid)/\(label)"
    let enabled = launchctl(["enable", target])
    guard enabled.ok else { return ["could not enable \(label): \(enabled.output.trimmed)"] }
    let plist = "/System/Library/LaunchAgents/\(label).plist"
    if FileManager.default.fileExists(atPath: plist), !launchctl(["print", target]).ok {
      let started = launchctl(["bootstrap", "gui/\(uid)", plist])
      guard started.ok else { return ["could not start \(label): \(started.output.trimmed)"] }
    }
    journal.entries[key] = nil
    return []
  }

  /// Applies the settings a tweak changes outside the profile. Returns problems.
  static func apply(_ tweak: Tweak, journal: inout Journal, journaledOnly: Bool = false) -> [String] {
    var problems: [String] = []
    for change in tweak.changes {
      let key = change.key
      if journaledOnly && journal.entries[key] == nil && change != .musicLaunches { continue }
      switch change {
      case .restriction, .forced:
        continue
      case .pref(let domain, let k, let value, let host):
        let recorded = journal.entries[key] != nil
        let before = PlistValue(Prefs.userValue(domain, k, currentHost: host))
        if journal.entries[key] == nil {
          journal.entries[key] = .init(tweak: tweak.id, date: Date(), previous: .pref(before))
        }
        guard save(journal) else { return problems + [saveProblem] }
        if !writePref(domain, k, value, host) || !value.matches(Prefs.read(domain, k, currentHost: host)) {
          problems.append("\(domain) \(k) did not change")
          if !recorded && PlistValue(Prefs.userValue(domain, k, currentHost: host)) == before {
            journal.entries[key] = nil
          }
        }
      case .service(let label):
        problems += disableService(label, tweak: tweak.id, journal: &journal)
      case .musicLaunches:
        do { problems += disableService(try MusicLaunch.label(), tweak: tweak.id, journal: &journal) }
        catch { problems.append("could not identify Music's application launch entry: \(error)") }
      case .dockRemove(let ids):
        let tiles = dockTiles()
        var kept: [[String: Any]] = []
        var removed: [DockTile] = []
        for (i, tile) in tiles.enumerated() {
          if let id = bundleID(tile), ids.contains(id),
            let data = try? PropertyListSerialization.data(fromPropertyList: tile, format: .binary, options: 0)
          {
            removed.append(DockTile(index: i, plist: data))
          } else {
            kept.append(tile)
          }
        }
        guard !removed.isEmpty else { continue }
        let entry = journal.entries[key]
        var earlier: [DockTile] = []
        if case .dock(let tiles)? = journal.entries[key]?.previous { earlier = tiles }
        journal.entries[key] = .init(tweak: tweak.id, date: Date(), previous: .dock(earlier + removed))
        guard save(journal) else { return problems + [saveProblem] }
        if !writeDock(kept) {
          problems.append(String(localized: "Could not save the Dock settings."))
          if NSArray(array: dockTiles()).isEqual(to: tiles) { journal.entries[key] = entry }
        }
      case .showLibrary:
        let recorded = journal.entries[key] != nil
        let before = libraryHidden()
        if journal.entries[key] == nil {
          journal.entries[key] = .init(tweak: tweak.id, date: Date(), previous: .hidden(libraryHidden()))
        }
        guard save(journal) else { return problems + [saveProblem] }
        if !setLibraryHidden(false) {
          problems.append("could not show ~/Library")
          if !recorded && libraryHidden() == before { journal.entries[key] = nil }
        }
      case .knowledgeGraph:
        // macOS turns it back on at every restart, so only Pro, which puts it back at login, offers it.
        guard Pro.unlocked else {
          problems.append(String(localized: "Stopping the personal knowledge graph is part of Pro, because macOS turns it back on at every restart and Pro puts it back. Get Pro at \(Pro.buyURL(from: "cli-knowledge-graph").absoluteString)"))
          continue
        }
        guard KnowledgeGraph.access() != .denied else {
          problems.append(KnowledgeGraph.needsAccess)
          continue
        }
        let recorded = journal.entries[key] != nil
        // Stored as a service so versions before 1.4 can still read the journal.
        if !recorded { journal.entries[key] = .init(tweak: tweak.id, date: Date(), previous: .service(disabled: false)) }
        guard save(journal) else { return problems + [saveProblem] }
        problems += KnowledgeGraph.apply()
        if !recorded && KnowledgeGraph.access() != .ok {
          journal.entries[key] = nil
          guard save(journal) else { return problems + [saveProblem] }
          continue
        }
        if getuid() != 0 && !FileManager.default.fileExists(atPath: Pro.agentPath(Pro.watchLabel)) {
          if let failure = Pro.install(Pro.watchLabel, arguments: ["pro", "check"], weekly: false) { problems.append(failure) }
        }
      }
      if problems.contains(saveProblem) { return problems }
      guard save(journal) else { return problems + [saveProblem] }
    }
    return problems
  }

  /// Puts back what a tweak changed outside the profile: the value from
  /// before RemoveMacAI touched it, or the macOS default when there is none.
  static func revert(_ tweak: Tweak, journal: inout Journal, journaledOnly: Bool = false) -> [String] {
    var problems: [String] = []
    guard save(journal) else { return [saveProblem] }
    for change in tweak.changes {
      let key = change.key
      let entry = journal.entries[key]
      if journaledOnly && entry == nil && change != .musicLaunches { continue }
      switch change {
      case .restriction, .forced:
        continue
      case .pref(let domain, let k, _, let host):
        var previous: PlistValue? = nil
        if case .pref(let value)? = entry?.previous { previous = value }
        if !writePref(domain, k, previous, host) {
          problems.append(String(localized: "Could not restore \(domain) \(k)."))
          continue
        }
      case .service(let label):
        problems += restoreService(label, journal: &journal)
        guard save(journal) else { return problems + [saveProblem] }
        continue // A failed restore keeps its journal entry for retry.
      case .musicLaunches:
        var labels = MusicLaunch.recordedLabels(tweak.id, journal: journal)
        if labels.isEmpty && !journaledOnly, let current = try? MusicLaunch.label() { labels = [current] }
        for label in labels { problems += restoreService(label, journal: &journal) }
      case .dockRemove:
        guard case .dock(let removed)? = entry?.previous else { break }
        var tiles = dockTiles()
        var present = Set(tiles.compactMap(bundleID))
        for tile in removed.sorted(by: { $0.index < $1.index }) {
          guard let dict = try? PropertyListSerialization.propertyList(from: tile.plist, format: nil) as? [String: Any],
            let id = bundleID(dict), !present.contains(id)
          else { continue }
          tiles.insert(dict, at: min(tile.index, tiles.count))
          present.insert(id)
        }
        if !writeDock(tiles) {
          problems.append(String(localized: "Could not save the Dock settings."))
          continue
        }
      case .showLibrary:
        var hidden = true
        if case .hidden(let was)? = entry?.previous { hidden = was }
        if !setLibraryHidden(hidden) {
          problems.append(String(localized: "Could not restore Library visibility."))
          continue
        }
      case .knowledgeGraph:
        let failed = KnowledgeGraph.revert()
        problems += failed
        if !failed.isEmpty { continue } // A failed restore keeps its journal entry for retry.
      }
      journal.entries[key] = nil
      guard save(journal) else { return problems + [saveProblem] }
    }
    return problems
  }

  /// Applies and reverts the tweaks outside the profile, then restarts what
  /// needs it. The profile and the models are the caller's next steps.
  static func runLocal(_ plan: Plan, journaledOnly: Bool = false) -> [String] {
    locked { runLocalLocked(plan, journaledOnly: journaledOnly) }
  }

  private static func runLocalLocked(_ plan: Plan, journaledOnly: Bool) -> [String] {
    var journal = loadJournal()
    var plan = plan
    if journaledOnly {
      let recorded = Set(journal.entries.values.map(\.tweak))
      plan.apply.removeAll { !recorded.contains($0.id) }
    }
    if let blocked = journalBlocked { return [blocked] }
    guard save(journal) else { return [saveProblem] }
    var problems: [String] = []
    for tweak in plan.revert {
      let failed = revert(tweak, journal: &journal)
      problems += failed.map { "\(tweak.title): \($0)" }
      if failed.contains(saveProblem) { return problems }
      guard save(journal) else { return problems + [saveProblem] }
    }
    for tweak in plan.apply {
      let failed = apply(tweak, journal: &journal, journaledOnly: journaledOnly)
      problems += failed.map { "\(tweak.title): \($0)" }
      if failed.contains(saveProblem) { return problems }
      guard save(journal) else { return problems + [saveProblem] }
    }
    let touched = plan.apply + plan.revert
    Shell.restart(touched.filter { $0.changes.contains { !$0.inProfile } }.flatMap(\.restart))
    return problems
  }

  /// Undoes every change in the journal, including ones from tweaks that
  /// are no longer in the catalog.
  static func revertAll() -> [String] {
    locked { revertAllLocked() }
  }

  private static func revertAllLocked() -> [String] {
    var journal = loadJournal()
    if let blocked = journalBlocked { return [blocked] }
    guard save(journal) else { return [saveProblem] }
    var problems: [String] = []
    let ids = Set(journal.entries.values.map(\.tweak))
    var restart: [String] = []
    for id in ids.sorted() {
      if let tweak = Tweaks.tweak(id) {
        problems += revert(tweak, journal: &journal, journaledOnly: true)
        restart += tweak.restart
      } else if id.hasPrefix("background:") {
        problems += BackgroundItems.revert(id, journal: &journal)
      } else {
        for (key, entry) in journal.entries.filter({ $0.value.tweak == id }).sorted(by: { $0.key < $1.key }) {
          let parts = key.split(separator: ":").map(String.init)
          let change: Change
          switch entry.previous {
          case .pref where parts.first == "pref" && (parts.count == 3 || parts.count == 4 && parts[3] == "currentHost"):
            change = .pref(parts[1], parts[2], .bool(false), currentHost: parts.count == 4)
          case .service where key.hasPrefix("service:"):
            change = .service(String(key.dropFirst("service:".count)))
          case .dock where key.hasPrefix("dock:"):
            change = .dockRemove(String(key.dropFirst("dock:".count)).split(separator: ",").map(String.init))
          case .hidden where key == "library": change = .showLibrary
          default:
            problems.append(String(localized: "Could not restore \(id) \(key)."))
            continue
          }
          let retired = Tweak(id: id, group: .privacy, title: id, detail: "", changes: [change])
          problems += revert(retired, journal: &journal, journaledOnly: true)
          guard save(journal) else { return problems + [saveProblem] }
        }
      }
      guard save(journal) else { return problems + [saveProblem] }
    }
    Shell.restart(restart)
    return problems
  }
}

extension String {
  var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
