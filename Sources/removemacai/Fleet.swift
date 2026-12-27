import Foundation
import SystemConfiguration

/// `removemacai fleet`: the model removal for Macs set up by an MDM. The MDM
/// installs the profile and runs this as root. It asks nothing, opens no window
/// and tells the MDM how it went with its exit code.
enum Fleet {
  enum Outcome: Int32, CaseIterable {
    case done = 0
    case noProfile = 10
    case noUser = 11
    case modelsRemain = 12
    case noAnswer = 13
    case oldProfile = 14

    var message: String {
      switch self {
      case .done: return "The profile is on, and no models it blocks are left."
      case .noProfile: return "The RemoveMacAI profile isn't on this Mac yet, so no models were deleted. Install the profile, then run this again."
      case .noUser: return "Nobody is logged in. macOS only deletes models while someone is, so run this again later."
      case .modelsRemain: return "The profile is on, but some models are still on this Mac. Run this again, after a restart if macOS says they are in use."
      case .noAnswer: return "Apple's asset service did not answer, so no models were deleted. Run this again later."
      case .oldProfile: return "This macOS has Apple Intelligence features the profile doesn't cover. Export the profile again on a Mac with this macOS version. The models the profile blocks are gone."
      }
    }
  }

  static let defaultWait = 10.0

  static func say(_ message: String) {
    print("RemoveMacAI \(version): \(message)")
    fflush(stdout)
  }

  static func run(waitMinutes: Double) -> Int32 {
    let deadline = Date().addingTimeInterval(waitMinutes * 60)
    if getuid() == 0 {
      var user: uid_t?
      guard wait(until: deadline, { user = consoleUser(); return user != nil }), let user else { return finish(.noUser) }
      return runAsUser(user, minutes: max(0, deadline.timeIntervalSinceNow / 60))
    }
    guard wait(until: deadline, { profileReady(Profile.installed()) }) else { return finish(.noProfile) }
    return finish(deleteBlocked())
  }

  static func finish(_ outcome: Outcome) -> Int32 {
    say(outcome.message)
    return outcome.rawValue
  }

  static func profileReady(_ profile: Profile.Installed) -> Bool { profile.on && profile.ai }

  /// Checks at once, then every 5 seconds until the deadline.
  static func wait(
    until deadline: Date, _ ready: () -> Bool,
    now: () -> Date = Date.init, sleep: (TimeInterval) -> Void = Thread.sleep
  ) -> Bool {
    while !ready() {
      let left = deadline.timeIntervalSince(now())
      guard left > 0 else { return false }
      sleep(min(5, left))
    }
    return true
  }

  /// Whoever is at the Mac, or nil at the login window and in Setup Assistant.
  static func consoleUser() -> uid_t? {
    var uid: uid_t = 0
    let name = SCDynamicStoreCopyConsoleUser(nil, &uid, nil) as String?
    return person(name: name, uid: uid)
  }

  static func person(name: String?, uid: uid_t) -> uid_t? {
    guard let name, !["", "root", "loginwindow", "_mbsetupuser"].contains(name), uid >= 500 else { return nil }
    return uid
  }

  /// macOS offers the service that deletes models inside a login session only,
  /// so root hands the work to the logged-in user.
  static func userArguments(uid: uid_t, program: String, minutes: Double) -> [String] {
    ["asuser", "\(uid)", "/usr/bin/sudo", "-u", "#\(uid)", "-H", program, "fleet", "--wait", String(format: "%.2f", minutes)]
  }

  static func runAsUser(_ uid: uid_t, minutes: Double) -> Int32 {
    guard let program = Bundle.main.executableURL?.resolvingSymlinksInPath().path else {
      say("could not find its own program file")
      return 1
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    process.arguments = userArguments(uid: uid, program: program, minutes: minutes)
    process.currentDirectoryURL = URL(fileURLWithPath: "/")
    process.standardInput = FileHandle.nullDevice
    do { try process.run() } catch {
      say("could not run as the logged-in user: \(error.localizedDescription)")
      return 1
    }
    process.waitUntilExit()
    return process.terminationReason == .exit ? process.terminationStatus : 1
  }

  /// Only the sets whose download the profile blocks: any other would download again.
  static func blockedSets(isForced: (String, String) -> Bool = Prefs.isForced) -> [String] {
    Catalog.availableModelSets.filter { isForced(Profile.downloadDomain, Profile.downloadKey($0)) }.map(\.name)
  }

  static func deleteBlocked(
    sets: [String] = blockedSets(),
    stale: Bool = Profile.installed().stale,
    available: () -> Bool = Models.available,
    present: (String) -> Bool = Models.present,
    total: @escaping ([String]) -> Int64? = { Models.total($0) },
    remove: ([String]) throws -> [(String, String)] = { try Models.remove($0) },
    settle: (() -> Bool) -> Bool = { ready in Fleet.wait(until: Date().addingTimeInterval(30), ready) }
  ) -> Outcome {
    let end: Outcome = stale ? .oldProfile : .done
    let found = sets.filter(present)
    guard !found.isEmpty else { return end }
    guard available() else { return .noAnswer }
    let before = total(found)
    var failures: [(String, String)] = []
    do { failures = try remove(found) } catch { failures = [("", "\(error)")] }
    for (name, reason) in failures {
      say("\(Catalog.modelSet(name)?.title ?? "Models") stayed: \(reason)")
    }
    let empty = settle { total(found) == 0 }
    if let before, let after = total(found), before > after { say("Deleted \(Term.size(before - after)) of models.") }
    return empty && failures.isEmpty ? end : .modelsRemain
  }
}
