import AppKit
import CryptoKit
import Foundation

/// The configuration profile that holds every locked setting: Apple
/// Intelligence, the download block for removed models, and the profile
/// tweaks. Removing the profile undoes all of it.
enum Profile {
  static let identifier = "io.github.omlahore.removemacai"
  static let file = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Downloads/RemoveMacAI.mobileconfig")

  // Point the asset service at a folder that doesn't exist for each removed
  // set, so a download fails instead of refilling the disk (technique from
  // pared). It is on Apple's own download server, because macOS gives up at once
  // when a server refuses a file, but retries a closed port for hours (#109).
  static let downloadDomain = "com.apple.MobileAsset"
  static let downloadKeyPrefix = "DownloadServerBaseURLOverride-"
  static let blockedURL = "https://updates.cdn-apple.com/removemacai-blocked/"
  static let retriedURL = "https://127.0.0.1:9/"

  static func downloadKey(_ set: ModelSet) -> String { downloadKeyPrefix + set.assetType }

  static func isDownloadBlock(_ url: String, forced: Bool) -> Bool {
    forced && (url == blockedURL || url == retriedURL + "removemacai-blocked/")
  }

  /// What the profile contains: Apple Intelligence off except the kept
  /// features (nil leaves Apple Intelligence alone), and the profile tweaks.
  struct Contents: Equatable {
    var ai: Set<String>?
    var tweaks: Set<String>

    var isEmpty: Bool { ai == nil && tweaks.isEmpty }
  }

  static func data(keeping kept: Set<String>) throws -> Data {
    try data(Contents(ai: kept, tweaks: installed().tweaks))
  }

