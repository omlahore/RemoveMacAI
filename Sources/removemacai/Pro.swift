import CryptoKit
import Foundation

/// RemoveMacAI Pro keeps a Mac the way it was set up: after a macOS update it
/// puts back the settings the update reset, and once a week it moves files
/// that rebuild themselves to the Trash. A license key from Polar unlocks it.
/// The key is checked with Polar only when someone enters it, or presses
/// Confirm once a month for a monthly key, so RemoveMacAI still makes no
/// network requests on its own.
enum Pro {
  /// The Polar organization that sells Pro. Empty until the store is set up,
  /// and then the app and the command line say Pro isn't on sale yet.
  static let organizationID = "91229996-8b07-47a8-ba67-cef130e3e649"
  /// The checkout link, tagged with the place it was opened from.
  static let activationsURL = URL(string: "https://polar.sh/removemacai/portal")!

  static func buyURL(from source: String) -> URL {
    URL(string: "https://buy.polar.sh/polar_cl_Z54NOJc9JPvxDO9zsGYEZIzKMtxZ4jj2YU1KO1126Dd?utm_source=\(source)")!
  }
  static var forSale: Bool { !organizationID.isEmpty }

  /// Keys from the monthly plan. Polar revokes them when the subscription
  /// ends, so they ask to be confirmed every month.
  static let monthlyBenefitID = "da802b97-7e34-4409-bf73-e0c121228707"
  static let confirmEvery: TimeInterval = 35 * 24 * 60 * 60

  /// Storage items a weekly clean-up may move. All of them rebuild or download
  /// again on their own, and they all go to the Trash.
  static let cleanable = ["derived-data", "device-support", "ios-firmware", "installers"]

  struct State: Codable, Equatable {
    var key: String?
    var activation: String?
    var watch = false
    var lastBuild: String?
    var lastFailure: String?
    var weeklyClean: [String] = []
    /// For a monthly key, when Pro pauses until the key is confirmed again.
    var confirmBy: Date?

    init() {}

