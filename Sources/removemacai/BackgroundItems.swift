import Foundation

/// A launch agent or daemon another app installed: updaters, helpers and
/// sync tools that run whether or not their app is open.
struct BackgroundItem: Identifiable, Hashable {
  let label: String
  let plist: String
  let program: String
  var arguments: [String] = []
  /// Daemons run for the whole Mac and need an administrator to change.
  let system: Bool

  var id: String { "background:" + (system ? "system/" : "gui/") + label }
  var target: String { system ? "system/\(label)" : "gui/\(Engine.uid)/\(label)" }
  var domain: String { system ? "system" : "gui/\(Engine.uid)" }

  static let interpreters: Set<String> = ["sh", "bash", "zsh", "python3", "python", "node", "osascript", "perl", "ruby"]

  /// Whether it only keeps its app up to date, judged by its label and the
  /// name of what it runs. Anything else (a VPN, Docker's socket, a sync or
  /// licensing helper) can be what makes its app work, so it gets a warning.
  var isUpdater: Bool {
    [label, (program as NSString).lastPathComponent].contains { $0.lowercased().contains("update") }
  }

  /// Whether what it runs is gone, as when its app was deleted and the agent
  /// stayed behind. Such an item can't run, so it can go to the Trash. Only a
  /// path macOS confirms is missing counts, and a command an interpreter runs
  /// with -c or -e is never judged, so a working item isn't offered.
  var isLeftover: Bool {
    var path = program
    if Self.interpreters.contains((program as NSString).lastPathComponent) {
      let rest = arguments.dropFirst()
      let inline = rest.contains { $0.hasPrefix("-") && !$0.hasPrefix("--") && ($0.contains("c") || $0.contains("e")) }
      guard !inline, let script = rest.first(where: { !$0.hasPrefix("-") }) else { return false }
      path = script
    }
    return Self.confirmedMissing(path)
  }

  /// True only when macOS says the path doesn't exist, not when it can't look.
  static func confirmedMissing(_ path: String) -> Bool {
    guard path.hasPrefix("/") else { return false }
    var info = stat()
    return stat(path, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
  }

  /// What switching it off can break, or nil for an updater.
  var warning: String? {
    isUpdater ? nil : "Not an updater. Turning it off can stop \(owner) working."
  }

  /// The app or program it runs, as people know it.
  var owner: String {
    if let app = program.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
      return String(app.dropLast(4))
    }
    var name = (program as NSString).lastPathComponent
    if Self.interpreters.contains(name), let script = arguments.dropFirst().first(where: { $0.contains("/") }) {
      name = (script as NSString).lastPathComponent
    }
    if name.isEmpty || name == label {
      let parts = label.split(separator: ".")
      return parts.count >= 3 ? String(parts[2]) : label
    }
    return name
  }
}