  static func data(_ contents: Contents) throws -> Data {
    var restrictions = payload(
      type: "com.apple.applicationaccess", suffix: "restrictions", name: "Restrictions")
    var forced: [String: [String: Any]] = [:]

    if let kept = contents.ai {
      for feature in Catalog.availableFeatures where !kept.contains(feature.id) {
        for key in feature.restrictions { restrictions[key] = false }
        for pref in feature.preferences { forced[pref.domain, default: [:]][pref.key] = pref.off }
      }
      for name in Catalog.setsToRemove(keeping: kept) {
        guard let set = Catalog.modelSet(name) else { continue }
        forced[downloadDomain, default: [:]][downloadKey(set)] = blockedURL
      }
    }
    for tweak in Tweaks.all where contents.tweaks.contains(tweak.id) {
      for change in tweak.changes {
        switch change {
        case .restriction(let key): restrictions[key] = false
        case .forced(let domain, let key, let value): forced[domain, default: [:]][key] = value.object
        default: break
        }
      }
    }
    // A marker of our own, so status can tell the profile is in force and
    // what it was made with.
    var marker: [String: Any] = ["installed": true, "ai": contents.ai != nil, "tweaks": contents.tweaks.sorted().joined(separator: ",")]
    marker["kept"] = (contents.ai ?? []).sorted().joined(separator: ",")
    marker["features"] = Catalog.availableFeatures.map(\.id).sorted().joined(separator: ",")
    forced[identifier] = marker
    let preferences = forced.keys.sorted().map { domain -> [String: Any] in
      var p = payload(
        type: "com.apple.ManagedClient.preferences", suffix: "preferences." + domain,
        name: "Forced settings: \(domain)")
      p["PayloadContent"] = [domain: ["Forced": [["mcx_preference_settings": forced[domain]!]]]]
      return p
    }

    var profile: [String: Any] = [
      "PayloadType": "Configuration",
      "PayloadVersion": 1,
      "PayloadIdentifier": identifier,
      "PayloadUUID": uuid(identifier),
      "PayloadDisplayName": "RemoveMacAI",
      "PayloadDescription":
        "Turns off Apple Intelligence and the settings chosen in RemoveMacAI, and stops removed models downloading again. Remove this profile to undo.",
      "PayloadOrganization": "RemoveMacAI",
      "PayloadScope": "System",
      "PayloadRemovalDisallowed": false,
    ]
    let hasRestrictions = restrictions.keys.contains { $0.hasPrefix("allow") }
    profile["PayloadContent"] = (hasRestrictions ? [restrictions] : []) + preferences
    return try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0)
  }

  private static func payload(type: String, suffix: String, name: String) -> [String: Any] {
    let id = identifier + "." + suffix
    return [
      "PayloadType": type, "PayloadVersion": 1, "PayloadIdentifier": id,
      "PayloadUUID": uuid(id), "PayloadDisplayName": name,
    ]
  }

  /// A stable UUID per payload (version 5 style, from its identifier), so
  /// installing a new version replaces the old one.
  static func uuid(_ name: String) -> String {
    var bytes = Array(Insecure.SHA1.hash(data: Data(name.utf8)).prefix(16))
    bytes[6] = (bytes[6] & 0x0F) | 0x50
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])).uuidString
  }

  struct Installed {
    var on = false
    /// Whether the profile turns Apple Intelligence off. Profiles from
    /// before 1.0 only did that, so a missing flag means yes.
    var ai = false
    var kept: Set<String> = []
    var tweaks: Set<String> = []
    /// The features the profile was made for. Older profiles don't record them.
    var features: Set<String>? = nil
    /// Made before 1.3.4, with a download block that Software Update retries.
    var retries = false
    /// Effective managed blocks, including on profiles without a feature list.
    var blockedModels: Set<String> = []

    var removableModels: [String] {
      guard on, ai, !stale else { return [] }
      return Catalog.setsToRemove(keeping: kept).filter { blockedModels.contains($0) }
    }

    /// Made on an older macOS that lacked some of this one's features, so it
    /// leaves them on and has to be installed again.
    var stale: Bool {
      guard ai, let features else { return false }
      return !Set(Catalog.availableFeatures.map(\.id)).isSubset(of: features)
    }

    var contents: Contents? { on ? Contents(ai: ai && !stale && !retries ? kept : nil, tweaks: tweaks) : nil }

    /// Matching choices alone cannot confirm that the download blocks took effect.
    func matches(_ target: Contents) -> Bool {
      guard contents == target, ai == (target.ai != nil) else { return false }
      guard let kept = target.ai else { return true }
      return blockedModels.isSuperset(of: Catalog.setsToRemove(keeping: kept))
    }
  }

  /// Whether our profile is in force, and what it holds.
  static func installed() -> Installed {
    let domain = identifier as CFString
    let markerSynced = CFPreferencesAppSynchronize(domain)
    guard CFPreferencesAppValueIsForced("installed" as CFString, domain),
      CFPreferencesCopyAppValue("installed" as CFString, domain) as? Bool == true
    else { return Installed() }
    func list(_ key: String) -> Set<String>? {
      guard let s = CFPreferencesCopyAppValue(key as CFString, domain) as? String else { return nil }
      return Set(s.split(separator: ",").map(String.init))
    }
    let flag = CFPreferencesCopyAppValue("ai" as CFString, domain)
    let ai = flag as? Bool ?? (flag == nil)
    let features = CFPreferencesCopyAppValue("features" as CFString, domain) == nil ? nil : (list("features") ?? [])
    let kept = list("kept")
    let downloads = downloadDomain as CFString
    let downloadsSynced = CFPreferencesAppSynchronize(downloads)
    // Even the oldest profiles recorded an explicit kept list. Losing that
    // reading must never grant permission to remove every model.
    let choicesKnown = markerSynced && downloadsSynced && kept != nil
      && CFPreferencesAppValueIsForced("kept" as CFString, domain)
    var result = Installed(on: true, ai: ai, kept: kept ?? [], tweaks: list("tweaks") ?? [], features: features)
    for set in Catalog.modelSets {
      let key = downloadKey(set) as CFString
      guard let url = CFPreferencesCopyAppValue(key, downloads) as? String else { continue }
      if url.hasPrefix(retriedURL) { result.retries = true }
      if choicesKnown && isDownloadBlock(url, forced: CFPreferencesAppValueIsForced(key, downloads)) {
        result.blockedModels.insert(set.name)
      }
    }
    return result
  }

  /// Writes the profile and opens it, so System Settings shows it for approval.
  static func present(_ contents: Contents) throws {
    try data(contents).write(to: file)
    NSWorkspace.shared.open(file)
  }

  static func matches(_ contents: Contents) -> Bool { installed().matches(contents) }
}