    /// Pro works: there's a key, and a monthly one is confirmed.
    func on(at now: Date = Date()) -> Bool { key != nil && !paused(at: now) }
    func paused(at now: Date = Date()) -> Bool { key != nil && confirmBy.map { $0 <= now } == true }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      key = try c.decodeIfPresent(String.self, forKey: .key)
      activation = try c.decodeIfPresent(String.self, forKey: .activation)
      watch = try c.decodeIfPresent(Bool.self, forKey: .watch) ?? false
      lastBuild = try c.decodeIfPresent(String.self, forKey: .lastBuild)
      lastFailure = try c.decodeIfPresent(String.self, forKey: .lastFailure)
      weeklyClean = try c.decodeIfPresent([String].self, forKey: .weeklyClean) ?? []
      confirmBy = try c.decodeIfPresent(Date.self, forKey: .confirmBy)
    }
  }

  static var url: URL { Engine.folder.appendingPathComponent("pro.json") }

  static func load() -> State {
    guard let data = try? Data(contentsOf: url), let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
    return state
  }

  @discardableResult
  static func save(_ state: State) -> String? {
    do {
      try FileManager.default.createDirectory(at: Engine.folder, withIntermediateDirectories: true)
      try JSONEncoder().encode(state).write(to: url, options: .atomic)
      return nil
    } catch { return String(localized: "Could not save Pro settings.") }
  }

  static var unlocked: Bool { load().on() }

  // MARK: license

  enum LicenseError: LocalizedError, Equatable {
    case notForSale, notFound, refused(String), status(Int), network(String), unreadable, ended, full

    var errorDescription: String? {
      switch self {
      case .notForSale: return String(localized: "RemoveMacAI Pro isn't on sale yet.")
      case .notFound: return String(localized: "Polar doesn't know that license key. Check it and try again.")
      case .refused(let detail): return detail
      case .status(let code): return String(localized: "Polar answered with HTTP \(code).")
      case .network(let detail): return detail
      case .unreadable: return String(localized: "Polar's answer couldn't be read.")
      case .ended: return String(localized: "The subscription for this key has ended, so Pro is off on this Mac.")
      case .full: return String(localized: "This key has no activations left. If you reinstalled or changed Macs, remove the old ones on Polar, then try again.")
      }
    }
  }

  /// Activates the key on this Mac and keeps it. Asks Polar, so it runs only
  /// when someone enters a key.
  static func activate(_ key: String) -> LicenseError? {
    let key = key.trimmed
    guard forSale else { return .notForSale }
    if let id = recall(key) {
      switch post("validate", ["key": key, "organization_id": organizationID, "activation_id": id]) {
      case .failure(let error): return error
      case .success(let (200, json)) where json["status"] as? String == "granted":
        return keep(key, id, monthly: json["benefit_id"] as? String == monthlyBenefitID).map { .refused($0) }
      case .success(let (status, _)) where status == 429 || status >= 500: return .status(status)
      default: break
      }
    }
    let body = ["key": key, "organization_id": organizationID, "label": Host.current().localizedName ?? "Mac"]
    switch post("activate", body).flatMap({ activation(status: $0.0, json: $0.1) }) {
    case .failure(let error): return error
    case .success(let (id, monthly)):
      if let problem = keep(key, id, monthly: monthly) {
        _ = post("deactivate", ["key": key, "organization_id": organizationID, "activation_id": id])
        return .refused(problem)
      }
      remember(key, id)
      return nil
    }
  }

  private static func keep(_ key: String, _ id: String, monthly: Bool) -> String? {
    var state = load()
    state.key = key
    state.activation = id
    state.confirmBy = monthly ? Date().addingTimeInterval(confirmEvery) : nil
    return save(state)
  }

  static let keychainService = "io.github.omlahore.removemacai.activation"

  static func keychainAccount(_ key: String) -> String {
    SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
  }

  /// The activation this Mac already has for a key. It is in the login
  /// keychain, so reinstalling the app doesn't use up another one.
  static var recall: (String) -> String? = { key in
    let found = Shell.run("/usr/bin/security", ["find-generic-password", "-s", keychainService, "-a", keychainAccount(key), "-w"])
    return found.ok && !found.output.trimmed.isEmpty ? found.output.trimmed : nil
  }

  static var remember: (String, String?) -> Void = { key, id in
    let item = ["-s", keychainService, "-a", keychainAccount(key)]
    if let id {
      Shell.run("/usr/bin/security", ["add-generic-password", "-U", "-l", "RemoveMacAI Pro activation"] + item + ["-w", id])
    } else {
      Shell.run("/usr/bin/security", ["delete-generic-password"] + item)
    }
  }

  static func rememberActivation() {
    let state = load()
    guard getuid() != 0, let key = state.key, let id = state.activation, recall(key) != id else { return }
    remember(key, id)
  }

  /// The activation id from Polar's answer to an activation, and whether the key is a monthly one.
  static func activation(status: Int, json: [String: Any]) -> Result<(String, Bool), LicenseError> {
    switch status {
    case 200:
      guard let id = json["id"] as? String else { return .failure(.unreadable) }
      let license = json["license_key"] as? [String: Any]
      if let s = license?["status"] as? String, s != "granted" {
        return .failure(.refused(String(localized: "That license key is \(s).")))
      }
      return .success((id, license?["benefit_id"] as? String == monthlyBenefitID))
    case 404: return .failure(.notFound)
    case 403 where (json["detail"] as? String)?.contains("activation limit") == true: return .failure(.full)
    case 400, 403, 422:
      return .failure(.refused(json["detail"] as? String ?? String(localized: "Polar didn't accept that license key.")))
    default: return .failure(.status(status))
    }
  }

  /// Asks Polar whether a monthly key's subscription is still on. Runs only
  /// when someone presses Confirm. Turns Pro off when it has ended.
  static func confirm() -> LicenseError? {
    var state = load()
    guard let key = state.key, state.confirmBy != nil else { return nil }
    var body = ["key": key, "organization_id": organizationID]
    body["activation_id"] = state.activation
    switch post("validate", body).flatMap({ confirmation(status: $0.0, json: $0.1) }) {
    case .failure(.ended):
      setWatch(false)
      setWeeklyClean([])
      if let problem = save(State()) { return .refused(problem) }
      return .ended
    case .failure(let error): return error
    case .success:
      state = load()
      state.confirmBy = Date().addingTimeInterval(confirmEvery)
      if let problem = save(state) { return .refused(problem) }
      return nil
    }
  }

  static func confirmation(status: Int, json: [String: Any]) -> Result<Void, LicenseError> {
    switch status {
    case 200: return json["status"] as? String == "granted" ? .success(()) : .failure(.ended)
    case 404: return .failure(.ended)
    default: return .failure(.status(status))
    }
  }

  /// Frees this Mac's activation, so the key works on another one, and turns Pro off here.
  static func deactivate() -> LicenseError? {
    let state = load()
    if let key = state.key, let activation = state.activation, forSale {
      switch post("deactivate", ["key": key, "organization_id": organizationID, "activation_id": activation]) {
      case .failure(let error): return error
      case .success(let (status, _)):
        guard (200..<300).contains(status) || status == 404 else { return .status(status) }
        remember(key, nil)
      }
    }
    setWatch(false)
    setWeeklyClean([])
    if let problem = save(State()) { return .refused(problem) }
    return nil
  }

  static var post: (String, [String: String]) -> Result<(Int, [String: Any]), LicenseError> = request

  static func request(_ path: String, _ body: [String: String]) -> Result<(Int, [String: Any]), LicenseError> {
    var request = URLRequest(url: URL(string: "https://api.polar.sh/v1/customer-portal/license-keys/\(path)")!, timeoutInterval: 20)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    let done = DispatchSemaphore(value: 0)
    var result: Result<(Int, [String: Any]), LicenseError> = .failure(.unreadable)
    URLSession.shared.dataTask(with: request) { data, response, error in
      defer { done.signal() }
      if let error {
        result = .failure(.network(error.localizedDescription))
        return
      }
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
      result = .success((status, json))
    }.resume()
    done.wait()
    return result
  }

  // MARK: background agents

  static let watchLabel = "io.github.omlahore.removemacai.watch"
  static let cleanLabel = "io.github.omlahore.removemacai.clean"
  static let appIdentifier = "io.github.omlahore.removemacai.app"
  static var agentsFolder = NSHomeDirectory() + "/Library/LaunchAgents"
  static func agentPath(_ label: String) -> String { agentsFolder + "/" + label + ".plist" }

  /// The program the agents run: this binary, inside the app when there is one.
  static var binary: String { stable(Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? CommandLine.arguments[0]) }

  /// Homebrew deletes the folder of the old version when it upgrades, so this
  /// uses the link that always points at the current one.
  static func stable(_ path: String) -> String {
    path.replacingOccurrences(of: #"/Cellar/removemacai/[^/]+/"#, with: "/opt/removemacai/", options: .regularExpression)
  }

  static func persistentProblem(
    _ path: String = binary, installer: Bool = ProcessInfo.processInfo.environment["REMOVEMACAI_UNDO"] != nil
  ) -> String? {
    if installer { return String(localized: "Install the RemoveMacAI app first, then open it again.") }
    let components = URL(fileURLWithPath: path).resolvingSymlinksInPath().pathComponents
    if components.contains("AppTranslocation") || components.contains(".build") {
      return String(localized: "Move RemoveMacAI to Applications and open it again.")
    }
    return nil
  }

  /// Points agents whose program is gone, such as after a Homebrew upgrade, at this one, and adds the app to older agents.
  static func repairAgents() {
    guard getuid() != 0, persistentProblem() == nil else { return }
    for label in [watchLabel, cleanLabel, Updates.label] {
      guard let plist = NSDictionary(contentsOfFile: agentPath(label)), let program = plist["ProgramArguments"] as? [String],
        let old = program.first
      else { continue }
      if FileManager.default.fileExists(atPath: old) {
        guard plist["AssociatedBundleIdentifiers"] == nil else { continue }
        _ = install(label, arguments: Array(program.dropFirst()), weekly: plist["RunAtLoad"] == nil, binary: old)
      } else {
        _ = install(label, arguments: Array(program.dropFirst()), weekly: plist["RunAtLoad"] == nil)
      }
    }
  }

  /// A launch agent that runs at login, or every Sunday at noon.
  static func agent(label: String, arguments: [String], weekly: Bool) -> [String: Any] {
    var plist: [String: Any] = [
      "Label": label, "ProgramArguments": arguments, "ProcessType": "Background",
      "AssociatedBundleIdentifiers": [appIdentifier],
    ]
    if weekly { plist["StartCalendarInterval"] = ["Weekday": 0, "Hour": 12, "Minute": 0] } else { plist["RunAtLoad"] = true }
    return plist
  }

  static func install(
    _ label: String, arguments: [String], weekly: Bool, binary: String = binary,
    installer: Bool = ProcessInfo.processInfo.environment["REMOVEMACAI_UNDO"] != nil
  ) -> String? {
    if let problem = persistentProblem(binary, installer: installer) { return problem }
    try? FileManager.default.createDirectory(atPath: agentsFolder, withIntermediateDirectories: true)
    let url = URL(fileURLWithPath: agentPath(label))
    let previous = try? Data(contentsOf: url)
    let plist = agent(label: label, arguments: [binary] + arguments, weekly: weekly) as NSDictionary
    guard plist.write(toFile: agentPath(label), atomically: true) else { return String(localized: "Could not write \(agentPath(label)).") }
    _ = Engine.launchctl(["bootout", "gui/\(Engine.uid)/\(label)"])
    let run = Engine.launchctl(["bootstrap", "gui/\(Engine.uid)", agentPath(label)])
    if run.ok { return nil }
    if let previous {
      try? previous.write(to: url, options: .atomic)
      _ = Engine.launchctl(["bootstrap", "gui/\(Engine.uid)", agentPath(label)])
    } else {
      try? FileManager.default.removeItem(at: url)
    }
    return run.output.trimmed.isEmpty ? String(localized: "Could not change background item \(label).") : run.output.trimmed
  }

  static func remove(_ label: String) {
    _ = Engine.launchctl(["bootout", "gui/\(Engine.uid)/\(label)"])
    try? FileManager.default.removeItem(atPath: agentPath(label))
  }

  @discardableResult
  static func setWatch(_ on: Bool, binary: String = binary) -> String? {
    if on, let problem = persistentProblem(binary) { return problem }
    var state = load()
    let previous = state
    state.watch = on
    state.lastBuild = on ? build : nil
    state.lastFailure = nil
    if let problem = save(state) { return problem }
    if on {
      if let problem = install(watchLabel, arguments: ["pro", "check"], weekly: false, binary: binary) {
        return save(previous) ?? problem
      }
      return nil
    }
    if Engine.loadJournal().entries[KnowledgeGraph.key] == nil { remove(watchLabel) }
    return nil
  }

  @discardableResult
  static func setWeeklyClean(_ ids: [String], binary: String = binary) -> String? {
    if !ids.isEmpty, let problem = persistentProblem(binary) { return problem }
    var state = load()
    let previous = state
    state.weeklyClean = ids.filter(cleanable.contains)
    if let problem = save(state) { return problem }
    if !state.weeklyClean.isEmpty {
      if let problem = install(cleanLabel, arguments: ["pro", "sweep"], weekly: true, binary: binary) {
        return save(previous) ?? problem
      }
      return nil
    }
    remove(cleanLabel)
    return nil
  }

  // MARK: what the agents do

  /// The running macOS, build included, so a security update counts too.
  static var build: String { ProcessInfo.processInfo.operatingSystemVersionString }

  /// Per-user settings RemoveMacAI changed that aren't in place any more.
  /// Profile settings are left out: macOS doesn't reset those, and changing
  /// the profile needs the person's approval.
  static func drifted(journaled: Set<String>, state: (Tweak) -> TweakState) -> [Tweak] {
    Tweaks.all.filter {
      journaled.contains($0.id) && !$0.inProfile && [TweakState.notApplied, .partial].contains(state($0))
        // Without Full Disk Access its state is unknown, not reset.
        && !($0.changes == [.knowledgeGraph] && (!unlocked || KnowledgeGraph.access() == .denied))
    }
  }

  /// Without Pro, the settings a macOS update reset, once per update.
  static func resetByUpdate(state tweakState: (Tweak) -> TweakState) -> [Tweak] {
    var state = load()
    guard getuid() != 0, !state.on(), state.lastBuild != build else { return [] }
    let first = state.lastBuild == nil
    state.lastBuild = build
    save(state)
    return first ? [] : drifted(journaled: Set(Engine.loadJournal().entries.values.map(\.tweak)), state: tweakState)
  }

  /// Waits between knowledge graph checks. The self-test makes it instant.
  static var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }

  /// macOS turns the knowledge graph's views back on at a restart, sometimes a
  /// minute or two after login, so this checks at every login and then a few
  /// more times over the next five minutes.
  static func keepKnowledgeGraph(tries: Int = 6) {
    var failed = false
    for attempt in 0..<tries {
      if attempt > 0 { pause(60) }
      var stopped = true
      let problems = Engine.locked {
        let journal = Engine.loadJournal()
        if let problem = Engine.journalBlocked { return [problem] }
        guard journal.entries[KnowledgeGraph.key] != nil else { stopped = true; return [] }
        if KnowledgeGraph.access() == .denied {
          stopped = true
          return [String(localized: "RemoveMacAI can't check the personal knowledge graph. Give it Full Disk Access again in System Settings > Privacy & Security.")]
        }
        guard Engine.save(journal) else { stopped = true; return [Engine.saveProblem] }
        stopped = false
        return KnowledgeGraph.state(journaled: true) == .applied ? [] : KnowledgeGraph.apply()
      }
      if stopped {
        if !problems.isEmpty { notify(problems.joined(separator: " ")) }
        return
      }
      failed = !problems.isEmpty
    }
    if failed { notify(String(localized: "The personal knowledge graph is back on. Open RemoveMacAI to turn it off again.")) }
  }

  static var restore: (Plan) -> [String] = { Engine.runLocal($0, journaledOnly: true) }

  /// Runs at login. After a macOS update, puts back the settings it reset and
  /// says when the profile needs approving again.
  static func check(snapshot: Snapshot = Snapshot(), stateOf: ((Tweak) -> TweakState)? = nil) {
    var state = load()
    guard state.on() else { return }
    defer { keepKnowledgeGraph() }
    guard state.watch, state.lastBuild != build else { return }
    if state.lastBuild == nil {
      state.lastBuild = build
      save(state)
      return
    }
    let journal = Engine.loadJournal()
    let back = drifted(journaled: Set(journal.entries.values.map(\.tweak)), state: stateOf ?? snapshot.state)
    var problems = Engine.journalBlocked.map { [$0] } ?? []
    var lines: [String] = []
    if !back.isEmpty && problems.isEmpty {
      var plan = Plan()
      plan.apply = back
      problems = restore(plan)
      if problems.isEmpty {
        lines.append(String(localized: "The macOS update reset \(back.count) of your settings, and RemoveMacAI put them back."))
      }
    }
    if !problems.isEmpty { lines.append(String(localized: "Some didn't change. Open RemoveMacAI to see them.")) }
    if snapshot.profile.stale {
      lines.append(String(localized: "This macOS has Apple Intelligence features the profile doesn't cover yet. Open RemoveMacAI to turn them off."))
    }
    let failure = build + "\n" + problems.sorted().joined(separator: "\n")
    let tell = problems.isEmpty || state.lastFailure != failure
    if problems.isEmpty { state.lastBuild = build; state.lastFailure = nil }
    else { state.lastFailure = failure }
    if let problem = save(state) { lines.append(problem) }
    if tell && !lines.isEmpty { notify(lines.joined(separator: " ")) }
  }

  /// Only the paths this user owns, so the weekly clean-up never asks for a password.
  static func ownPaths(_ item: StorageItem) -> StorageItem {
    var item = item
    item.paths = item.paths.filter {
      (try? FileManager.default.attributesOfItem(atPath: $0)[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
    }
    item.bytes = item.paths.reduce(0) { $0 + Storage.size($1) }
    return item
  }

  /// What the weekly clean-up would move right now. Slow; call it off the main thread.
  static func sweepable(_ ids: [String]) -> [StorageItem] {
    Storage.scan()
      .filter { ids.contains($0.id) && cleanable.contains($0.id) && !$0.permanent }
      .map(ownPaths)
      .filter { !$0.paths.isEmpty }
  }

  /// Runs every Sunday: moves the chosen items to the Trash.
  static func sweep() {
    let state = load()
    guard state.on(), !state.weeklyClean.isEmpty else { return }
    let items = sweepable(state.weeklyClean)
    guard !items.isEmpty else { return }
    let result = Storage.clean(items)
    let moved = result.movedBytes
    if moved > 0 {
      notify(String(localized: "Moved \(Term.size(moved)) of files that rebuild themselves to the Trash. Empty the Trash to free the space."))
    }
  }

  static var notify: (String) -> Void = { text in
    let quoted = text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    Shell.run("/usr/bin/osascript", ["-e", "display notification \"\(quoted)\" with title \"RemoveMacAI\""])
  }

  // MARK: command line

  static func command(_ args: [String]) -> Bool {
    switch args.first {
    case nil, "status":
      status()
      return true
    case "activate":
      guard args.count == 2 else { Term.fail("give the license key: removemacai pro activate <key>") }
      if let error = activate(args[1]) {
        Term.fail(error.localizedDescription + (error == .full
          ? "\n  Your activations: \(activationsURL.absoluteString)\n  Pro Team, up to 10 Macs: \(buyURL(from: "cli-mac-limit").absoluteString)" : ""))
      }
      print(Term.green("✓") + " RemoveMacAI Pro is on for this Mac.")
      print(Term.dim("Turn on what you want: removemacai pro watch on    removemacai pro clean on"))
      return true
    case "confirm":
      let state = load()
      guard state.key != nil else { Term.fail(String(localized: "No Pro key is activated on this Mac.")) }
      guard state.confirmBy != nil else {
        print(String(localized: "This Pro key does not need monthly confirmation."))
        return true
      }
      if let error = confirm() { Term.fail(error.localizedDescription) }
      print(Term.green("✓") + " Your subscription is on. RemoveMacAI asks again in a month.")
      return true
    case "deactivate":
      if let error = deactivate() { Term.fail(error.localizedDescription) }
      print(Term.green("✓") + " RemoveMacAI Pro is off for this Mac, and its key can be used on another one.")
      return true
    case "watch", "clean":
      if load().paused() { Term.fail("RemoveMacAI Pro is paused until you confirm your subscription: removemacai pro confirm") }
      guard unlocked else { Term.fail("that's part of RemoveMacAI Pro. Activate a key first: removemacai pro activate <key>") }
      let on: Bool
      switch args.dropFirst().first {
      case "on": on = true
      case "off": on = false
      default: Term.fail("use \(args[0]) on or \(args[0]) off")
      }
      if args[0] == "watch" {
        if let problem = setWatch(on) { Term.fail(problem) }
        print(Term.green("✓") + (on ? " After each macOS update, RemoveMacAI puts back the settings it reset." : " Watching for macOS updates is off."))
      } else {
        let ids = Array(args.dropFirst(2))
        for id in ids where !cleanable.contains(id) { Term.fail("\"\(id)\" can't be cleaned every week. Choose from: \(cleanable.joined(separator: ", "))") }
        if let problem = setWeeklyClean(on ? (ids.isEmpty ? cleanable : ids) : []) { Term.fail(problem) }
        print(Term.green("✓") + (on ? " Every Sunday, RemoveMacAI moves \(load().weeklyClean.joined(separator: ", ")) to the Trash." : " The weekly clean-up is off."))
      }
      return true
    case "check":
      check()
      return true
    case "sweep":
      sweep()
      return true
    default:
      Term.fail("unknown pro command \"\(args[0])\". Use status, activate, confirm, deactivate, watch or clean")
    }
  }

  static func status() {
    let state = load()
    guard state.key != nil else {
      print("RemoveMacAI Pro is off.")
      print("Pro puts back the settings a macOS update resets, and moves files that rebuild themselves to the Trash every week.")
      print(forSale ? "Pro is $49 once, $19 a year or $2.99 a month for up to three Macs. Get a key at \(buyURL(from: "cli-status").absoluteString), then run: removemacai pro activate <key>" : "It isn't on sale yet.")
      return
    }
    if state.paused() {
      print(Term.yellow("RemoveMacAI Pro is paused.") + " Monthly keys are confirmed once a month. Run: removemacai pro confirm")
      return
    }
    print(Term.green("RemoveMacAI Pro is on."))
    if let date = state.confirmBy {
      print("  Confirm again by:     " + date.formatted(date: .abbreviated, time: .omitted))
    }
    print("  After macOS updates:  " + (state.watch ? Term.green("puts settings back") : Term.dim("off")))
    print("  Weekly clean-up:      " + (state.weeklyClean.isEmpty ? Term.dim("off") : Term.green(state.weeklyClean.joined(separator: ", "))))
  }
}
