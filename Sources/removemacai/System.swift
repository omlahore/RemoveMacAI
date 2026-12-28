import Foundation
import UAF

/// Apple's asset service: how much of each model set is on disk, and removing it.
enum Models {
  static func available() -> Bool {
    UAFLoad() && UAFAssetType(Catalog.foundationModels) != nil
  }

  /// For a catalog set, fall back to the per-set status only when UAF supplies
  /// no inventory dictionary, including when the response has the wrong shape.
  /// An incomplete reading stays unknown because the per-set status can
  /// report 0 for installed sets.
  static func bytes(_ set: String) -> Int64? {
    if let model = Catalog.modelSet(set), let inventory = inventory() {
      return inventory.bytes(for: model.assetType)
    }
    var error: NSError?
    let n = UAFDownloadedBytes(set, &error)
    return n >= 0 ? n : nil
  }

  struct Inventory {
    fileprivate var sizes: [String: Int64] = [:]
    fileprivate var unknownTypes: Set<String> = []
    fileprivate var unidentified = false

    func bytes(for type: String) -> Int64? {
      guard !unidentified, !unknownTypes.contains(type) else { return nil }
      return sizes[type] ?? 0
    }

    func reportsPresent(_ type: String) -> Bool { sizes[type] != nil }
  }

  /// macOS leaves AssetType out of some records and gives only the longer key.
  static func assetType(_ metadata: [String: Any]) -> String? {
    guard let type = (metadata["AssetType"] ?? metadata["com.apple.UnifiedAssetFramework.AssetType"]) as? String,
      !type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return type
  }

  /// A bad presence flag affects only its own type. If a possibly present
  /// record has no type, it could belong to any set. Keep positive evidence
  /// of presence in either case, without reporting partial totals.
  static func parseInventory(_ info: [String: Any]) -> Inventory {
    let assets = info["SystemAssets"] as? [Any] ?? []
    var result = Inventory(unidentified: assets.isEmpty)
    for entry in assets {
      let asset = entry as? [String: Any]
      let present = asset?["isPresentOnDevice"] as? Bool
      if present == false { continue }
      guard let meta = asset?["metadata"] as? [String: Any], let type = assetType(meta)
      else { result.unidentified = true; continue }
      guard present == true else { result.unknownTypes.insert(type); continue }
      let size = meta["com.apple.UnifiedAssetFramework.UnarchivedSize"] ?? meta["_UnarchivedSize"]
      let total = result.sizes[type] ?? 0
      if let size, let n = Int64("\(size)"), n >= 0, n <= Int64.max - total {
        result.sizes[type] = total + n
      } else {
        result.sizes[type] = total
        result.unknownTypes.insert(type)
      }
    }
    return result
  }

  private static let inventoryLock = NSLock()
  private static var cached: (started: ContinuousClock.Instant, expires: ContinuousClock.Instant, value: Inventory?)?

  private static func inventory() -> Inventory? {
    let start = ContinuousClock.now
    if let c = inventoryLock.withLock({ cached }), start < c.expires { return c.value }
    var error: NSError?
    let value = UAFLoad() ? UAFInformation(&error).map { parseInventory($0 as? [String: Any] ?? [:]) } : nil
    // Read outside the lock. A slower request must not replace a newer inventory.
    return inventoryLock.withLock {
      if let c = cached, c.started > start { return c.value }
      cached = (start, .now + .seconds(1), value)
      return value
    }
  }

  /// Whether anything of the set may still be on disk: tracked bytes, or files
  /// in its asset folder.
  static func present(_ set: String) -> Bool {
    let size = bytes(set)
    if (size ?? 0) > 0 { return true }
    guard let model = Catalog.modelSet(set) else { return false }
    if size == nil, inventory()?.reportsPresent(model.assetType) == true { return true }
    return folderHoldsFiles(model.assetType)
  }

  enum FolderState: String { case empty, files, unknown }

  /// Removal still treats an unreadable folder as possibly holding files.
  static func folderHoldsFiles(_ assetType: String, root: String = "/System/Library/AssetsV2") -> Bool {
    folderState(assetType, root: root) != .empty
  }

