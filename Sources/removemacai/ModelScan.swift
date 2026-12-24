import Foundation
import UAF

/// One read of the asset service for all sets. A missing inventory, an unknown
/// size and an unreadable folder are independent observations.
struct ModelScan {
  struct Assets {
    var count = 0
    var bytes: Int64? = 0

    var summary: String { "\(count) tracked, \(bytes.map(Term.size) ?? "size unknown")" }

    mutating func add(_ size: Any?) {
      count += 1
      guard let total = bytes, let size, let n = Int64("\(size)"), n >= 0, n <= Int64.max - total else {
        bytes = nil
        return
      }
      bytes = total + n
    }
  }

  enum Block: String {
    case current, legacy, other, unmanaged, absent, unknown

    static func classify(_ value: Any?, forced: Bool) -> Block {
      guard forced else { return value == nil ? .absent : .unmanaged }
      guard let url = value as? String else { return .unknown }
      if url == Profile.blockedURL { return .current }
      if url == Profile.retriedURL + "removemacai-blocked/" { return .legacy }
      return .other
    }
  }

  struct Row {
    let set: ModelSet
    let assets: Assets?
    let folder: Models.FolderState
    let block: Block
    let subscribers: [String]?

    var possibleLeftovers: Bool? {
      guard let assets, folder != .unknown else { return nil }
      return assets.count == 0 && folder == .files
    }
  }

  let modelSets: [Row]
  let otherAssetTypes: [(type: String, assets: Assets)]?

  init(info: [String: Any], folder: (String) -> Models.FolderState, block: (ModelSet) -> Block) {
    let inventory = Self.inventory(info["SystemAssets"])
    let clients = Self.subscribers(info["Subscriptions"])
    modelSets = Catalog.availableModelSets.map { set in
      Row(set: set, assets: inventory.map { $0[set.assetType] ?? Assets() },
        folder: folder(set.assetType), block: block(set),
        subscribers: clients.map { ($0[set.name] ?? []).sorted() })
    }
    let known = Set(Catalog.modelSets.map(\.assetType))
    otherAssetTypes = inventory.map { assets in
      assets.filter { $0.key.hasPrefix("com.apple.MobileAsset.UAF.") && !known.contains($0.key) }
        .sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
  }

  /// A zero count requires a complete inventory. Missing sizes affect only
  /// the byte total for that type, so the count is still useful.
  static func inventory(_ value: Any?) -> [String: Assets]? {
    guard let list = value as? [[String: Any]], !list.isEmpty else { return nil }
    var result: [String: Assets] = [:]
    for asset in list {
      guard let present = asset["isPresentOnDevice"] as? Bool else { return nil }
      if !present { continue }
      guard let meta = asset["metadata"] as? [String: Any],
        let type = meta["AssetType"] as? String, !type.isEmpty, type.rangeOfCharacter(from: .controlCharacters) == nil
      else { return nil }
      result[type, default: Assets()].add(meta["com.apple.UnifiedAssetFramework.UnarchivedSize"] ?? meta["_UnarchivedSize"])
    }
    return result
  }

  /// Subscriptions are grouped by UUID, then client. Only client names for
  /// the catalog's sets appear in the report.
  static func subscribers(_ value: Any?) -> [String: Set<String>]? {
    guard let groups = value as? [String: [String: [[String: Any]]]] else { return nil }
    var result: [String: Set<String>] = [:]
    for group in groups.values {
      for (client, subscriptions) in group {
        guard !client.isEmpty, client.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        for subscription in subscriptions {
          guard let sets = subscription["assetSets"] as? [String: Any] else { return nil }
          for name in sets.keys { result[name, default: []].insert(client) }
        }
      }
    }
    return result
  }

  var otherAssetLines: [String] {
    let title = Term.bold("Other UAF assets outside the model catalog")
    guard let otherAssetTypes else { return [title + "  inventory unknown"] }
    guard !otherAssetTypes.isEmpty else { return [] }
    return [title] + otherAssetTypes.map { "  \($0.type)  \($0.assets.summary)" }
  }

  func json() throws -> Data {
    let rows: [[String: Any]] = modelSets.map { row in
      ["name": row.set.name, "title": row.set.title, "assetType": row.set.assetType,
        "assetCount": row.assets?.count as Any, "trackedBytes": row.assets?.bytes as Any,
        "folder": row.folder.rawValue, "possibleLeftovers": row.possibleLeftovers as Any,
        "downloadBlock": row.block.rawValue, "subscribers": row.subscribers as Any]
    }
    let other: [[String: Any]]? = otherAssetTypes?.map {
      ["assetType": $0.type, "assetCount": $0.assets.count, "trackedBytes": $0.assets.bytes as Any]
    }
    return try JSONSerialization.data(withJSONObject: ["modelSets": rows, "otherAssetTypes": other as Any],
      options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
  }
}

extension Commands {
  static func scan(json: Bool) {
    var error: NSError?
    let info = UAFLoad() ? UAFInformation(&error) as? [String: Any] : nil
    let domain = Profile.downloadDomain as CFString
    let synced = CFPreferencesAppSynchronize(domain)
    let report = ModelScan(info: info ?? [:], folder: { Models.folderState($0) }) { set in
      guard synced else { return .unknown }
      let key = Profile.downloadKey(set) as CFString
      return .classify(CFPreferencesCopyAppValue(key, domain), forced: CFPreferencesAppValueIsForced(key, domain))
    }
    if json {
      do { print(String(decoding: try report.json(), as: UTF8.self)) }
      catch { Term.fail("could not encode the model scan") }
      return
    }

    header()
    for row in report.modelSets {
      print(Term.bold(row.set.title) + "  " + (row.assets?.summary ?? "inventory unknown"))
      let note = row.possibleLeftovers == true ? " (possible leftovers)" : ""
      print("  Folder: \(row.folder.rawValue)\(note)  Download block: \(row.block.rawValue)")
      let clients = row.subscribers.map { $0.isEmpty ? "none" : $0.joined(separator: ", ") }
      print("  Subscribers: \(clients ?? "unknown")")
    }
    let other = report.otherAssetLines
    if !other.isEmpty {
      print()
      for line in other { print(line) }
    }
  }
}
