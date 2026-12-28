import Foundation
import Security

/// Downloads a release, checks it and puts it where this app is.
enum Updater {
  static let homebrewCommand = "brew upgrade --cask removemacai"
  static let requirement = """
    anchor apple generic and identifier "\(Pro.appIdentifier)" \
    and certificate leaf[subject.OU] = "5JN4F76YY4" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and notarized
    """

  enum Problem: LocalizedError, Equatable {
    case download, check, system(String), replace

    var errorDescription: String? {
      switch self {
      case .download: return String(localized: "The download didn't finish. Check your connection and try again.")
      case .check: return String(localized: "The download didn't pass the signature check, so RemoveMacAI deleted it.")
      case .system(let needed): return String(localized: "This version needs macOS \(needed) or later.")
      case .replace: return String(localized: "The app couldn't be replaced. The version you have is still in place.")
      }
    }
  }

  enum Route: Equatable { case install, homebrew, download }

  /// How this copy can be updated. Homebrew keeps its own record of the
  /// version, and a copy this user can't replace is updated by hand.
  static func route(
    app: URL, caskrooms: [String] = ["/opt/homebrew/Caskroom/removemacai", "/usr/local/Caskroom/removemacai"],
    problem: String? = Pro.persistentProblem()
  ) -> Route {
    let files = FileManager.default
    guard app.pathExtension == "app", problem == nil else { return .download }
    if caskrooms.contains(where: files.fileExists(atPath:)) { return .homebrew }
    let folder = app.deletingLastPathComponent().path
    return files.isWritableFile(atPath: folder) && files.isWritableFile(atPath: app.path) ? .install : .download
  }

  /// Leaves the new app in place of the old one and returns the folder that
  /// holds the old one, to delete after this app quits.
  static func install(_ release: Updates.Release, over app: URL) async throws -> URL {
    guard let zip = release.zip else { throw Problem.download }
    let files = FileManager.default
    let staging: URL
    do {
      staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
    } catch { throw Problem.replace }
    do {
      let archive = staging.appendingPathComponent("RemoveMacAI.zip")
      do {
        let (file, response) = try await URLSession.shared.download(from: zip)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.download }
        try files.moveItem(at: file, to: archive)
      } catch { throw Problem.download }
      let unpacked = staging.appendingPathComponent("new")
      guard Shell.run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path]).ok else { throw Problem.download }
      let new = unpacked.appendingPathComponent("RemoveMacAI.app")
      try check(new, version: release.version)
      try swap(app, with: new, keeping: staging.appendingPathComponent("old.app"))
      return staging
    } catch {
      try? files.removeItem(at: staging)
      throw error
    }
  }

  static func check(
    _ app: URL, version: String, requirement: String = requirement,
    system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
  ) throws {
    var code: SecStaticCode?
    var rule: SecRequirement?
    let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
      SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess, let rule,
      SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess,
      let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
      info["CFBundleShortVersionString"] as? String == version
    else { throw Problem.check }
    let current = "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
    if let needed = info["LSMinimumSystemVersion"] as? String, Updates.isNewer(needed, than: current) {
      throw Problem.system(needed)
    }
  }

  static func swap(_ app: URL, with new: URL, keeping old: URL) throws {
    let files = FileManager.default
    do { try files.moveItem(at: app, to: old) } catch { throw Problem.replace }
    do { try files.moveItem(at: new, to: app) } catch {
      try? files.moveItem(at: old, to: app)
      throw Problem.replace
    }
  }

  /// Waits for this app to quit, deletes the old copy and opens the new one.
  static func reopen(_ app: URL, deleting staging: URL) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = [
      "-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; /bin/rm -rf "$3"; /usr/bin/open "$2""#,
      "sh", String(getpid()), app.path, staging.path,
    ]
    try? process.run()
  }
}