enum BackgroundItems {
  static let folders: [(String, Bool)] = [
    (FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents").path, false),
    ("/Library/LaunchAgents", false),
    ("/Library/LaunchDaemons", true),
  ]

  /// Every third-party agent and daemon, Apple's own and Pro's left out.
  static func scan() -> [BackgroundItem] {
    var items: [BackgroundItem] = []
    for (folder, system) in folders {
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
      for name in names.sorted() where name.hasSuffix(".plist") {
        let path = folder + "/" + name
        guard let dict = NSDictionary(contentsOfFile: path) as? [String: Any],
          let label = dict["Label"] as? String, !label.hasPrefix("com.apple."), !label.hasPrefix("io.github.omlahore.removemacai")
        else { continue }
        let arguments = dict["ProgramArguments"] as? [String] ?? []
        let program = dict["Program"] as? String ?? arguments.first ?? ""
        items.append(BackgroundItem(label: label, plist: path, program: program, arguments: arguments, system: system))
      }
    }
    return items
  }

  static var admin: ([String], String) -> Shell.Result = { Shell.admin($0, prompt: $1) }
  static var items: () -> [BackgroundItem] = { scan() }

  static func disabled(in domain: String) -> Set<String> {
    let out = Engine.launchctl(["print-disabled", domain]).output
    var labels = Set<String>()
    for line in out.split(separator: "\n") {
      let parts = line.components(separatedBy: "=>")
      guard parts.count == 2 else { continue }
      let value = parts[1].trimmingCharacters(in: .whitespaces)
      if value == "disabled" || value == "true" {
        labels.insert(parts[0].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
      }
    }
    return labels
  }

  /// Labels switched off, by domain.
  static func disabledLabels() -> (user: Set<String>, system: Set<String>) {
    (disabled(in: "gui/\(Engine.uid)"), disabled(in: "system"))
  }

  static func isDisabled(_ item: BackgroundItem, _ labels: (user: Set<String>, system: Set<String>)) -> Bool {
    (item.system ? labels.system : labels.user).contains(item.label)
  }

  /// Switches items off or back on. Daemons share one administrator prompt.
  static func set(_ items: [BackgroundItem], disabled: Bool) -> [String] {
    Engine.locked {
      var journal = Engine.loadJournal()
      if let blocked = Engine.journalBlocked { return [blocked] }
      return set(items, disabled: disabled, journal: &journal)
    }
  }

  private static func set(_ items: [BackgroundItem], disabled: Bool, journal: inout Engine.Journal) -> [String] {
    let labels = disabledLabels()
    let recorded = Set(journal.entries.keys)
    for item in items where disabled && journal.entries[item.id] == nil {
      journal.entries[item.id] = .init(
        tweak: item.id, date: Date(), previous: .background(disabled: isDisabled(item, labels)))
    }
    guard Engine.save(journal) else { return [Engine.saveProblem] }
    var problems: [String] = []
    var adminCommands: [String] = []
    for item in items {
      if item.system {
        let target = Shell.quote(item.target)
        let first = "/bin/launchctl \(disabled ? "disable" : "enable") \(target)"
        let next = disabled
          ? "(/bin/launchctl bootout \(target) 2>/dev/null; for i in 1 2 3 4 5; do /bin/launchctl print \(target) >/dev/null 2>&1 || exit 0; /bin/sleep 1; done; exit 1)"
          : "(/bin/launchctl print \(target) >/dev/null 2>&1 || /bin/launchctl bootstrap \(Shell.quote(item.domain)) \(Shell.quote(item.plist)))"
        adminCommands.append("\(first) && \(next) || exit 1")
        continue
      }
      let first = Engine.launchctl([disabled ? "disable" : "enable", item.target])
      guard first.ok else { problems.append(first.output.trimmed); continue }
      if disabled {
        _ = Engine.launchctl(["bootout", item.target])
        _ = stopped(item)
      } else if !isLoaded(item) {
        _ = Engine.launchctl(["bootstrap", item.domain, item.plist])
      }
      guard Engine.save(journal) else { return problems + [Engine.saveProblem] }
    }
    if !adminCommands.isEmpty {
      let result = admin(adminCommands, String(localized: "RemoveMacAI needs your password to change background items for all users."))
      if !result.ok { problems.append(Shell.adminError(result)) }
    }
    let after = disabledLabels()
    for item in items {
      if disabled && !recorded.contains(item.id) && isDisabled(item, after) == isDisabled(item, labels) {
        journal.entries[item.id] = nil
      }
      if isDisabled(item, after) != disabled || isLoaded(item) == disabled {
        problems.append(String(localized: "Could not change background item \(item.label)."))
      } else if !disabled { journal.entries[item.id] = nil }
    }
    guard Engine.save(journal) else { return problems + [Engine.saveProblem] }
    return problems
  }

  /// Stops leftover items and moves their files to the Trash. An item that is
  /// no longer left over, or that is still loaded after bootout, stays where
  /// it is. Files another user owns share one administrator prompt; they land
  /// in the Trash without Finder's Put Back, as in Storage.
  static func trash(_ items: [BackgroundItem]) -> [String] {
    Engine.locked { trashLocked(items) }
  }

  private static func trashLocked(_ items: [BackgroundItem]) -> [String] {
    var journal = Engine.loadJournal()
    if let blocked = Engine.journalBlocked { return [blocked] }
    guard Engine.save(journal) else { return [Engine.saveProblem] }
    var problems: [String] = []
    var adminCommands: [String] = []
    let trash = Storage.home + "/.Trash"
    var taken = Set<String>()
    func trashPath(_ plist: String) -> String {
      let name = (plist as NSString).lastPathComponent
      let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
      var candidate = Storage.uniqueName(name, in: trash)
      var n = 2
      while taken.contains(candidate) {
        candidate = Storage.uniqueName(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)", in: trash)
        n += 1
      }
      taken.insert(candidate)
      return trash + "/" + candidate
    }
    for item in items {
      // What it runs may have come back since the list was read.
      guard item.isLeftover else {
        problems.append("\(item.label) runs something that is on this Mac again, so it stayed")
        continue
      }
      // -n never overwrites; a move that doesn't happen is reported below.
      let move = "/bin/mv -n \(Shell.quote(item.plist)) \(Shell.quote(trashPath(item.plist)))"
      if item.system {
        let target = Shell.quote(item.target)
        adminCommands.append(
          "/bin/launchctl bootout \(target) 2>/dev/null; if /bin/launchctl print \(target) >/dev/null 2>&1; then "
            + "echo \(Shell.quote("\(item.label) couldn't be stopped, so it stayed")) >&2; exit 1; fi; \(move)")
        continue
      }
      _ = Engine.launchctl(["bootout", item.target])
      guard !isLoaded(item) else {
        problems.append("\(item.label) couldn't be stopped, so it stayed")
        continue
      }
      do {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: item.plist), resultingItemURL: nil)
      } catch {
        guard FileManager.default.fileExists(atPath: item.plist) else { continue }
        adminCommands.append(move)
      }
    }
    if !adminCommands.isEmpty {
      let result = Shell.admin(adminCommands, prompt: String(localized: "RemoveMacAI needs your password to move background items only an administrator can change."))
      if !result.ok { problems.append(Shell.adminError(result)) }
    }
    for item in items {
      if !FileManager.default.fileExists(atPath: item.plist) {
        journal.entries[item.id] = nil
      } else if item.isLeftover && !problems.contains(where: { $0.hasPrefix(item.label + " ") }) {
        problems.append("\(item.label) is still in \((item.plist as NSString).deletingLastPathComponent)")
      }
    }
    guard Engine.save(journal) else { return problems + [Engine.saveProblem] }
    return problems
  }

  /// Whether launchd still has the item loaded. Works for the system domain without a password.
  static func isLoaded(_ item: BackgroundItem) -> Bool {
    Engine.launchctl(["print", item.target]).ok
  }

  /// launchd can take a moment to unload an item after bootout returns.
  static func stopped(_ item: BackgroundItem, tries: Int = 5) -> Bool {
    for attempt in 0..<tries {
      if attempt > 0 { Pro.pause(1) }
      if !isLoaded(item) { return true }
    }
    return false
  }

  /// Undoes one journal entry, for revert-everything.
  static func revert(_ id: String, journal: inout Engine.Journal) -> [String] {
    guard let entry = journal.entries[id] else { return [] }
    if case .background(let wasDisabled) = entry.previous, wasDisabled {
      journal.entries[id] = nil
      return []
    }
    guard let item = items().first(where: { $0.id == id }) else {
      journal.entries[id] = nil
      return []
    }
    return set([item], disabled: false, journal: &journal)
  }
}