  /// Whether a set's asset folder has entries beyond its catalogs. macOS will not
  /// list some of these folders, even to an admin, but it still says how many
  /// entries a folder has and whether a named entry exists, so only those are
  /// used. Once the models are removed, a folder keeps at most purpose_auto with
  /// the catalog <folder>.xml and its .purged copy. A missing count or a
  /// purpose_auto that changes while it is checked leaves the result unknown.
  static func folderState(_ assetType: String, root: String = "/System/Library/AssetsV2") -> FolderState {
    let name = assetType.replacingOccurrences(of: ".", with: "_")
    let folder = root + "/" + name
    var info = stat()
    if lstat(folder, &info) != 0 { return errno == ENOENT ? .empty : .unknown }
    guard let top = entryCount(folder) else { return .unknown }
    let purpose = folder + "/purpose_auto"
    if stat(purpose, &info) != 0 {
      guard errno == ENOENT else { return .unknown }
      return top > 0 ? .files : .empty
    }
    guard let before = modified(purpose), let inner = entryCount(purpose) else { return .unknown }
    var catalogs = 0
    for suffix in [".xml", ".xml.purged"] {
      if stat(purpose + "/" + name + suffix, &info) == 0 { catalogs += 1 }
      else if errno != ENOENT { return .unknown }
    }
    guard let after = modified(purpose), after == before else { return .unknown }
    return top > 1 || inner > catalogs ? .files : .empty
  }

  /// Entries in a folder, from its attributes rather than a listing, or nil.
  /// Anything but a folder gets no count back, so it gets nil too.
  static func entryCount(_ path: String) -> Int? {
    var request = attrlist()
    request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
    request.dirattr = attrgroup_t(ATTR_DIR_ENTRYCOUNT)
    var reply: (length: UInt32, count: UInt32) = (0, 0)
    let status = withUnsafeMutableBytes(of: &reply) { getattrlist(path, &request, $0.baseAddress, $0.count, 0) }
    return status == 0 && reply.length >= UInt32(MemoryLayout.size(ofValue: reply)) ? Int(reply.count) : nil
  }

  /// When a folder's entries last changed, or nil.
  static func modified(_ path: String) -> (seconds: Int, nanoseconds: Int)? {
    var info = stat()
    guard stat(path, &info) == 0 else { return nil }
    return (info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
  }

  /// A total is only known when every selected set answered and the sum fits.
  static func total(_ sets: [String], read: (String) -> Int64? = bytes) -> Int64? {
    var total: Int64 = 0
    for set in sets {
      guard let bytes = read(set) else { return nil }
      let (sum, overflow) = total.addingReportingOverflow(bytes)
      guard !overflow else { return nil }
      total = sum
    }
    return total
  }

  /// Splits the sets into those whose asset type still matches the catalog and
  /// those to leave alone, with the reason. Refuses anything outside the catalog.
  static func matching(_ sets: [String], assetType: (String) -> String? = UAFAssetType) throws
    -> (matched: [String], skipped: [(String, String)])
  {
    var matched: [String] = []
    var skipped: [(String, String)] = []
    for name in sets {
      guard let known = Catalog.modelSet(name) else { throw Failure("unknown model set \(name)") }
      let type = assetType(name)
      if type == known.assetType {
        matched.append(name)
      } else if let type {
        skipped.append((name, "its asset type is \(type) on this version of macOS, so it was left alone"))
      } else {
        skipped.append((name, "not found on this version of macOS, so it was left alone"))
      }
    }
    return (matched, skipped)
  }

  /// Removes the downloaded models of these sets, one set per request, so one
  /// the service rejects does not stop the rest. Refuses anything outside the
  /// catalog, and leaves alone any set whose asset type no longer matches it.
  /// Returns the sets that stayed, with the reason.
  @discardableResult
  static func remove(
    _ sets: [String], timeout: TimeInterval = 120, retryDelays: [TimeInterval] = [5, 15],
    assetType: (String) -> String? = UAFAssetType, isPresent: (String) -> Bool = present,
    resetSet: (String, TimeInterval) -> ResetOutcome = { reset($0, timeout: $1) }
  ) throws -> [(String, String)] {
    guard !sets.isEmpty else { throw Failure("no model sets selected") }
    var (matched, failed) = try matching(sets, assetType: assetType)
    for (index, name) in matched.enumerated() where isPresent(name) {
      switch retrying({ resetSet(name, timeout) }, delays: retryDelays) {
      case .done: break
      case .notAllowed:
        // Stop sending resets, but let the caller verify the work already done.
        failed.append((name, "Could not confirm that the profile allows removal. Check the features you kept and the download blocks."))
        for remaining in matched.dropFirst(index + 1) where isPresent(remaining) {
          failed.append((remaining, "Removal stopped because the profile check failed."))
        }
        return failed
      case .locked: failed.append((name, lockedReason))
      case .noAnswer: failed.append((name, "no answer in \(Int(timeout)) seconds"))
      case .failed(let reason): if isPresent(name) { failed.append((name, reason)) }
      }
    }
    return failed
  }

  /// Asks again after each delay while the set is locked.
  static func retrying(
    _ attempt: () -> ResetOutcome, delays: [TimeInterval], sleep: (TimeInterval) -> Void = Thread.sleep
  ) -> ResetOutcome {
    var outcome = attempt()
    for delay in delays where outcome == .locked {
      sleep(delay)
      outcome = attempt()
    }
    return outcome
  }

  static let lockedReason =
    "macOS is still using these models, so it wouldn't delete them yet. Restart your Mac, then run RemoveMacAI again to delete them."

  enum ResetOutcome: Equatable {
    case done, locked, noAnswer, notAllowed
    case failed(String)
  }

  /// Check the live profile before every send, including the fallback after
  /// a refused connection. Both routes share the same timeout.
  static func reset(
    _ name: String, timeout: TimeInterval, installed: () -> Profile.Installed = Profile.installed,
    send: ([String], Bool, @escaping (Error?) -> Void) -> Void = UAFResetAssetSets
  ) -> ResetOutcome {
    let deadline = DispatchTime.now() + timeout
    var fallback = false
    while true {
      guard installed().removableModels.contains(name) else { return .notAllowed }
      guard DispatchTime.now() < deadline else { return .noAnswer }
      let done = DispatchSemaphore(value: 0)
      var failure: NSError?
      send([name], fallback) { error in
        failure = error as NSError?
        done.signal()
      }
      guard done.wait(timeout: deadline) == .success else { return .noAnswer }
      guard let failure else { return .done }
      if !fallback && UAFRefusedConnection(failure) {
        fallback = true
        continue
      }
      return isLocked(failure) ? .locked : .failed("\(failure.localizedDescription) (\(failure.domain) \(failure.code))")
    }
  }

  /// The asset service refuses while something on the Mac holds the set.
  static func isLocked(_ error: NSError) -> Bool {
    error.userInfo["currentLockUsage"] != nil || error.localizedDescription.contains("current locks")
  }
}

/// Whether a feature is off, and whether our profile locks it off.
enum FeatureState: Equatable {
  case lockedOff, off, on, unknown

