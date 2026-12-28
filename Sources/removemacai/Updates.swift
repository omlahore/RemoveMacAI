import Foundation

/// The newest release on GitHub. Only asked when someone chooses Check for
/// Updates, or turned on the weekly check.
enum Updates {
  static let latestURL = URL(string: "https://api.github.com/repos/omlahore/RemoveMacAI/releases/latest")!
  static let releasesPage = URL(string: "https://github.com/omlahore/RemoveMacAI/releases/latest")!

  struct Release {
    let version: String
    let page: URL
    var zip: URL? = nil
  }

  static func zip(in assets: Any?) -> URL? {
    let match = (assets as? [[String: Any]])?.first { $0["name"] as? String == "RemoveMacAI.zip" }
    guard let link = match?["browser_download_url"] as? String, link.hasPrefix("https://github.com/omlahore/RemoveMacAI/releases/download/")
    else { return nil }
    return URL(string: link)
  }

  /// The latest release that isn't a beta, or why it couldn't be read.
  static func latest() async -> Result<Release, Error> {
    var request = URLRequest(url: latestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      // A rate limit or outage still sends a body, so the status comes first.
      if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
        throw UpdateError.status(http.statusCode)
      }
      guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        let tag = json["tag_name"] as? String
      else { throw URLError(.cannotParseResponse) }
      let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
      guard isVersion(version) else { throw UpdateError.notAVersion(tag) }
      let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPage
      return .success(Release(version: version, page: page, zip: zip(in: json["assets"])))
    } catch {
      return .failure(error)
    }
  }

  enum UpdateError: LocalizedError {
    case status(Int)
    case notAVersion(String)

    var errorDescription: String? {
      switch self {
      case .status(403), .status(429): return String(localized: "GitHub is limiting requests right now. Try again in a while.")
      case .status(let code): return String(localized: "GitHub answered with HTTP \(code).")
      case .notAVersion(let tag): return String(localized: "The latest release is tagged \"\(tag)\", which isn't a version number.")
      }
    }
  }

  // MARK: weekly check

  static let label = "io.github.omlahore.removemacai.updates"
  static var weekly: Bool { FileManager.default.fileExists(atPath: Pro.agentPath(label)) }

  static func setWeekly(_ on: Bool) -> String? {
    let problem = on ? Pro.install(label, arguments: ["updates"], weekly: true) : nil
    if !on || problem != nil { Pro.remove(label) }
    return problem
  }

  /// Runs every Sunday: says once that a newer version is out.
  static func weeklyCheck(told key: String = "UpdateToldAbout") {
    let done = DispatchSemaphore(value: 0)
    Task.detached {
      defer { done.signal() }
      guard case .success(let release) = await latest(), isNewer(release.version, than: version),
        UserDefaults.standard.string(forKey: key) != release.version
      else { return }
      UserDefaults.standard.set(release.version, forKey: key)
      Pro.notify(String(localized: "RemoveMacAI \(release.version) is available. Open the app and choose Check for Updates."))
    }
    done.wait()
  }

  /// Numbers separated by dots, optionally followed by a dash and a label, such as 1.2.0-beta.1.
  static func isVersion(_ v: String) -> Bool {
    v.range(of: #"^\d+(\.\d+)*(-[0-9A-Za-z.]+)?$"#, options: .regularExpression) != nil
  }

  /// Whether latest is newer than current. A beta comes before its release,
  /// so 1.2.0 is newer than 1.2.0-beta.1 and 1.1.4 is not.
  static func isNewer(_ latest: String, than current: String) -> Bool {
    func parts(_ v: String) -> (numbers: [Int], beta: String?) {
      let split = v.split(separator: "-", maxSplits: 1).map(String.init)
      return ((split.first ?? "").split(separator: ".").map { Int($0) ?? 0 }, split.count > 1 ? split[1] : nil)
    }
    let a = parts(latest), b = parts(current)
    for i in 0..<max(a.numbers.count, b.numbers.count) {
      let x = i < a.numbers.count ? a.numbers[i] : 0, y = i < b.numbers.count ? b.numbers[i] : 0
      if x != y { return x > y }
    }
    switch (a.beta, b.beta) {
    case (nil, nil): return false
    case (nil, _): return true
    case (_, nil): return false
    case (let x?, let y?): return x.compare(y, options: .numeric) == .orderedDescending
    }
  }
}