  var isOff: Bool { self == .lockedOff || self == .off }
}

/// The final verification snapshot, kept separate from reset acknowledgements.
struct ModelRemovalResult {
  let before: Int64?
  let after: Int64?
  let failures: [(String, String)]
  let verified: Bool

  var complete: Bool { failures.isEmpty && verified && after == 0 }

  var deletedBytes: Int64? {
    guard let before, let after else { return nil }
    return max(0, before - after)
  }
}

enum Settings {
  static func state(_ feature: Feature) -> FeatureState {
    let forced =
      feature.restrictions.allSatisfy { isForced("com.apple.applicationaccess", $0, value: false) }
      && feature.preferences.allSatisfy { isForced($0.domain, $0.key, value: $0.off) }
    let locked = forced && (!feature.restrictions.isEmpty || !feature.preferences.isEmpty)
    if locked || lockedByProfile(feature) { return .lockedOff }
    if !feature.preferences.isEmpty,
      feature.preferences.allSatisfy({ value($0.domain, $0.key) == $0.off })
    {
      return .off
    }
    // A feature that is only models is on while its models are on disk.
    if feature.restrictions.isEmpty && feature.preferences.isEmpty {
      return modelState(feature.modelSets)
    }
    return .on
  }

  static func modelState(_ sets: [String], read: (String) -> Int64? = Models.bytes) -> FeatureState {
    let readings = sets.map(read)
    if readings.contains(where: { ($0 ?? 0) > 0 }) { return .on }
    return readings.allSatisfy { $0 == 0 } ? .off : .unknown
  }

  /// Features with no switch of their own (only models) count as locked off
  /// while our profile keeps their models from downloading.
  static func lockedByProfile(_ feature: Feature) -> Bool {
    guard feature.restrictions.isEmpty, feature.preferences.isEmpty else { return false }
    let profile = Profile.installed()
    return profile.on && profile.ai && !profile.kept.contains(feature.id)
  }

  static func isForced(_ domain: String, _ key: String, value: Bool) -> Bool {
    CFPreferencesAppSynchronize(domain as CFString)
    return CFPreferencesAppValueIsForced(key as CFString, domain as CFString)
      && self.value(domain, key) == value
  }

  static func value(_ domain: String, _ key: String) -> Bool? {
    CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? Bool
  }
}

struct Failure: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}
