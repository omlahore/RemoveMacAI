import AppKit
import Foundation
import UAF

/// Checks the parts that must never go wrong, runnable without Xcode:
/// `removemacai selftest`. Touches nothing on the system.
func selfTest() -> Bool {
  let isolated = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)")
  let original = (Engine.folder, Pro.agentsFolder, Shell.restart)
  Engine.folder = isolated
  Pro.agentsFolder = isolated.appendingPathComponent("agents").path
  Shell.restart = { _ in }
  defer {
    (Engine.folder, Pro.agentsFolder, Shell.restart) = original
    Engine.journalBlocked = nil
    try? FileManager.default.removeItem(at: isolated)
  }
  var failed = 0
  func check(_ ok: Bool, _ what: String) {
    print((ok ? Term.green("pass ") : Term.red("FAIL ")) + what)
    if !ok { failed += 1 }
  }
  func throwsFailure(_ body: () throws -> Void) -> Bool {
    do { try body() } catch is Failure { return true } catch { return false }
    return false
  }

  for counts in [[50], [33, 17], [33, 10, 7], [3_200, 960, 480, 160], [133_300, 40_000, 20_000, 6_700], [199_999, 1]] {
    for width in [240.0, 540.0, 764.0] {
      let size = CGSize(width: width, height: 82)
      let rects = SourceAreas.rects(counts: counts, size: size)
      let total = Double(counts.reduce(0, +))
      let accurate = zip(rects, counts).allSatisfy { rect, count in
        abs(rect.width * rect.height / (size.width * size.height) - Double(count) / total) < 0.000001
          && rect.minX >= 0 && rect.minY >= 0 && rect.maxX <= size.width + 0.001 && rect.maxY <= size.height + 0.001
      }
      check(accurate, "source block areas preserve proportions at \(width) points for \(counts.count) sources")
      let mirrored = rects.map { SourceAreas.physical($0, width: width, rightToLeft: true) }
      let rtlAccurate = zip(mirrored, rects).allSatisfy { rtl, ltr in
        rtl.minX >= -0.001 && rtl.maxX <= width + 0.001 && rtl.size == ltr.size
          && abs(rtl.midX + ltr.midX - width) < 0.001
      }
      check(rtlAccurate, "RTL source blocks stay inside the chart at \(width) points for \(counts.count) sources")
    }
  }
  check(SourceAreas.rects(counts: [], size: .zero).isEmpty, "no source data produces no invented areas")
  let sourceScan = KnowledgeGraph.Scan(interactions: 50, apps: [("Messages", 33), ("Mail", 10), ("FaceTime", 5)])
  check(GraphSource.sources(sourceScan).map(\.count) == [33, 10, 5, 2], "source remainder includes unattributed conversations")
  check(GraphSource.sources(.init(interactions: 50)).map(\.count) == [50], "unknown sources retain the exact total")
  check(GraphSource.sources(.init(people: 240)).isEmpty, "people without conversations never create source areas")

  check(!RunState.finished(problems: [], freed: nil).blocksDismissal
    && !RunState.finished(problems: ["sample failure"], freed: nil).blocksDismissal,
    "finished sheets allow dismissal and Quit, including partial failure")
  check(RunState.working("sample").blocksDismissal && RunState.approveProfile(remove: false).blocksDismissal,
    "running and approval sheets retain dismissal protection")
  check(ProLayout.sideBySide(836) && ProLayout.sideBySide(596) && !ProLayout.sideBySide(500),
    "Pro keeps prices beside benefits at default and 840-point windows, stacks only when narrow")
  let onlySnapshots = [StorageItem(id: "sample", title: "sample", detail: "sample", kind: .snapshots, count: 2)]
  check(StorageSelection.summary(onlySnapshots) == String(localized: "\(2) snapshots"),
    "snapshot-only selection reports the count rather than zero bytes")
  check(StorageSelection.summary(onlySnapshots + [.init(id: "files", title: "sample", detail: "sample", bytes: 1000000000)])
    == UISize.of(1000000000) + ", " + String(localized: "\(2) snapshots"),
    "mixed storage selection retains both bytes and unknown-size snapshot count")
  check(GraphInfo.read(journaled: true, access: { .denied }).status == .denied
    && GraphInfo.read(journaled: true, access: { .denied }).scan == nil,
    "denied graph access never supplies zero counts or claims stopped, even with an undo entry")

  check(unknownOption(in: ["RemoveMacAI.mobileconfig", "--bogus"]) == "--bogus"
    && unknownOption(in: ["RemoveMacAI.mobileconfig", "analytics"]) == nil,
    "export distinguishes unknown options from tweak names")
  let invalidProfile = FileManager.default.temporaryDirectory
    .appendingPathComponent("removemacai-export-selftest-\(UUID().uuidString).mobileconfig")
  defer { try? FileManager.default.removeItem(at: invalidProfile) }
  let executable = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
  let invalidExport = Shell.run(executable, ["export", invalidProfile.path, "--bogus"])
  let invalidExportOutput = invalidExport.output.replacingOccurrences(
    of: #"\x1B\[[0-9;]*m"#, with: "", options: .regularExpression)
  check(!invalidExport.ok && invalidExportOutput.contains("error: unknown option --bogus")
    && !FileManager.default.fileExists(atPath: invalidProfile.path),
    "export rejects unknown options without writing a profile")
  let featuresJSON = Shell.run(executable, ["features", "--json"])
  let featureRows = (try? JSONSerialization.jsonObject(with: Data(featuresJSON.output.utf8)) as? [[String: String]]) ?? []
  check(featuresJSON.ok && featureRows.count == Catalog.availableFeatures.count
    && featureRows.allSatisfy { Set($0.keys) == ["id", "title"] }
    && Set(featureRows.compactMap { $0["id"] }) == Set(Catalog.availableFeatures.map(\.id)),
    "features --json lists each feature's id and title for scripts")

  do {
    let foundation = Catalog.modelSets[0]
    let extra = "com.apple.MobileAsset.UAF.Example"
    let subscription = ["assetSets": [foundation.name: true]]
    let info: [String: Any] = [
      "SystemAssets": [
        ["isPresentOnDevice": true, "metadata": ["AssetType": foundation.assetType, "_UnarchivedSize": 25]],
        ["isPresentOnDevice": true, "metadata": ["AssetType": foundation.assetType,
          "com.apple.UnifiedAssetFramework.UnarchivedSize": "100"]],
        ["isPresentOnDevice": false, "metadata": ["AssetType": Catalog.visualModels, "_UnarchivedSize": 1]],
        ["isPresentOnDevice": true, "metadata": ["AssetType": extra]],
        ["isPresentOnDevice": true, "metadata": ["AssetType": "unrelated"]],
      ],
      "Subscriptions": ["group1": ["z": [subscription], "a": [subscription]], "group2": ["z": [subscription]]],
    ]
    let scan = ModelScan(info: info, folder: { _ in .files }, block: { _ in .current })
    let model = scan.modelSets.first { $0.set.name == foundation.name }
    let visual = scan.modelSets.first { $0.set.name == Catalog.visualModels }
    check(scan.modelSets.map(\.set.name) == Catalog.availableModelSets.map(\.name)
      && model?.assets?.bytes == 125 && model?.assets?.count == 2 && model?.possibleLeftovers == false
      && visual?.assets?.bytes == 0 && visual?.possibleLeftovers == true,
      "scan separates tracked assets from files left in a folder")
    check(model?.subscribers == ["a", "z"] && visual?.subscribers == [],
      "scan groups subscribers by set name, without duplicate clients")
    check(scan.otherAssetTypes?.map(\.type) == [extra] && scan.otherAssetTypes?.first?.assets.count == 1
      && scan.otherAssetTypes?.first?.assets.bytes == nil,
      "scan lists only other present UAF types and preserves a missing size")
    let encoded = try scan.json()
    let report = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
    let models = report?["modelSets"] as? [[String: Any]]
    let extras = report?["otherAssetTypes"] as? [[String: Any]]
    check(report?.count == 2 && models?.first?["trackedBytes"] as? Int == 125 && models?.first?["assetCount"] as? Int == 2
      && models?.first?["subscribers"] as? [String] == ["a", "z"] && extras?.first?["trackedBytes"] is NSNull
      && !String(decoding: encoded, as: UTF8.self).contains("group1"),
      "scan JSON contains counts and clients without the subscription identifiers")
    let malformed: [String: Any] = ["SystemAssets": [["isPresentOnDevice": true]], "Subscriptions": ["bad": 1]]
    let unknown = ModelScan(info: malformed, folder: { _ in .unknown }, block: { _ in .unknown })
    let empty = ModelScan(info: ["SystemAssets": [["isPresentOnDevice": false]]],
      folder: { _ in .empty }, block: { _ in .absent })
    check(unknown.otherAssetLines.count == 1 && unknown.otherAssetLines.first?.contains("inventory unknown") == true
      && empty.otherAssetLines.isEmpty && scan.otherAssetLines.last?.contains(extra) == true,
      "scan text distinguishes an unavailable inventory from an empty list of other UAF assets")
    let otherOnly: [String: Any] = ["SystemAssets": [["isPresentOnDevice": true,
      "metadata": ["AssetType": extra, "_UnarchivedSize": 1_400_000_000]]]]
    let clear = ModelScan(info: otherOnly, folder: { _ in .empty }, block: { _ in .current })
    let guidance = clear.otherAssetLines.joined(separator: "\n")
    check(clear.summaryLines == empty.summaryLines && clear.summaryLines.first?.contains("No Apple Intelligence models") == true
      && guidance.contains("Other macOS features") && guidance.contains("Don't delete") && guidance.contains(extra),
      "other UAF assets get their own guidance and do not count as leftover models")
    let files = ModelScan(info: otherOnly, folder: { _ in .files }, block: { _ in .current })
    let unreadable = ModelScan(info: otherOnly, folder: { _ in .unknown }, block: { _ in .current })
    let unverified = ModelScan(info: malformed, folder: { _ in .files }, block: { _ in .current })
    check(files.summaryLines.first?.contains("may contain leftover files") == true
      && unreadable.summaryLines.first?.contains("couldn't be checked") == true
      && unknown.summaryLines.first?.contains("inventory") == true && unverified.summaryLines == unknown.summaryLines,
      "scan distinguishes possible leftovers from unknown folders and inventory")
    let tracked = ModelScan(info: ["SystemAssets": [["isPresentOnDevice": true,
      "metadata": ["AssetType": foundation.assetType]]]], folder: { _ in .empty }, block: { _ in .absent })
    check(tracked.summaryLines.first?.contains("still tracks") == true
      && scan.summaryLines == tracked.summaryLines + files.summaryLines,
      "scan reports tracked models even without a size or alongside possible leftovers")
    let data = try unknown.json()
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let rows = json?["modelSets"] as? [[String: Any]]
    check(json?["otherAssetTypes"] is NSNull && rows?.count == Catalog.availableModelSets.count
      && rows?.allSatisfy { $0["trackedBytes"] is NSNull && $0["assetCount"] is NSNull
        && $0["possibleLeftovers"] is NSNull && $0["subscribers"] is NSNull
        && $0["folder"] as? String == "unknown" } == true,
      "scan JSON preserves unknown inventory, folder and subscription results")
    var amounts = ModelScan.Assets()
    amounts.add(Int64.max)
    amounts.add(1)
    check(amounts.count == 2 && amounts.bytes == nil && ModelScan.inventory([]) == nil
      && ModelScan.inventory([["isPresentOnDevice": false], ["changed": true]]) == nil,
      "overflow and incomplete system inventories cannot produce a misleading size")
    check(ModelScan.Block.classify(Profile.blockedURL, forced: true) == .current
      && ModelScan.Block.classify(Profile.retriedURL + "removemacai-blocked/", forced: true) == .legacy
      && ModelScan.Block.classify(Profile.retriedURL + "other/", forced: true) == .other
      && ModelScan.Block.classify(Profile.blockedURL, forced: false) == .unmanaged
      && ModelScan.Block.classify(nil, forced: false) == .absent,
      "only exact managed download overrides count as RemoveMacAI blocks")
    let root = isolated.appendingPathComponent("scan")
    let purpose = root.appendingPathComponent("test_model/purpose_auto")
    try FileManager.default.createDirectory(at: purpose, withIntermediateDirectories: true)
    try Data().write(to: purpose.appendingPathComponent("test_model.xml"))
    try Data().write(to: purpose.appendingPathComponent("test_model.xml.purged"))
    check(Models.folderState("test.model", root: root.path) == .empty
      && Models.folderState("missing", root: root.path) == .empty,
      "missing folders and folders with just the two catalogs count as empty")
    try Data().write(to: purpose.appendingPathComponent("example.asset"))
    try Data().write(to: root.appendingPathComponent("unknown"))
    check(Models.folderState("test.model", root: root.path) == .files
      && Models.folderState("unknown", root: root.path) == .unknown
      && Models.folderHoldsFiles("unknown", root: root.path),
      "scan distinguishes extra entries from unreadable folders while removal stays conservative")
    check(!Shell.run(executable, ["scan", "--yes"]).ok, "scan rejects options that apply changes")
  } catch { check(false, "model scan fixtures: \(error)") }

  check(unknownCommandMessage("stauts") == "unknown command \"stauts\". Did you mean \"status\"?"
    && unknownCommandMessage("xyzzy") == "unknown command \"xyzzy\"",
    "an unknown command names the typo and only suggests a close match")
  let unknownCommand = Shell.run(executable, ["stauts"])
  let unknownCommandOutput = unknownCommand.output.replacingOccurrences(
    of: #"\x1B\[[0-9;]*m"#, with: "", options: .regularExpression)
  check(unknownCommand.status == 1 && unknownCommandOutput.contains("error: unknown command \"stauts\"")
    && unknownCommandOutput.contains("Did you mean \"status\"?"),
    "an unknown command fails naming the typo instead of printing bare usage")
  let unknownAction = Shell.run(executable, ["background", "of"])
  let unknownActionOutput = unknownAction.output.replacingOccurrences(
    of: #"\x1B\[[0-9;]*m"#, with: "", options: .regularExpression)
  check(unknownAction.status == 1
    && unknownActionOutput.trimmingCharacters(in: .whitespacesAndNewlines) == "error: unknown action \"of\", use off or on",
    "background fails on an unknown action instead of listing items")

  check(Set(Catalog.setsToRemove(keeping: [])) == Set(Catalog.availableModelSets.map(\.name)),
    "off removes every model set this macOS has")
  let keptWriting = Catalog.setsToRemove(keeping: ["writing-tools"])
  check(!keptWriting.contains(Catalog.foundationModels) && keptWriting.contains(Catalog.visualModels),
    "a kept feature keeps the models it needs, and only those")
  check(Catalog.setsToRemove(keeping: Set(Catalog.availableFeatures.map(\.id))).isEmpty,
    "keeping everything removes nothing")
  check(Catalog.removesSharedModel(keeping: []) && Catalog.removesSharedModel(keeping: ["chatgpt"])
    && !Catalog.removesSharedModel(keeping: ["writing-tools"]),
    "keeping Writing Tools leaves Apple's on-device model for other apps")
  check(Catalog.features.allSatisfy { $0.modelSets.allSatisfy { Catalog.modelSet($0) != nil } },
    "every model set a feature names is in the catalog")
  check(Set(Catalog.features.map(\.id)).count == Catalog.features.count, "feature names are unique")
  check(Catalog.availableFeatures.allSatisfy(\.supported)
    && Catalog.availableFeatures.count + Catalog.features.filter { !$0.supported }.count == Catalog.features.count,
    "only Apple Intelligence features this macOS has are offered")
  check(Catalog.availableModelSets.allSatisfy { set in
    Catalog.availableFeatures.contains { $0.modelSets.contains(set.name) }
  }, "only model sets a supported feature needs are offered")
  check(Catalog.setsToRemove(keeping: []).allSatisfy { Catalog.availableModelSets.map(\.name).contains($0) },
    "off never targets a model set this macOS does not have")
  check(throwsFailure { try Models.remove([]) }, "an empty removal is refused before anything is sent")
  check(throwsFailure { try Models.remove(["com.apple.something.else"]) }, "an unknown set is refused")
  let lockError = NSError(
    domain: "com.apple.UnifiedAssetFramework", code: -1,
    userInfo: [NSLocalizedDescriptionKey: "Could not eliminate as there are current locks", "currentLockUsage": [:]])
  check(Models.isLocked(lockError), "the asset service's lock error is recognised")
  check(!Models.isLocked(NSError(domain: "com.apple.UnifiedAssetFramework", code: -1)), "other errors are not taken for a lock")
  check(UAFRefusedConnection(NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionInterrupted))
    && UAFRefusedConnection(NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionInvalid))
    && !UAFRefusedConnection(lockError) && !UAFRefusedConnection(nil)
    && !UAFRefusedConnection(NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionReplyInvalid)),
    "a refused asset service connection is sent again through siriknowledged, other errors are not")
  var attempts = 0
  var waits: [TimeInterval] = []
  let cleared = Models.retrying({ attempts += 1; return attempts < 3 ? .locked : .done }, delays: [5, 15]) { waits.append($0) }
  check(cleared == .done && attempts == 3 && waits == [5, 15], "a locked set is asked again after each wait until it goes")
  attempts = 0
  let stuck = Models.retrying({ attempts += 1; return .locked }, delays: [5, 15]) { _ in }
  check(stuck == .locked && attempts == 3, "a set that stays locked is tried three times, then reported")
  attempts = 0
  _ = Models.retrying({ attempts += 1; return .failed("x") }, delays: [5, 15]) { _ in }
  check(attempts == 1, "other failures are not retried")
  do {
    let name = Catalog.foundationModels
    let blocked = Set(Catalog.availableModelSets.map(\.name))
    let original = Profile.Installed(on: true, ai: true, blockedModels: blocked)
    var live = original
    var sent: [String] = []
    func attempt(_ set: String) -> Models.ResetOutcome {
      Models.reset(set, timeout: 1, installed: { live }) { requested, _, finish in
        sent += requested
        finish(lockError)
      }
    }
    live.kept = ["siri"]
    check(original.removableModels.contains(name) && attempt(name) == .notAllowed && sent.isEmpty,
      "a replacement profile keeping Siri protects its models even before the app reloads")
    live = original
    let outcome = Models.retrying({ attempt(name) }, delays: [5, 15]) { _ in live.kept = ["siri"] }
    check(outcome == .notAllowed && sent == [name], "each retry checks the active profile before sending another reset")
    live = .init()
    check(attempt(name) == .notAllowed && sent == [name], "removing the profile stops further resets")
    live = Profile.Installed(on: true, ai: false, blockedModels: blocked)
    check(attempt(name) == .notAllowed && sent == [name], "a tweaks-only profile cannot authorize model removal")
    live = original
    live.features = Set(Catalog.availableFeatures.map(\.id)).subtracting(["siri"])
    check(attempt(name) == .notAllowed && sent == [name], "a stale profile must be updated before removal")
    live = original
    live.blockedModels = [name]
    check(attempt(Catalog.visualModels) == .notAllowed && live.removableModels == [name] && sent == [name],
      "a profile without a feature list covers only models with a managed download block")
    let target = Profile.Contents(ai: [], tweaks: [])
    check(!live.matches(target) && original.matches(target),
      "matching choices without the required download blocks must go through profile approval again")
    live = original
    live.kept = ["siri"]
    live.blockedModels.remove(name)
    check(live.matches(.init(ai: ["siri"], tweaks: [])),
      "a kept model does not require a download block")
    check(Profile.Installed(on: true, tweaks: ["analytics"]).matches(.init(ai: nil, tweaks: ["analytics"])),
      "a tweaks-only profile needs no model blocks")
    let refused = NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionInterrupted)
    var routes: [Bool] = []
    live = original
    let denied = Models.reset(name, timeout: 1, installed: { live }) { _, fallback, finish in
      routes.append(fallback)
      live.kept = ["siri"]
      finish(refused)
    }
    check(denied == .notAllowed && routes == [false],
      "a replacement profile keeping Siri prevents a second request after a connection failure")
    routes = []
    let recovered = Models.reset(name, timeout: 1, installed: { original }) { _, fallback, finish in
      routes.append(fallback)
      finish(fallback ? nil : refused)
    }
    check(recovered == .done && routes == [false, true],
      "an authorized reset can use the fallback once after a refused connection")
    routes = []
    let unanswered = Models.reset(name, timeout: 0, installed: { original }) { _, fallback, _ in
      routes.append(fallback)
    }
    check(unanswered == .noAnswer && routes.isEmpty, "no reset is sent after its deadline")
    check(Profile.isDownloadBlock(Profile.blockedURL, forced: true)
      && Profile.isDownloadBlock(Profile.retriedURL + "removemacai-blocked/", forced: true)
      && !Profile.isDownloadBlock(Profile.blockedURL, forced: false)
      && !Profile.isDownloadBlock(Profile.retriedURL + "different/", forced: true),
      "only exact managed RemoveMacAI destinations permit model removal")
  }
  let all = Catalog.modelSets.map(\.name)
  let types = Dictionary(uniqueKeysWithValues: Catalog.modelSets.map { ($0.name, $0.assetType) })
  let split = try? Models.matching(all) { $0 == Catalog.spatialModels ? "com.apple.something.else" : types[$0] }
  check(split?.matched == all.filter { $0 != Catalog.spatialModels } && split?.skipped.map { $0.0 } == [Catalog.spatialModels],
    "a set this macOS describes differently is left alone and the rest still go")
  check(!Commands.deleteModels(["test"], step: "test", available: { true },
    matching: { _ in ([], [("test", "incompatible")]) }, total: { _ in 0 }),
    "skipped model sets keep removal incomplete even when no matched models remain")
  check(!Commands.deleteModels(["test", "other"], step: "test", available: { true },
    matching: { _ in (["other"], [("test", "incompatible")]) }, total: { _ in 10 },
    remove: { _, before in ModelRemovalResult(before: before, after: 0, failures: [], verified: true) }),
    "successful removal of matched sets does not hide skipped sets")
  let missing = try? Models.matching(all) { _ in nil }
  check(missing?.matched.isEmpty == true && missing?.skipped.count == all.count,
    "sets this macOS does not have are left alone")
  let parsed = Models.parseInventory(["SystemAssets": [
    ["isPresentOnDevice": true, "metadata": ["AssetType": "a", "_UnarchivedSize": 100]],
    ["isPresentOnDevice": true, "metadata": ["AssetType": "a", "com.apple.UnifiedAssetFramework.UnarchivedSize": "50"]],
    ["isPresentOnDevice": false, "metadata": ["AssetType": "a", "_UnarchivedSize": 999]],
    ["isPresentOnDevice": true, "metadata": ["AssetType": "b"]],
  ]])
  check(parsed.bytes(for: "a") == 150, "the inventory counts only assets that are on disk")
  check(parsed.bytes(for: "b") == nil && parsed.reportsPresent("b"),
    "a missing size does not turn a present asset into a verified zero")
  let absent: [String: Any] = ["isPresentOnDevice": false, "metadata": ["AssetType": "a"]]
  check(Models.parseInventory(["SystemAssets": [absent]]).bytes(for: "a") == 0,
    "a readable inventory with no assets present gives a known zero")
  let longKey = Models.parseInventory(["SystemAssets": [absent, ["isPresentOnDevice": true,
    "metadata": ["com.apple.UnifiedAssetFramework.AssetType": "b", "com.apple.UnifiedAssetFramework.UnarchivedSize": "7"]]]])
  check(longKey.bytes(for: "a") == 0 && longKey.bytes(for: "b") == 7,
    "an asset that names its type only under the longer key keeps every size known")
  let badInventories: [(String, [String: Any])] = [
    ("missing list", [:]),
    ("empty system list", ["SystemAssets": []]),
    ("unexpected list type", ["SystemAssets": "unexpected"]),
    ("missing presence flag", ["SystemAssets": [absent, ["present": true]]]),
    ("missing metadata", ["SystemAssets": [["isPresentOnDevice": true]]]),
    ("empty asset type", ["SystemAssets": [["isPresentOnDevice": true, "metadata": ["AssetType": ""]]]]),
  ]
  for (reason, info) in badInventories {
    check(Models.parseInventory(info).bytes(for: "a") == nil,
      "unreadable inventory keeps model sizes unknown (\(reason))")
  }
  let partial: [Any] = ["changed", absent,
    ["isPresentOnDevice": true, "metadata": ["AssetType": "b", "_UnarchivedSize": 100]]]
  let mixed = Models.parseInventory(["SystemAssets": partial])
  check(mixed.bytes(for: "b") == nil && mixed.reportsPresent("b"),
    "a malformed sibling keeps the size unknown without losing evidence of a present model")

  let sampleSets = ["first", "second"]
  check(Models.total(sampleSets, read: { ["first": Int64(5), "second": 7][$0] }) == 12,
    "known model sizes are added")
  check(Models.total(sampleSets, read: { $0 == "first" ? Int64.max - 1 : 1 }) == Int64.max,
    "an exact maximum model total stays known")
  check(Models.total(sampleSets, read: { $0 == "first" ? Int64.max : 1 }) == nil,
    "a size overflow across model sets keeps the total unknown")
  check(Models.total(sampleSets, read: { _ in 0 }) == 0,
    "known zero sizes stay zero")
  check(Models.total(sampleSets, read: { _ in nil }) == nil,
    "failed size queries do not become zero")
  check(Models.total(sampleSets, read: { $0 == "first" ? 0 : nil }) == nil,
    "one unknown size keeps a zero total unknown")
  check(Models.total(sampleSets, read: { $0 == "first" ? 5 : nil }) == nil,
    "one unknown size does not produce a partial total")
  var emptyReads = 0
  check(Models.total([], read: { _ in emptyReads += 1; return nil }) == 0 && emptyReads == 0,
    "an empty total needs no asset queries")

  check(Settings.modelState(sampleSets, read: { _ in nil }) == .unknown,
    "unavailable model sizes produce an unknown feature state")
  check(Settings.modelState(sampleSets, read: { $0 == "first" ? 0 : nil }) == .unknown,
    "zero and unknown sizes do not turn a feature off")
  check(Settings.modelState(sampleSets, read: { $0 == "first" ? nil : 5 }) == .on,
    "a known downloaded model keeps a feature on")
  check(Settings.modelState(sampleSets, read: { _ in 0 }) == .off,
    "a model-only feature is off when every size is zero")
  check(!FeatureState.unknown.isOff && !FeatureState.on.isOff
    && FeatureState.off.isOff && FeatureState.lockedOff.isOff,
    "unknown feature states do not count as off")
  check(Commands.modelSize(nil).contains("unknown") && Commands.modelSize(0).contains("none")
    && Commands.modelSize(1024).contains(Term.size(1024)),
    "model size labels distinguish unknown, empty and downloaded")

  // Every removal dependency below is fake; no asset service is contacted.
  func simulatedRemoval(before: Int64?, after: Int64?, failures: [(String, String)] = [],
    waitExpires: Bool = false) throws -> ModelRemovalResult
  {
    try Commands.removeModels(sampleSets, before: before, remove: { _ in failures },
      total: { _ in after }, wait: { condition in
        let zero = condition()
        return !waitExpires && zero
      })
  }
  do {
    let badFlag: [String: Any] = ["isPresentOnDevice": "unknown", "metadata": ["AssetType": "other"]]
    let selected: [String: Any] = ["isPresentOnDevice": true, "metadata": ["AssetType": "a", "_UnarchivedSize": 100]]
    let before = Models.parseInventory(["SystemAssets": [selected, badFlag]])
    let after = Models.parseInventory(["SystemAssets": [badFlag]])
    let verified = try simulatedRemoval(before: before.bytes(for: "a"), after: after.bytes(for: "a"))
    check(verified.complete && verified.deletedBytes == 100 && after.bytes(for: "other") == nil,
      "an unrelated asset with an unreadable presence flag does not prevent removal verification")
    let same = Models.parseInventory(["SystemAssets": [selected, ["metadata": ["AssetType": "a"]]]])
    let unconfirmed = try simulatedRemoval(before: 100, after: same.bytes(for: "a"))
    check(!unconfirmed.complete && same.reportsPresent("a") && unconfirmed.deletedBytes == nil,
      "a bad record for the selected type still prevents verification")
    let unknownType = Models.parseInventory(["SystemAssets": [badFlag, ["isPresentOnDevice": true]]])
    check(unknownType.bytes(for: "a") == nil,
      "an unidentified present record prevents a false zero even beside an unrelated type")
    let unknownBefore = try simulatedRemoval(before: nil, after: 0)
    check(unknownBefore.complete && unknownBefore.deletedBytes == nil,
      "removal can be verified without inventing the initial size")
    let unknownAfter = try simulatedRemoval(before: 100, after: nil)
    check(!unknownAfter.complete && unknownAfter.after == nil && unknownAfter.deletedBytes == nil,
      "failed verification does not claim removal or freed space")
    let complete = try simulatedRemoval(before: 100, after: 0)
    check(complete.complete && complete.deletedBytes == 100,
      "verified zero reports the measured removal")

    var verificationReads = 0
    let transient = try Commands.removeModels(sampleSets, before: 100, remove: { _ in [] },
      total: { _ in verificationReads += 1; return verificationReads == 1 ? nil : 0 },
      wait: { condition in
        if condition() { return true }
        return condition()
      })
    check(transient.complete && transient.deletedBytes == 100 && verificationReads == 2,
      "verification waits through an unknown reading and keeps the final snapshot")

    let partial = try simulatedRemoval(before: 100, after: 40,
      failures: [("second", "reset rejected")])
    check(!partial.complete && partial.deletedBytes == 60 && partial.failures.count == 1,
      "partial reset failures preserve measured progress without claiming success")

    let batch = [Catalog.foundationModels, Catalog.visualModels, Catalog.cleanUpModels, Catalog.codeModels]
    var requested: [String] = []
    let interrupted = try Commands.removeModels(batch, before: 100, remove: { sets in
      try Models.remove(sets, retryDelays: [], assetType: { types[$0] }, isPresent: { _ in true }) { name, _ in
        requested.append(name)
        if name == Catalog.foundationModels { return .done }
        if name == Catalog.visualModels { return .locked }
        return .notAllowed
      }
    }, total: { _ in 40 }, wait: { $0() })
    check(requested == [Catalog.foundationModels, Catalog.visualModels, Catalog.cleanUpModels]
      && interrupted.failures.map { $0.0 } == [Catalog.visualModels, Catalog.cleanUpModels, Catalog.codeModels]
      && interrupted.failures.first?.1 == Models.lockedReason,
      "a profile denial preserves earlier failures and leaves subsequent sets alone")
    check(!interrupted.complete && interrupted.deletedBytes == 60,
      "a profile denial still reports measured progress without claiming success")

    for reason in ["reset rejected", "no answer in 120 seconds"] {
      let resetFailure = try simulatedRemoval(before: 100, after: 0, failures: [("second", reason)])
      check(!resetFailure.complete && resetFailure.verified,
        "a reset failure stays incomplete after zero is observed: \(reason)")
    }
    let timedOut = try simulatedRemoval(before: 100, after: 40, waitExpires: true)
    check(!timedOut.complete && !timedOut.verified && timedOut.deletedBytes == 60,
      "verification timeout reports incomplete removal with known progress")
    let unverifiedZero = try simulatedRemoval(before: 100, after: 0, waitExpires: true)
    check(!unverifiedZero.complete && !unverifiedZero.verified,
      "a failed wait cannot become a successful removal")

    for (sets, before) in [([], nil), (sampleSets, Int64(0))] as [([String], Int64?)] {
      var calls = 0
      let skipped = try Commands.removeModels(sets, before: before,
        remove: { _ in calls += 1; return [] }, total: { _ in calls += 1; return nil },
        wait: { _ in calls += 1; return false })
      check(skipped.complete && skipped.after == 0 && calls == 0,
        "empty selections and known zero sizes need no removal or verification")
    }
    var readsAfterThrow = 0
    check(throwsFailure {
      _ = try Commands.removeModels(sampleSets, before: 100,
        remove: { _ in throw Failure("fake reset failure") },
        total: { _ in readsAfterThrow += 1; return 0 },
        wait: { _ in readsAfterThrow += 1; return true })
    } && readsAfterThrow == 0, "throwing resets propagate before verification")
  } catch {
    check(false, "model removal reporting works with fake dependencies: \(error)")
  }

  do {
    let plist = try PropertyListSerialization.propertyList(from: Profile.data(Profile.Contents(ai: [], tweaks: [])), format: nil)
      as! [String: Any]
    let payloads = plist["PayloadContent"] as! [[String: Any]]
    let restrictions = payloads.first { $0["PayloadType"] as? String == "com.apple.applicationaccess" }!
    check(restrictions["allowWritingTools"] as? Bool == false && restrictions["allowAssistant"] as? Bool == false,
      "the profile turns Writing Tools and Siri off")
    let blocks = payloads.first { ($0["PayloadIdentifier"] as? String)?.hasSuffix(".com.apple.MobileAsset") == true }!
    let content = (blocks["PayloadContent"] as! [String: Any])["com.apple.MobileAsset"] as! [String: Any]
    let settings = ((content["Forced"] as! [[String: Any]])[0]["mcx_preference_settings"]) as! [String: String]
    check(settings.count == Catalog.availableModelSets.count && settings.values.allSatisfy { $0 == Profile.blockedURL && !$0.hasPrefix(Profile.retriedURL) },
      "the profile blocks downloads for every removed set")
    let uuids = payloads.compactMap { $0["PayloadUUID"] as? String } + [plist["PayloadUUID"] as! String]
    check(Set(uuids).count == uuids.count && Profile.uuid("a") == Profile.uuid("a"),
      "payload UUIDs are unique and stable")
    let marker = payloads.first { ($0["PayloadIdentifier"] as? String)?.hasSuffix(".\(Profile.identifier)") == true }!
    let recorded = ((((marker["PayloadContent"] as! [String: Any])[Profile.identifier] as! [String: Any])["Forced"]
      as! [[String: Any]])[0]["mcx_preference_settings"] as! [String: Any])["features"] as? String
    check(recorded == Catalog.availableFeatures.map(\.id).sorted().joined(separator: ","),
      "the profile records the features it was made for")
    let all = Set(Catalog.availableFeatures.map(\.id))
    check(Profile.Installed(on: true, ai: true, features: all.subtracting(["siri"])).stale
      && !Profile.Installed(on: true, ai: true, features: all).stale
      && !Profile.Installed(on: true, ai: true).stale
      && Profile.Installed(on: true, ai: true, features: []).contents?.ai == nil,
      "a profile made before macOS gained features is installed again")
    let old = Profile.Installed(on: true, ai: true, kept: ["siri"], tweaks: ["analytics"], features: all, retries: true)
    var oldSnapshot = Snapshot()
    oldSnapshot.profile = old
    let renewed = Plan.make(wanted: ["analytics"], ai: ["siri"], snapshot: oldSnapshot) { $0.id == "analytics" ? .applied : .notApplied }
    check(old.contents == Profile.Contents(ai: nil, tweaks: ["analytics"])
      && renewed.profile == Profile.Contents(ai: ["siri"], tweaks: ["analytics"]) && renewed.apply.isEmpty && renewed.revert.isEmpty,
      "a profile with the old download block is replaced, and keeps its choices")

    let keep = try PropertyListSerialization.propertyList(from: Profile.data(Profile.Contents(ai: ["writing-tools"], tweaks: [])), format: nil)
      as! [String: Any]
    let kr = (keep["PayloadContent"] as! [[String: Any]]).first { $0["PayloadType"] as? String == "com.apple.applicationaccess" }!
    check(kr["allowWritingTools"] == nil && kr["allowGenmoji"] as? Bool == false, "a kept feature is left alone")
  } catch {
    check(false, "the profile builds: \(error)")
  }

  do {
    check(Mobile.Device(argument: "ios") == .iPhone && Mobile.Device(argument: "ipados") == .iPad
      && Mobile.Device(argument: "phone") == nil,
      "iphone and ipad profile targets accept the OS names")
    check(Set(Mobile.features.map(\.id)).count == Mobile.features.count, "iPhone and iPad feature names are unique")
    let phone = try PropertyListSerialization.propertyList(from: Mobile.data(keeping: [], device: .iPhone), format: nil) as! [String: Any]
    let pad = try PropertyListSerialization.propertyList(from: Mobile.data(keeping: ["writing-tools"], device: .iPad), format: nil) as! [String: Any]
    check(phone["PayloadScope"] == nil && pad["PayloadScope"] == nil
      && phone["PayloadRemovalDisallowed"] as? Bool == false,
      "an iPhone or iPad profile is removable and is not a Mac system profile")
    let phonePayloads = phone["PayloadContent"] as! [[String: Any]]
    let padPayloads = pad["PayloadContent"] as! [[String: Any]]
    let phoneRestrictions = phonePayloads[0]
    let padRestrictions = padPayloads[0]
    check(phonePayloads.count == 1 && phonePayloads[0]["PayloadType"] as? String == "com.apple.applicationaccess"
      && padPayloads.count == 1,
      "an iPhone profile carries restrictions only, with no Mac preference payloads")
    check(phoneRestrictions["allowWritingTools"] as? Bool == false
      && phoneRestrictions["allowAssistant"] as? Bool == false
      && phoneRestrictions["allowSiriAI"] as? Bool == false
      && phoneRestrictions["allowImageWand"] as? Bool == false
      && phoneRestrictions["allowVisualIntelligenceSummary"] as? Bool == false
      && phoneRestrictions["allowDiagnosticSubmission"] == nil,
      "an iPhone profile turns Writing Tools, Siri, Image Wand, and Visual Intelligence summaries off")
    check(padRestrictions["allowWritingTools"] == nil
      && padRestrictions["allowGenmoji"] as? Bool == false
      && padRestrictions["allowImageWand"] as? Bool == false
      && padRestrictions["allowExternalIntelligenceIntegrations"] as? Bool == false
      && padRestrictions["allowVisualIntelligenceSummary"] as? Bool == false,
      "a kept iPad feature is left alone and iPad turns Visual Intelligence summaries off")
    let phoneDescription = phone["PayloadDescription"] as? String ?? ""
    check(phoneDescription.contains("Mail can still write them on its own")
      && phoneDescription.contains("Visual Intelligence summaries")
      && phoneDescription.contains("Shared iPad ignores them")
      && !phoneDescription.contains("any device"),
      "the profile names its Mail and Visual Intelligence limits and does not promise Siri AI on Shared iPad")
  } catch {
    check(false, "the iPhone and iPad profiles build: \(error)")
  }
  // The debloater catalog.
  check(Set(Tweaks.all.map(\.id)).count == Tweaks.all.count, "tweak names are unique")
  let changeKeys = Tweaks.all.flatMap { $0.changes.map(\.key) }
  check(Set(changeKeys).count == changeKeys.count, "no two tweaks change the same setting")
  check(Tweaks.all.allSatisfy { !$0.changes.isEmpty && ($0.changes.allSatisfy(\.inProfile) || !$0.inProfile) },
    "a tweak is either all profile or all local")
  // Restriction keys Apple only accepts from an MDM server; one of these
  // makes macOS reject the whole profile (device-management Release-v27.0).
  let mdmOnly: Set<String> = [
    "allowedExternalIntelligenceWorkspaceIDs", "allowRosettaUsageAwareness", "allowSafariHistoryClearing",
    "allowSafariPrivateBrowsing", "forceBypassScreenCaptureAlert",
  ]
  let profileKeys = Tweaks.all.flatMap(\.changes).compactMap { c -> String? in
    if case .restriction(let k) = c { return k } else { return nil }
  } + Catalog.features.flatMap(\.restrictions)
  check(mdmOnly.isDisjoint(with: profileKeys), "the profile uses no key that needs an MDM server")
  check(Set(Tweaks.preset(.recommended).map(\.id)).isSubset(of: Set(Tweaks.preset(.privacy).map(\.id))),
    "maximum privacy includes everything in recommended")
  check(Set(Tweaks.all.map(\.id)).isDisjoint(with: Set(Catalog.features.map(\.id))),
    "tweak names don't clash with Apple Intelligence feature names")
  check(PlistValue.bool(true).matches(1 as NSNumber) && PlistValue.bool(false).matches(0 as NSNumber)
    && !PlistValue.bool(true).matches(0 as NSNumber) && PlistValue.int(2).matches(2 as NSNumber)
    && PlistValue.double(0).matches(0 as NSNumber) && !PlistValue.string("SCcf").matches(nil),
    "stored values match whether they were written as bools or numbers")
  check(PlistValue(kCFBooleanTrue) == .bool(true) && PlistValue(3 as NSNumber) == .int(3)
    && PlistValue(0.5 as NSNumber) == .double(0.5) && PlistValue("a" as NSString) == .string("a"),
    "stored values keep their types")
  check(Change.pref("com.apple.dock", "autohide-delay", .double(0)).command
    == "defaults write com.apple.dock \"autohide-delay\" -float 0.0", "commands are shown as defaults would take them")

  do {
    let contents = Profile.Contents(ai: nil, tweaks: ["analytics", "lookup-suggestions"])
    let plist = try PropertyListSerialization.propertyList(from: Profile.data(contents), format: nil) as! [String: Any]
    let payloads = plist["PayloadContent"] as! [[String: Any]]
    let restrictions = payloads.first { $0["PayloadType"] as? String == "com.apple.applicationaccess" }
    check(restrictions?["allowDiagnosticSubmission"] as? Bool == false && restrictions?["allowWritingTools"] == nil,
      "a tweak-only profile restricts the tweaks and leaves Apple Intelligence alone")
    check(!payloads.contains { ($0["PayloadIdentifier"] as? String)?.hasSuffix(".com.apple.MobileAsset") == true },
      "a tweak-only profile blocks no model downloads")
    let marker = payloads.first { ($0["PayloadIdentifier"] as? String)?.hasSuffix(".preferences.\(Profile.identifier)") == true }
    let markerSettings = ((marker?["PayloadContent"] as? [String: Any])?[Profile.identifier] as? [String: Any])
      .flatMap { ($0["Forced"] as? [[String: Any]])?.first?["mcx_preference_settings"] as? [String: Any] }
    check(markerSettings?["ai"] as? Bool == false && markerSettings?["tweaks"] as? String == "analytics,lookup-suggestions",
      "the profile records which tweaks it holds")
    let lookup = payloads.first { ($0["PayloadIdentifier"] as? String)?.hasSuffix(".com.apple.lookup.shared") == true }
    check(lookup != nil, "forced tweak preferences are in the profile")
  } catch {
    check(false, "the tweak profile builds: \(error)")
  }

  check(Commands.appInstall(undo: "curl x | bash -s revert") == "curl x | bash -s app", "the one-line installer offers the app with the same command")
  check(Commands.appInstall(undo: nil) == nil, "a brew or source install isn't told to install the app")
  check(Storage.uniqueName("a.app", in: "/nonexistent-folder") == "a.app", "trash names stay as they are when free")
  check(Storage.uniqueName("a.db", in: "/nonexistent-folder", avoiding: ["a.db"]) == "a 2.db", "a name already given to another item in the batch is numbered")
  check(Storage.uniqueName("a.db", in: "/nonexistent-folder", avoiding: ["a.db", "a 2.db"]) == "a 3.db", "numbering skips names already given in the batch")
  check(Storage.trashMoves(["/x/Cache.db", "/y/cache.db"], to: "/nonexistent-folder") == [
    "/bin/mv -f '/x/Cache.db' '/nonexistent-folder/Cache.db'",
    "/bin/mv -f '/y/cache.db' '/nonexistent-folder/cache 2.db'",
  ], "names that differ only in capitals don't share a Trash name")
  let script = BackgroundItem(label: "com.example.sync", plist: "", program: "/bin/bash",
    arguments: ["/bin/bash", "/Users/x/bin/sync.sh"], system: false)
  let helper = BackgroundItem(label: "dev.orbstack.OrbStack.privhelper", plist: "",
    program: "/Library/PrivilegedHelperTools/dev.orbstack.OrbStack.privhelper", system: true)
  check(script.owner == "sync.sh" && helper.owner == "OrbStack", "background items are named after what they run")
  let goneApp = BackgroundItem(label: "com.example.gone", plist: "", program: "/Applications/Gone-\(UUID().uuidString).app/Contents/MacOS/helper", system: false)
  let goneScript = BackgroundItem(label: "com.example.gone-script", plist: "", program: "/bin/bash",
    arguments: ["/bin/bash", "/nonexistent-\(UUID().uuidString)/sync.sh"], system: false)
  let present = BackgroundItem(label: "com.example.present", plist: "", program: "/bin/bash",
    arguments: ["/bin/bash", "/bin/sh"], system: false)
  let bare = BackgroundItem(label: "com.example.bare", plist: "", program: "helper", system: false)
  check(goneApp.isLeftover && goneScript.isLeftover && !present.isLeftover && !bare.isLeftover,
    "a background item is left over only when what it runs is gone")
  let inline = BackgroundItem(label: "com.example.inline", plist: "", program: "/bin/bash",
    arguments: ["/bin/bash", "-c", "echo ok", "/nonexistent-\(UUID().uuidString)"], system: false)
  let inlineScript = BackgroundItem(label: "com.example.inline-script", plist: "", program: "/bin/sh",
    arguments: ["/bin/sh", "-c", "/bin/sh --version"], system: false)
  let optioned = BackgroundItem(label: "com.example.optioned", plist: "", program: "/bin/zsh",
    arguments: ["/bin/zsh", "-l", "/nonexistent-\(UUID().uuidString)/sync.sh"], system: false)
  check(!inline.isLeftover && !inlineScript.isLeftover && optioned.isLeftover,
    "a command run with -c is never judged left over, and options before a script are skipped")
  let locked = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-locked-\(UUID().uuidString)")
  try? FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o000])
  defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path); try? FileManager.default.removeItem(at: locked) }
  check(!BackgroundItem.confirmedMissing(locked.appendingPathComponent("helper").path)
    && BackgroundItem.confirmedMissing("/nonexistent-\(UUID().uuidString)/helper"),
    "a path RemoveMacAI can't look into doesn't count as missing")

  let ranAll = Shell.run("/bin/sh", ["-c", Shell.adminScript(["false", "echo second"])])
  check(!ranAll.ok && ranAll.output.contains("second"), "one failed administrator step doesn't skip the rest")
  let exited = Shell.run("/bin/sh", ["-c", Shell.adminScript(["exit 3", "echo after-exit"])])
  check(!exited.ok && exited.output.contains("after-exit"), "a step that exits doesn't stop the rest")
  let toolFolder = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-cli-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: toolFolder) }
  let toolLink = toolFolder.appendingPathComponent("bin/removemacai").path
  let binary = "/Applications/Remove Mac AI's.app/Contents/MacOS/RemoveMacAI"
  let linked = Shell.run("/bin/sh", ["-c", Shell.adminScript(CommandLineTool.commands(linking: binary, at: toolLink))])
  let relinked = Shell.run("/bin/sh", ["-c", Shell.adminScript(CommandLineTool.commands(linking: binary, at: toolLink))])
  check(linked.ok && relinked.ok && (try? FileManager.default.destinationOfSymbolicLink(atPath: toolLink)) == binary,
    "the command line tool links to the app, even from a path with spaces and quotes")
  let toolFile = toolFolder.appendingPathComponent("bin/other").path
  FileManager.default.createFile(atPath: toolFile, contents: Data("keep".utf8))
  let refused = Shell.run("/bin/sh", ["-c", Shell.adminScript(CommandLineTool.commands(linking: binary, at: toolFile))])
  check(!refused.ok && refused.output.contains("isn't a link") && (try? String(contentsOfFile: toolFile, encoding: .utf8)) == "keep",
    "the command line tool never replaces a file that isn't a link")
  check(Shell.run("/bin/sh", ["-c", Shell.adminScript(["true", "true"])]).ok, "administrator steps succeed together")
  check(Updates.isNewer("1.2.0", than: "1.2.0-beta.1") && !Updates.isNewer("1.1.4", than: "1.2.0-beta.1")
    && Updates.isNewer("1.2.0-beta.10", than: "1.2.0-beta.9") && !Updates.isNewer("1.2.0-beta.1", than: "1.2.0")
    && Updates.isNewer("1.10.0", than: "1.9.9") && !Updates.isNewer("1.1.4", than: "1.1.4"),
    "update checks treat a beta as older than its release and compare numbers as numbers")
  check(Updates.isVersion("1.2.0") && Updates.isVersion("1.2.0-beta.1") && !Updates.isVersion("")
    && !Updates.isVersion("latest") && !Updates.isVersion("1.2.") && !Updates.isNewer("", than: "1.2.0"),
    "an update check only accepts version numbers, and an empty one can't crash it")
  checkUpdater(in: toolFolder, check: check)
  let accents: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .systemPink, .systemGray]
  check(accents.allSatisfy { color in
    [true, false].allSatisfy { dark in
      let page = dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 1) : NSColor(srgbRed: 0.95, green: 0.95, blue: 0.95, alpha: 1)
      return AppStyle.contrast(AppStyle.readable(color, dark: dark), page) >= 4.5
    }
  } && AppStyle.chosenAccent(nil) == nil && AppStyle.chosenAccent(0) != nil,
    "links stay readable in every accent color, and Multicolor keeps the app's own")
  check(Term.pad("abc", 5) == "abc  " && Term.pad("abcdef", 5) == "abcdef ", "columns never run together")
  check(Term.colorEnabled(env: [:], tty: true) && !Term.colorEnabled(env: [:], tty: false),
    "color follows the terminal when neither NO_COLOR nor CLICOLOR_FORCE is set")
  check(!Term.colorEnabled(env: ["NO_COLOR": ""], tty: true)
    && !Term.colorEnabled(env: ["NO_COLOR": "", "CLICOLOR_FORCE": "1"], tty: true),
    "NO_COLOR turns color off, even when forced or on a terminal")
  check(Term.colorEnabled(env: ["CLICOLOR_FORCE": "1"], tty: false)
    && !Term.colorEnabled(env: ["CLICOLOR_FORCE": "0"], tty: true),
    "CLICOLOR_FORCE turns color on and off regardless of the terminal")
  check(Term.paint("x", "31", useColor: true).contains("\u{1B}[31m") && !Term.paint("x", "31", useColor: false).contains("\u{1B}"),
    "stderr text is only colored when its own stream allows it")
  check(Term.size(999_999_999) == "1.0 GB" && Term.size(999_500_000) == "1.0 GB"
    && Term.size(999_499_999) == "999 MB" && Term.size(1_000_000_000) == "1.0 GB"
    && Term.size(5_000_000) == "5 MB", "sizes that round to 1000 MB are shown in GB")
  check(Storage.isAppleCache("/x/com.apple.Safari") && Storage.isAppleCache("/x/CloudKit")
    && Storage.isAppleCache("/x/GeoServices") && !Storage.isAppleCache("/x/Homebrew")
    && !Storage.isAppleCache("/x/com.google.Chrome"), "macOS caches without the com.apple. prefix are left alone")
  check(Storage.soundLibraryUsers(["com.apple.finder": "Finder", "com.example.missing": "Missing"],
    installed: { $0 == "com.apple.finder" }) == ["Finder"],
    "apps that share the sound library are found by bundle identifier")
  let updater = BackgroundItem(label: "com.google.GoogleUpdater.wake", plist: "",
    program: "/Users/x/Library/Application Support/Google/GoogleUpdater/Current/GoogleUpdater.app/Contents/MacOS/GoogleUpdater",
    system: false)
  check(updater.isUpdater && updater.warning == nil && !helper.isUpdater && helper.warning != nil,
    "helpers that aren't updaters carry a warning")
  let vpn = BackgroundItem(label: "com.example.vpn", plist: "", program: "/Library/Example Updates/vpnd",
    arguments: ["/Library/Example Updates/vpnd", "--check-updates"], system: true)
  check(!vpn.isUpdater && vpn.warning != nil, "an unrelated mention of updates keeps the warning")
  MainActor.assumeIsolated {
    let model = AppModel()
    model.modelBytes = ["first": 5]
    check(model.modelBytes(["first"]) == 5 && model.modelBytes(["first", "second"]) == nil,
      "the review sheet shows a model size only when every set has a reading")
    model.snapshot.profile = .init(on: true, ai: true, blockedModels: Set(Catalog.availableModelSets.map(\.name)))
    model.loadingModels = false
    model.modelBytes = [:]
    check(!model.hasLeftoverModels, "an unknown size alone does not offer model deletion")
    model.uncountedModelsOnDisk = [Catalog.foundationModels]
    check(model.hasLeftoverModels && model.modelTotal == nil && model.leftoverBytes == nil,
      "an uncounted model on disk keeps both deletion controls available without claiming a size")
    model.snapshot.profile.kept = ["siri"]
    check(!model.hasLeftoverModels, "a kept feature still protects an uncounted model")
    model.uncountedModelsOnDisk = []
    model.modelBytes = Dictionary(uniqueKeysWithValues: Catalog.availableModelSets.map { ($0.name, Int64(0)) })
    model.modelBytes[Catalog.visualModels] = 100
    check(model.hasLeftoverModels && model.leftoverBytes == 100, "known removable model sizes still work")
    model.snapshot.profile.blockedModels.remove(Catalog.visualModels)
    check(!model.hasLeftoverModels && model.leftoverBytes == 0 && model.modelTotal == 100,
      "an unblocked model stays in the disk total without being offered or counted for removal")
    model.modelBytes[Catalog.foundationModels] = 300
    model.modelBytes[Catalog.cleanUpModels] = 70
    model.snapshot.profile.blockedModels = [Catalog.visualModels]
    check(model.hasLeftoverModels && model.leftoverBytes == 100 && model.modelTotal == 470,
      "only the Visual models can go when Siri is kept and Clean Up has no download block")
    check(model.keptModelBytes == 300 && !model.unusedModelsBlocked,
      "an unblocked set does not inflate the space required by kept features")
    check(model.plannedModelBytes(keeping: ["siri"]) == 0,
      "reusing the same feature choices does not promise a new model removal")
    let profile = model.snapshot.profile
    model.snapshot.profile = .init()
    check(model.plannedModelBytes(keeping: ["siri"]) == 170 && model.plannedModelBytes(keeping: []) == 470,
      "the recommended estimate excludes models for kept features while turning everything off includes them")
    model.snapshot.profile = profile
    model.snapshot.profile.kept = []
    model.modelBytes = model.modelBytes.mapValues { _ in 0 }
    check(model.keptModelBytes == 0 && !model.unusedModelsBlocked,
      "an empty disk does not imply that every download is blocked")
    model.snapshot.profile.blockedModels = Set(Catalog.availableModelSets.map(\.name))
    check(model.unusedModelsBlocked, "a complete profile can confirm that all unused models are blocked")
    model.modelBytes[Catalog.foundationModels] = Int64.max
    model.modelBytes[Catalog.visualModels] = 1
    check(model.modelTotal == nil && model.leftoverBytes == nil && model.hasLeftoverModels,
      "an overflowing total does not hide removable models or advertise a size")
    model.snapshot.profile.kept = ["siri"]
    check(model.keptModelBytes == Int64.max && model.leftoverBytes == 1,
      "kept and removable subtotals can be known even when the combined size overflows")
    model.snapshot.profile.kept.insert("genmoji")
    check(model.keptModelBytes == nil && model.leftoverBytes == 0,
      "an overflowing kept-feature total stays unknown without changing which models are removable")
    model.snapshot.profile.kept = []
    if Catalog.availableModelSets.contains(where: { $0.name == Catalog.spatialModels }) {
      model.snapshot.profile.features = Set(Catalog.availableFeatures.map(\.id)).subtracting(["spatial-photos"])
      model.uncountedModelsOnDisk = [Catalog.spatialModels]
      model.modelBytes = [:]
      check(!model.hasLeftoverModels && !model.unusedModelsBlocked,
        "a pre-Spatial Photos profile cannot offer the newly supported set or confirm its block")
    }
  }
  // The journal, in a temporary folder instead of the real one.
  let realFolder = Engine.folder
  let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)")
  try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
  Engine.folder = scratch
  check(Engine.loadJournal().entries.isEmpty && Engine.journalBlocked == nil,
    "only a missing journal starts empty")
  var excludesOtherWriter = false
  _ = Engine.locked {
    let other = open(scratch.appendingPathComponent("journal.lock").path, O_RDWR)
    if other >= 0 {
      excludesOtherWriter = flock(other, LOCK_EX | LOCK_NB) != 0 && errno == EWOULDBLOCK
      close(other)
    }
    return []
  }
  let released = open(scratch.appendingPathComponent("journal.lock").path, O_RDWR)
  check(excludesOtherWriter && released >= 0 && flock(released, LOCK_EX | LOCK_NB) == 0,
    "journal writers exclude one another and release the lock after returning")
  if released >= 0 { close(released) }
  for _ in 0..<2 {
    try? Data("garbage".utf8).write(to: Engine.journalURL)
    _ = Engine.loadJournal()
  }
  let kept = (try? FileManager.default.contentsOfDirectory(atPath: scratch.path)) ?? []
  check(kept.filter { $0.hasPrefix("journal-unreadable-") }.count == 2 && Engine.journalBlocked == nil,
    "unreadable journals are each kept aside under their own name")
  if getuid() != 0 {
    try? Data("garbage".utf8).write(to: Engine.journalURL)
    try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: scratch.path)
    _ = Engine.loadJournal()
    Engine.save(Engine.Journal())
    check(Engine.journalBlocked != nil && (try? Data(contentsOf: Engine.journalURL)) == Data("garbage".utf8)
      && !Engine.runLocal(Plan()).isEmpty,
      "a journal that can't be moved aside is never overwritten and blocks changes")
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scratch.path)
  }
  try? FileManager.default.removeItem(at: Engine.journalURL)
  try? FileManager.default.createDirectory(at: Engine.journalURL, withIntermediateDirectories: false)
  _ = Engine.loadJournal()
  check(Engine.journalBlocked != nil && !Engine.runLocal(Plan()).isEmpty && !Engine.revertAll().isEmpty,
    "a journal read error blocks Apply and Undo Everything")
  try? FileManager.default.removeItem(at: Engine.journalURL)
  _ = Engine.loadJournal()
  if getuid() != 0 {
    Engine.save(Engine.Journal())
    try? FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: Engine.journalURL.path)
    _ = Engine.loadJournal()
    check(Engine.journalBlocked != nil && !Engine.save(Engine.Journal()),
      "an unreadable journal in a writable folder is never replaced")
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Engine.journalURL.path)
    _ = Engine.loadJournal()
    _ = Engine.locked { [] }
    try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: scratch.path)
    let realWrite = Engine.writePref
    var writes = 0
    Engine.writePref = { _, _, _, _ in writes += 1; return true }
    var plan = Plan()
    plan.apply = [Tweaks.tweak("path-bar")!]
    check(!Engine.runLocal(plan).isEmpty && writes == 0,
      "failed journal persistence stops before changing a preference")
    Engine.writePref = realWrite
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scratch.path)
    _ = Engine.loadJournal()
  }
  try? FileManager.default.removeItem(at: scratch)
  Engine.folder = realFolder
  Engine.journalBlocked = nil

  do {
    let realApp = MusicLaunch.app
    let realLaunchctl = Engine.launchctl
    Engine.folder = scratch
    MusicLaunch.app = scratch.appendingPathComponent("Music.app")
    defer {
      Engine.folder = realFolder
      MusicLaunch.app = realApp
      Engine.launchctl = realLaunchctl
      try? FileManager.default.removeItem(at: scratch)
    }
    var disabled: Set<String> = ["com.example.unrelated"]
    var running = Set<String>()
    var failEnable = Set<String>()
    var failStop = false
    Engine.launchctl = { args in
      let label = args.last?.split(separator: "/").last.map(String.init) ?? ""
      switch args.first {
      case "print-disabled":
        return .init(status: 0, output: disabled.sorted().map { "\"\($0)\" => disabled" }.joined(separator: "\n"))
      case "print": return .init(status: running.contains(label) ? 0 : 113, output: "")
      case "disable": disabled.insert(label)
      case "enable":
        if failEnable.contains(label) { return .init(status: 5, output: "enable failed") }
        disabled.remove(label)
      case "bootout":
        if failStop { return .init(status: 5, output: "stop failed") }
        running.remove(label)
      default: return .init(status: 1, output: "unexpected launchctl operation")
      }
      return .init(status: 0, output: "")
    }
    let tweak = Tweaks.tweak("music-launches")!
    var journal = Engine.Journal()
    check(tweak.presets.isEmpty && !tweak.inProfile,
      "blocking manual Music launches is opt-in and needs no profile")
    check(!Engine.apply(tweak, journal: &journal).isEmpty && journal.entries.isEmpty
      && disabled == ["com.example.unrelated"],
      "missing Music files fail without disabling an unrelated job")
    do {
      let executable = MusicLaunch.app.appendingPathComponent("Contents/MacOS/Music")
      try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("first".utf8).write(to: executable)
      let first = try MusicLaunch.label()
      running.insert(first)
      check(Engine.apply(tweak, journal: &journal).isEmpty && disabled.contains(first) && running.isEmpty
        && Snapshot().state(tweak) == .applied,
        "applying the Music tweak disables its launch entry and closes the running app")
      try FileManager.default.moveItem(at: executable, to: scratch.appendingPathComponent("old-Music"))
      try Data("replacement".utf8).write(to: executable)
      let second = try MusicLaunch.label()
      check(first != second && Snapshot().state(tweak) == .partial,
        "replacing Music changes its launch entry and leaves the tweak visibly partial")
      check(Engine.apply(tweak, journal: &journal).isEmpty && disabled.contains(second)
        && Set(MusicLaunch.recordedLabels(tweak.id, journal: journal)) == [first, second],
        "reapply blocks the replacement and retains the old entry for undo")
      Engine.save(journal)
      failEnable.insert(first)
      check(!Engine.revertAll().isEmpty && disabled.contains(first) && !disabled.contains(second)
        && MusicLaunch.recordedLabels(tweak.id, journal: Engine.loadJournal()) == [first],
        "failed undo keeps only the failed entry for retry while restoring the others")
      failEnable.removeAll()
      check(Engine.revertAll().isEmpty && disabled == ["com.example.unrelated"]
        && Engine.loadJournal().entries.isEmpty && Snapshot().state(tweak) == .notApplied,
        "retry restores all Music launch entries and leaves unrelated jobs alone")
      journal = Engine.Journal()
      disabled.insert(second)
      check(Engine.apply(tweak, journal: &journal).isEmpty && Engine.apply(tweak, journal: &journal).isEmpty
        && Engine.revert(tweak, journal: &journal).isEmpty && disabled.contains(second) && journal.entries.isEmpty,
        "undo preserves a Music entry that was disabled before applying, even after reapply")
      disabled.remove(second)
      running.insert(second)
      failStop = true
      check(!Engine.apply(tweak, journal: &journal).isEmpty && disabled.contains(second) && running.contains(second)
        && Snapshot().state(tweak) == .partial,
        "failure to stop a running Music app is reported and remains repairable")
      failStop = false
      check(Engine.apply(tweak, journal: &journal).isEmpty && running.isEmpty
        && Engine.revert(tweak, journal: &journal).isEmpty && disabled == ["com.example.unrelated"],
        "a failed stop can be retried without overwriting the original enabled state")
    } catch { check(false, "Music launch lifecycle: \(error)") }
  }

  do {
    let real = (Engine.folder, Engine.writePref, Engine.writeDock, Engine.dockTiles, Engine.setLibraryHidden,
      Engine.launchctl, BackgroundItems.admin, BackgroundItems.items, Pro.agentsFolder, Pro.post, Pro.notify, Pro.restore)
    let realActivation = (Pro.recall, Pro.remember)
    var remembered: [String: String] = [:]
    Pro.recall = { remembered[$0] }
    Pro.remember = { remembered[$0] = $1 }
    Engine.folder = scratch
    Pro.agentsFolder = scratch.appendingPathComponent("agents").path
    defer {
      (Engine.folder, Engine.writePref, Engine.writeDock, Engine.dockTiles, Engine.setLibraryHidden,
        Engine.launchctl, BackgroundItems.admin, BackgroundItems.items, Pro.agentsFolder, Pro.post, Pro.notify, Pro.restore) = real
      (Pro.recall, Pro.remember) = realActivation
      Engine.journalBlocked = nil
      try? FileManager.default.removeItem(at: scratch)
    }
    Engine.journalBlocked = nil
    Engine.writePref = { _, _, _, _ in false }
    Engine.writeDock = { _ in false }
    Engine.setLibraryHidden = { _ in false }
    Engine.launchctl = { _ in .init(status: 1, output: "test") }
    for id in ["path-bar", "show-library"] {
      var unchanged = Engine.Journal()
      check(!Engine.apply(Tweaks.tweak(id)!, journal: &unchanged).isEmpty && unchanged.entries.isEmpty
        && Engine.loadJournal().entries.isEmpty,
        "a failed write that changed nothing leaves no undo entry: \(id)")
    }
    var unchangedService = Engine.Journal()
    check(!Engine.disableService("selftest.service", tweak: "selftest", journal: &unchangedService).isEmpty
      && unchangedService.entries.isEmpty && Engine.loadJournal().entries.isEmpty,
      "a refused service change leaves no undo entry")
    let dock = Tweaks.tweak("dock-apple-apps")!
    let tile: [String: Any] = ["tile-data": ["bundle-identifier": "com.apple.Music"]]
    Engine.dockTiles = { [tile] }
    var dockJournal = Engine.Journal()
    check(!Engine.apply(dock, journal: &dockJournal).isEmpty && dockJournal.entries.isEmpty,
      "a failed Dock write does not record tiles that stayed in the Dock")
    Engine.dockTiles = { [] }
    let tileData = try! PropertyListSerialization.data(fromPropertyList: tile, format: .binary, options: 0)
    dockJournal.entries[dock.changes[0].key] = .init(tweak: dock.id, date: Date(),
      previous: .dock([.init(index: 0, plist: tileData), .init(index: 0, plist: tileData)]))
    var restoredTiles = 0
    Engine.writeDock = { restoredTiles = $0.count; return true }
    check(Engine.revert(dock, journal: &dockJournal).isEmpty && restoredTiles == 1,
      "undo restores a repeated Dock record only once")
    Engine.writeDock = { _ in false }
    for id in ["path-bar", "dock-apple-apps", "show-library"] {
      let tweak = Tweaks.tweak(id)!
      var journal = Engine.Journal()
      for change in tweak.changes {
        let previous: Engine.Journal.Previous
        switch change {
        case .dockRemove: previous = .dock([])
        case .showLibrary: previous = .hidden(true)
        default: previous = .pref(nil)
        }
        journal.entries[change.key] = .init(tweak: id, date: Date(), previous: previous)
      }
      check(!Engine.revert(tweak, journal: &journal).isEmpty && journal.entries.count == tweak.changes.count
        && Engine.loadJournal().entries.count == tweak.changes.count,
        "failed restoration retains every undo entry: \(id)")
    }
    Engine.save(Engine.Journal())
    let punctuation = Tweaks.tweak("smart-punctuation")!
    var partial = Engine.Journal()
    for change in punctuation.changes {
      partial.entries[change.key] = .init(tweak: punctuation.id, date: Date(), previous: .pref(.bool(true)))
    }
    Engine.save(partial)
    var restoredKeys: [String] = []
    Engine.writePref = { _, key, _, _ in restoredKeys.append(key); return restoredKeys.count == 1 }
    check(!Engine.revertAll().isEmpty && Engine.loadJournal().entries.count == punctuation.changes.count - 1,
      "partial undo keeps only failed preference entries")
    let firstRestored = restoredKeys[0]
    restoredKeys = []
    Engine.writePref = { _, key, _, _ in restoredKeys.append(key); return true }
    check(Engine.revertAll().isEmpty && !restoredKeys.contains(firstRestored) && Engine.loadJournal().entries.isEmpty,
      "retrying Undo Everything never resets preferences already restored")
    partial.entries[punctuation.changes[0].key] = nil
    Engine.save(partial)
    restoredKeys = []
    Engine.writePref = { _, key, _, _ in restoredKeys.append(key); return false }
    var partialRepair = Plan()
    partialRepair.apply = [punctuation]
    _ = Engine.runLocal(partialRepair, journaledOnly: true)
    check(!restoredKeys.contains(firstRestored) && restoredKeys.count == punctuation.changes.count - 1,
      "update repair leaves already undone parts of a tweak alone")
    var retired = Engine.Journal()
    retired.entries["pref:selftest:retired"] = .init(tweak: "retired-tweak", date: Date(), previous: .pref(.int(7)))
    Engine.save(retired)
    var restoredRetired = false
    Engine.writePref = { domain, key, value, _ in
      restoredRetired = domain == "selftest" && key == "retired" && value == .int(7)
      return true
    }
    check(Engine.revertAll().isEmpty && restoredRetired && Engine.loadJournal().entries.isEmpty,
      "Undo Everything restores recorded settings from retired tweaks")
    Engine.save(Engine.Journal())
    var stalePlan = Plan()
    stalePlan.apply = [Tweaks.tweak("path-bar")!]
    var staleWrites = 0
    Engine.writePref = { _, _, _, _ in staleWrites += 1; return false }
    check(Engine.runLocal(stalePlan, journaledOnly: true).isEmpty && staleWrites == 0,
      "an update repair drops settings whose undo entries disappeared before it ran")
    var itemOff = true
    var loaded = false
    let item = BackgroundItem(label: "selftest.daemon", plist: scratch.appendingPathComponent("daemon.plist").path,
      program: "/test", system: true)
    BackgroundItems.items = { [item] }
    Engine.launchctl = { args in
      if args.first == "print-disabled" { return .init(status: 0, output: itemOff ? "\"selftest.daemon\" => disabled" : "") }
      return .init(status: loaded ? 0 : 1, output: "")
    }
    var journal = Engine.Journal()
    journal.entries[item.id] = .init(tweak: item.id, date: Date(), previous: .background(disabled: false))
    Engine.save(journal)
    BackgroundItems.admin = { _, _ in .init(status: 1, output: "cancelled (-128)") }
    itemOff = false
    loaded = true
    Engine.save(Engine.Journal())
    check(!BackgroundItems.set([item], disabled: true).isEmpty && Engine.loadJournal().entries.isEmpty,
      "cancelling a new background change leaves no undo record")
    itemOff = true
    loaded = false
    Engine.save(journal)
    check(!Engine.revertAll().isEmpty && Engine.loadJournal().entries[item.id] != nil,
      "cancelling the background-item password prompt keeps the undo entry")
    BackgroundItems.admin = { _, _ in itemOff = false; return .init(status: 1, output: "bootstrap failed") }
    check(!Engine.revertAll().isEmpty && Engine.loadJournal().entries[item.id] != nil,
      "a background item that was enabled but could not start remains undoable")
    BackgroundItems.admin = { _, _ in itemOff = false; loaded = true; return .init(status: 0, output: "") }
    check(Engine.revertAll().isEmpty && Engine.loadJournal().entries[item.id] == nil,
      "retrying a background-item restore clears its entry only after it starts")
    let other = BackgroundItem(label: "selftest.other", plist: scratch.appendingPathComponent("other.plist").path,
      program: "/test", system: true)
    journal.entries[other.id] = .init(tweak: other.id, date: Date(), previous: .background(disabled: false))
    Engine.save(journal)
    Engine.launchctl = { args in
      if args.first == "print-disabled" { return .init(status: 0, output: "\"selftest.other\" => disabled") }
      return .init(status: args.last == item.target ? 0 : 1, output: "")
    }
    BackgroundItems.admin = { _, _ in .init(status: 1, output: "other failed") }
    let batchProblems = BackgroundItems.set([item, other], disabled: false)
    check(!batchProblems.isEmpty && !batchProblems.contains(where: { $0.contains(item.label) })
      && Engine.loadJournal().entries[item.id] == nil && Engine.loadJournal().entries[other.id] != nil,
      "a failed daemon batch clears successful undo entries and names only the failed item")
    let local = Tweaks.tweak("path-bar")!
    journal = Engine.Journal()
    journal.entries[local.changes[0].key] = .init(tweak: local.id, date: Date(), previous: .pref(nil))
    Engine.save(journal)
    var state = Pro.State()
    state.key = "test"
    state.activation = "test-activation"
    state.watch = true
    state.lastBuild = "older"
    Pro.save(state)
    var notices = 0
    var restores = 0
    Pro.notify = { _ in notices += 1 }
    Pro.restore = { _ in restores += 1; return ["test failure"] }
    var snapshot = Snapshot()
    snapshot.profile = Profile.Installed()
    Pro.check(snapshot: snapshot, stateOf: { _ in .notApplied })
    Pro.check(snapshot: snapshot, stateOf: { _ in .notApplied })
    check(restores == 2 && notices == 1 && Pro.load().lastBuild == "older",
      "failed update repairs retry next login without repeating the same notification")
    Pro.restore = { _ in restores += 1; return [] }
    Pro.check(snapshot: snapshot, stateOf: { _ in .notApplied })
    Pro.check(snapshot: snapshot, stateOf: { _ in .notApplied })
    check(restores == 3 && Pro.load().lastBuild == Pro.build && Pro.load().lastFailure == nil,
      "only a successful update repair marks the build handled")
    Engine.save(Engine.Journal())
    for status in [429, 500, 403, 200, 204, 404] {
      Pro.save(state)
      Pro.post = { _, _ in .success((status, [:])) }
      let error = Pro.deactivate()
      let accepted = (200..<300).contains(status) || status == 404
      check(accepted ? error == nil && Pro.load().key == nil : error == .status(status) && Pro.load().key == state.key,
        "deactivation preserves the key unless Polar accepts it: \(status)")
    }
    if Pro.forSale {
      var calls: [String] = []
      var knownToPolar = true
      Pro.post = { action, body in
        calls.append(action)
        if action == "validate" { return .success((knownToPolar && body["activation_id"] == "first" ? 200 : 404, ["status": "granted", "benefit_id": Pro.monthlyBenefitID])) }
        return .success((200, ["id": calls.count == 1 ? "first" : "second"]))
      }
      Pro.save(Pro.State())
      let first = Pro.activate("reinstalled")
      Pro.save(Pro.State())
      let again = Pro.activate("reinstalled")
      check(first == nil && again == nil && calls == ["activate", "validate"] && Pro.load().activation == "first"
        && Pro.load().confirmBy != nil,
        "reinstalling on the same Mac uses the activation it already has")
      Pro.save(Pro.State())
      let answer = Pro.post
      Pro.post = { action, _ in calls.append(action); return .success((503, [:])) }
      check(Pro.activate("reinstalled") == .status(503) && calls.last == "validate" && remembered["reinstalled"] == "first",
        "a Polar outage doesn't use up another activation")
      Pro.post = answer
      knownToPolar = false
      check(Pro.activate("reinstalled") == nil && calls.last == "activate" && Pro.load().activation == "second"
        && remembered["reinstalled"] == "second",
        "an activation removed on Polar is replaced by a new one")
      check(Pro.deactivate() == nil && remembered["reinstalled"] == nil,
        "deactivating forgets the activation")
      var older = Pro.State(); older.key = "older"; older.activation = "kept"
      Pro.save(older)
      if getuid() != 0 {
        Pro.rememberActivation()
        check(remembered["older"] == "kept", "an activation from an earlier version is remembered")
      }
    }
    if getuid() != 0 {
      var monthly = Pro.State()
      monthly.key = "test"
      monthly.activation = "test-activation"
      monthly.confirmBy = Date(timeIntervalSince1970: 1)
      Pro.save(monthly)
      try? FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: scratch.path)
      Pro.post = { _, _ in .success((200, ["status": "granted"])) }
      check(Pro.confirm() != nil && Pro.load() == monthly,
        "a failed confirmation save reports failure and preserves the saved credentials")
      var released = false
      Pro.post = { action, body in
        if action == "deactivate" { released = body["activation_id"] == "new-activation" }
        return .success((200, ["id": "new-activation"]))
      }
      check(Pro.activate("new-key") != nil && released && Pro.load() == monthly,
        "a failed activation save releases the new Polar activation and preserves the existing key")
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scratch.path)
    }
    let translocated = "/private/var/folders/test/AppTranslocation/id/d/RemoveMacAI.app/Contents/MacOS/RemoveMacAI"
    let temporary = "/private/tmp/installer/removemacai"
    for (path, installer) in [(translocated, false), (temporary, true), ("/repo/.build/release/removemacai", false)] {
      let before = Pro.load()
      check(Pro.install(Pro.watchLabel, arguments: ["pro", "check"], weekly: false, binary: path, installer: installer) != nil
        && !FileManager.default.fileExists(atPath: Pro.agentPath(Pro.watchLabel)) && Pro.load() == before,
        "temporary executables cannot install agents or save enabled state: \(path)")
    }
    check(!CommandLineTool.link(to: translocated, prompt: "test").ok,
      "a translocated executable cannot install the command line link")
    check(Pro.persistentProblem("/Applications/RemoveMacAI.app/Contents/MacOS/RemoveMacAI", installer: false) == nil
      && Pro.persistentProblem(Pro.stable("/opt/homebrew/Cellar/removemacai/1.4.1/bin/removemacai"), installer: false) == nil,
      "installed apps and stable Homebrew executables can host agents")
    Engine.launchctl = { _ in .init(status: 1, output: "bootstrap failed") }
    Pro.save(Pro.State())
    let installedBinary = scratch.appendingPathComponent("installed/removemacai").path
    check(Pro.setWatch(true, binary: installedBinary) != nil && !Pro.load().watch
      && !FileManager.default.fileExists(atPath: Pro.agentPath(Pro.watchLabel)),
      "failed watch installation restores disabled settings and removes the new agent")
    check(Pro.setWeeklyClean(Pro.cleanable, binary: installedBinary) != nil && Pro.load().weeklyClean.isEmpty
      && !FileManager.default.fileExists(atPath: Pro.agentPath(Pro.cleanLabel)),
      "failed weekly installation restores disabled settings and removes the new agent")
    let oldAgent = Data("old agent".utf8)
    try? oldAgent.write(to: URL(fileURLWithPath: Pro.agentPath(Pro.watchLabel)))
    check(Pro.install(Pro.watchLabel, arguments: ["pro", "check"], weekly: false, binary: installedBinary, installer: false) != nil
      && (try? Data(contentsOf: URL(fileURLWithPath: Pro.agentPath(Pro.watchLabel)))) == oldAgent,
      "failed agent replacement preserves its previous file")
    let pause = Pro.pause
    var waits = 0
    var lockNotices: [String] = []
    Pro.pause = { _ in waits += 1 }
    Pro.notify = { lockNotices.append($0) }
    Engine.folder = scratch.appendingPathComponent("blocked")
    try? Data("not a folder".utf8).write(to: Engine.folder)
    Pro.keepKnowledgeGraph(tries: 2)
    check(waits == 0 && lockNotices == [Engine.saveProblem],
      "a login-check lock failure reports the history problem without waiting or claiming the graph is on")
    Engine.folder = scratch
    Pro.pause = pause
  }

  // Partly applied tweaks are the person's own settings until they ask.
  var s = Snapshot()
  s.profile = Profile.Installed(on: true, ai: false, kept: [], tweaks: ["analytics"])
  let states: [String: TweakState] = ["smart-punctuation": .partial, "autocorrect": .applied, "analytics": .partial]
  let fake: (Tweak) -> TweakState = { states[$0.id] ?? .notApplied }
  let applyOne = Plan.make(wanted: ["autocorrect", "file-extensions"], ai: nil, snapshot: s, state: fake)
  check(applyOne.apply.map(\.id) == ["file-extensions"] && applyOne.revert.isEmpty && applyOne.profile == nil,
    "applying a tweak leaves partly applied ones and the profile alone")
  let undoOne = Plan.make(wanted: ["autocorrect"], ai: nil, undo: ["smart-punctuation"], snapshot: s, state: fake)
  check(undoOne.revert.map(\.id) == ["smart-punctuation"] && undoOne.profile == nil,
    "a partly applied tweak is undone when named")
  let undoLocked = Plan.make(wanted: ["autocorrect"], ai: nil, undo: ["analytics"], snapshot: s, state: fake)
  check(undoLocked.profile?.tweaks == [] && undoLocked.revert.map(\.id) == ["analytics"],
    "a partly applied profile tweak leaves the profile when named")

  MainActor.assumeIsolated {
    let model = AppModel()
    let partialTweak = Tweaks.tweak("smart-punctuation")!
    model.states = Dictionary(uniqueKeysWithValues: Tweaks.all.map { ($0.id, TweakState.notApplied) })
    model.states[partialTweak.id] = .partial
    model.wanted = []
    model.touched = []
    model.toggle(partialTweak, false)
    check(model.pendingTweaks.isEmpty, "switching off a partly applied tweak that is already off changes nothing")
    model.toggle(partialTweak, true)
    model.leave(partialTweak)
    check(model.pendingTweaks.isEmpty, "leaving a partly applied tweak drops an earlier selection")
    model.toggle(partialTweak, true)
    model.toggle(partialTweak, false)
    check(model.pendingTweaks.map(\.tweak.id) == [partialTweak.id] && model.pendingTweaks.first?.apply == false,
      "switching a partly applied tweak on and off undoes it")
  }

  func activated(_ status: Int, _ json: [String: Any]) -> String {
    switch Pro.activation(status: status, json: json) {
    case .success(let (id, monthly)): return id + (monthly ? " monthly" : "")
    case .failure(let error): return "\(error)"
    }
  }
  check(activated(200, ["id": "act", "license_key": ["status": "granted"]]) == "act"
    && activated(404, [:]) == "\(Pro.LicenseError.notFound)"
    && activated(403, ["detail": "limit reached"]) == "\(Pro.LicenseError.refused("limit reached"))",
    "a Polar activation gives its id, and a missing or refused key says why")
  check(activated(403, ["detail": "License key activation limit already reached"]) == "\(Pro.LicenseError.full)"
    && activated(403, ["detail": "License key has expired."]) == "\(Pro.LicenseError.refused("License key has expired."))",
    "a key with no activations left says how to free one, and an expired key doesn't")
  check(activated(200, ["id": "act", "license_key": ["status": "granted", "benefit_id": Pro.monthlyBenefitID]]) == "act monthly"
    && activated(200, ["id": "act", "license_key": ["status": "granted", "benefit_id": "other"]]) == "act",
    "a monthly key is told apart from yearly and lifetime keys")
  var monthly = Pro.State()
  monthly.key = "k"
  monthly.confirmBy = Date(timeIntervalSince1970: 1000)
  var lifetime = Pro.State()
  lifetime.key = "k"
  check(monthly.on(at: Date(timeIntervalSince1970: 999)) && !monthly.on(at: Date(timeIntervalSince1970: 1000))
    && monthly.paused(at: Date(timeIntervalSince1970: 1000)) && lifetime.on() && !lifetime.paused() && !Pro.State().on(),
    "a monthly key pauses Pro after its confirm date, and other keys never pause")
  if case .success = Pro.confirmation(status: 200, json: ["status": "granted"]),
     case .failure(.ended) = Pro.confirmation(status: 200, json: ["status": "revoked"]),
     case .failure(.ended) = Pro.confirmation(status: 404, json: [:]) {
    check(true, "confirming a monthly key keeps Pro on, and an ended subscription turns it off")
  } else {
    check(false, "confirming a monthly key keeps Pro on, and an ended subscription turns it off")
  }
  if case .failure(.refused) = Pro.activation(status: 200, json: ["id": "act", "license_key": ["status": "revoked"]]) {
    check(true, "a revoked license key doesn't unlock Pro")
  } else {
    check(false, "a revoked license key doesn't unlock Pro")
  }
  check(Pro.forSale || Pro.activate("anything") == .notForSale, "a key isn't sent anywhere while Pro isn't on sale")
  if let local = Tweaks.all.first(where: { !$0.inProfile && $0.changes != [.knowledgeGraph] }), let profiled = Tweaks.all.first(where: { $0.inProfile }) {
    let journaled: Set<String> = [local.id, profiled.id]
    check(Pro.drifted(journaled: journaled, state: { _ in .notApplied }).map(\.id) == [local.id]
      && Pro.drifted(journaled: journaled, state: { _ in .applied }).isEmpty
      && Pro.drifted(journaled: [], state: { _ in .notApplied }).isEmpty,
      "after an update only per-user settings RemoveMacAI changed are put back")
  }
  if let graph = Tweaks.tweak(KnowledgeGraph.key), !Pro.unlocked {
    check(Pro.drifted(journaled: [graph.id], state: { _ in .notApplied }).isEmpty,
      "without Pro the knowledge graph isn't offered back after an update")
  }
  if getuid() != 0, let local = Tweaks.all.first(where: { !$0.inProfile && $0.changes != [.knowledgeGraph] }) {
    let realFolder = Engine.folder
    Engine.folder = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)")
    defer {
      try? FileManager.default.removeItem(at: Engine.folder)
      Engine.folder = realFolder
    }
    var journal = Engine.Journal()
    journal.entries["k"] = .init(tweak: local.id, date: Date(), previous: .pref(nil))
    Engine.save(journal)
    let firstLook = Pro.resetByUpdate(state: { _ in .notApplied })
    let sameBuild = Pro.resetByUpdate(state: { _ in .notApplied })
    var state = Pro.load()
    state.lastBuild = "older"
    Pro.save(state)
    let updated = Pro.resetByUpdate(state: { _ in .notApplied }).map(\.id)
    state.lastBuild = "older"
    state.key = "k"
    Pro.save(state)
    check(firstLook.isEmpty && sameBuild.isEmpty && updated == [local.id] && Pro.resetByUpdate(state: { _ in .notApplied }).isEmpty,
      "without Pro, settings a macOS update reset are pointed out once per update")
  }
  let loginAgent = Pro.agent(label: Pro.watchLabel, arguments: ["x"], weekly: false)
  let weeklyAgent = Pro.agent(label: Pro.cleanLabel, arguments: ["x"], weekly: true)
  check(loginAgent["RunAtLoad"] as? Bool == true && loginAgent["StartCalendarInterval"] == nil
    && weeklyAgent["RunAtLoad"] == nil && weeklyAgent["StartCalendarInterval"] != nil,
    "the update watch runs at login and the clean-up once a week")
  check(loginAgent["AssociatedBundleIdentifiers"] as? [String] == [Pro.appIdentifier],
    "System Settings shows background items under the app's name and icon")
  check(Pro.stable("/opt/homebrew/Cellar/removemacai/1.3.5/bin/removemacai") == "/opt/homebrew/opt/removemacai/bin/removemacai"
    && Pro.stable("/Applications/RemoveMacAI.app/Contents/MacOS/RemoveMacAI") == "/Applications/RemoveMacAI.app/Contents/MacOS/RemoveMacAI",
    "background agents survive a Homebrew upgrade")
  let oldState = try? JSONDecoder().decode(Pro.State.self, from: Data(#"{"key":"k"}"#.utf8))
  check(oldState?.key == "k" && oldState?.watch == false && oldState?.weeklyClean == [],
    "a Pro state file missing newer fields still reads")
  var rootOwned = StorageItem(id: "test", title: "test", detail: "")
  rootOwned.paths = ["/usr"]
  check(Pro.ownPaths(rootOwned).paths.isEmpty, "the weekly clean-up skips files another user owns, so it never asks for a password")

  do {
    let real = SavedProfile.path
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)").path
    defer {
      try? FileManager.default.removeItem(atPath: root)
      SavedProfile.path = real
    }
    try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    SavedProfile.path = root + "/portrait.db"
    check(SavedProfile.read().status == .missing, "a Mac without the suggestions file isn't shown as having nothing saved")
    FileManager.default.createFile(atPath: SavedProfile.path, contents: Data("not a database, only some text".utf8))
    check(SavedProfile.read().status == .failed, "an unreadable suggestions file gives no counts")
    try? FileManager.default.removeItem(atPath: SavedProfile.path)
    FileManager.default.createFile(atPath: SavedProfile.path, contents: nil)
    do {
      let db = try KnowledgeGraph.Database(SavedProfile.path, write: true)
      try db.run("""
        PRAGMA journal_mode = WAL;
        CREATE TABLE sources (id INTEGER PRIMARY KEY, bundle_id TEXT);
        CREATE TABLE ne_records (name TEXT, lc_name TEXT, source_id INTEGER);
        CREATE TABLE tp_records (topic_id TEXT, source_id INTEGER);
        CREATE TABLE loc_records (cll_latitude_degrees REAL, cll_longitude_degrees REAL, clp_name TEXT, clp_locality TEXT, uuid BLOB, source_id INTEGER);
        """)
      check(SavedProfile.read().status == .empty, "an empty suggestions file is reported as empty")
      try db.run("""
        INSERT INTO sources VALUES (1,'sample.mail'),(2,'sample.mail'),(3,'sample.notes'),(4,''),(5,'sample.unused');
        INSERT INTO ne_records VALUES ('Asha','asha',1),('Asha','asha',1),('ASHA','asha',2),('Ravi','ravi',3);
        INSERT INTO tp_records VALUES ('Q1',1),('Q1',2),('Q2',4);
        INSERT INTO loc_records VALUES (19.1,72.9,'Home',NULL,x'01',1),(19.1,72.9,'Home',NULL,x'02',3),(NULL,NULL,NULL,NULL,x'03',9),
          (NULL,NULL,'Central','Pune',x'04',1),(NULL,NULL,'Central','Delhi',x'05',1),(NULL,NULL,'','Delhi',x'06',1),(NULL,NULL,'','',x'07',1);
        """)
      let report = SavedProfile.read()
      check(report.status == .counted && report.names == 2 && report.topics == 2 && report.places == 6,
        "repeated records of a name, topic or place count once")
      check(report.items == 5 && report.apps.map(\.count) == [2, 1] && report.apps.first?.name == "mail",
        "each item counts once for its app, and unused or unnamed sources aren't given to one")
      check(report.topNames.map(\.name) == ["ASHA", "Ravi"] && report.topNames.map(\.count) == [2, 1],
        "names are ranked by the items they came from, not by repeated records")
      try db.run("ALTER TABLE loc_records RENAME TO moved")
      let partial = SavedProfile.read()
      check(partial.status == .partial && partial.unknown == [.places, .apps] && partial.names == 2 && partial.items == 0,
        "a table macOS moved is unknown, never zero, and the other counts stay")
      if getuid() != 0 {
        chmod(SavedProfile.path, 0)
        check(SavedProfile.read().status == .denied, "a file macOS won't open is reported as denied")
      }
    } catch { check(false, "the suggestions file self-test ran: \(error)") }
  }

  do {
    let real = (KnowledgeGraph.folder, KnowledgeGraph.entities, KnowledgeGraph.stopServices, KnowledgeGraph.startService, Engine.folder, Pro.pause)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)").path
    defer {
      try? FileManager.default.removeItem(atPath: root)
      (KnowledgeGraph.folder, KnowledgeGraph.entities, KnowledgeGraph.stopServices, KnowledgeGraph.startService, Engine.folder, Pro.pause) = real
    }
    Engine.folder = URL(fileURLWithPath: root + "/journal")
    (KnowledgeGraph.folder, KnowledgeGraph.entities) = (root, root + "/entities.sqlite3")
    (KnowledgeGraph.stopServices, KnowledgeGraph.startService) = ({}, {})
    check(KnowledgeGraph.state(journaled: false) == .notApplied, "a Mac without a knowledge graph shows the switch as off")
    check(GraphInfo.read(journaled: false).status == .missing, "a missing graph is not shown as empty")
    try? FileManager.default.createDirectory(atPath: root + "/Artifacts/siri", withIntermediateDirectories: true)
    for name in ["views.db", "graph.db", "keyvalue.db", "Artifacts/siri/view.db", "entities.sqlite3"] {
      FileManager.default.createFile(atPath: root + "/" + name, contents: nil)
    }
    do {
      let views = try KnowledgeGraph.Database(root + "/views.db", write: true)
      try views.run("""
        CREATE TABLE viewConfigRecord (id INTEGER PRIMARY KEY, name TEXT, generationType TEXT);
        CREATE TABLE viewState (viewOrderedId INTEGER PRIMARY KEY, enabledStatus INTEGER, attemptCount INTEGER, bookmark BLOB);
        CREATE TABLE sourceListenerConfig (sourceListenerConfigId INTEGER PRIMARY KEY, viewOrderedId INTEGER);
        CREATE TABLE sourceListenerState (sourceListenerId INTEGER PRIMARY KEY, sourceListenerConfigId INTEGER, bookmark BLOB);
        INSERT INTO viewConfigRecord VALUES (0,'people','subgraph'),(1,'holidayEvent','sqlConnection'),(2,'Index','biomeIncremental');
        INSERT INTO viewState VALUES (0,0,0,'read'),(1,0,0,'read'),(2,0,0,'read');
        INSERT INTO sourceListenerConfig VALUES (0,0),(1,1);
        INSERT INTO sourceListenerState VALUES (0,0,'read'),(1,1,'read');
        """)
      let graph = try KnowledgeGraph.Database(root + "/graph.db", write: true)
      try graph.run("CREATE TABLE entity (subject TEXT); CREATE TABLE phase_status (status TEXT); INSERT INTO entity VALUES ('person')")
      let keyvalue = try KnowledgeGraph.Database(root + "/keyvalue.db", write: true)
      try keyvalue.run("CREATE TABLE keyvalue (domain TEXT, key TEXT); INSERT INTO keyvalue VALUES ('VisionSignalsEntityToVision','face'),('RelationshipAliasKV','Mother')")
      let siri = try KnowledgeGraph.Database(root + "/Artifacts/siri/view.db", write: true)
      try siri.run("CREATE TABLE interactions (id TEXT); INSERT INTO interactions VALUES ('message'); CREATE VIRTUAL TABLE found USING fts5(id, content='interactions'); INSERT INTO found(found) VALUES ('rebuild')")
      let people = try KnowledgeGraph.Database(root + "/entities.sqlite3", write: true)
      // The index misses the second person, as macOS's own can.
      try people.run("""
        CREATE TABLE Person (name TEXT);
        CREATE VIRTUAL TABLE Person_fts USING fts5(name, content='Person');
        INSERT INTO Person VALUES ('Asha'); INSERT INTO Person_fts(Person_fts) VALUES ('rebuild'); INSERT INTO Person VALUES ('Ravi');
        CREATE TRIGGER Person_ad AFTER DELETE ON Person BEGIN INSERT INTO Person_fts(Person_fts, rowid, name) VALUES ('delete', old.rowid, old.name); END;
        """)
      try? FileManager.default.createDirectory(atPath: root + "/Artifacts/siri/remembers", withIntermediateDirectories: true)
      FileManager.default.createFile(atPath: root + "/Artifacts/siri/remembers/view.db", contents: nil)
      let remembers = try KnowledgeGraph.Database(root + "/Artifacts/siri/remembers/view.db", write: true)
      try remembers.run("""
        CREATE TABLE interactions (id TEXT, bundleId TEXT);
        INSERT INTO interactions VALUES ('1','net.whatsapp.WhatsApp'),('2','net.whatsapp.WhatsApp'),('3','com.apple.MobileSMS'),('4',NULL);
        """)
      try graph.run("CREATE TABLE stable_graph (fact TEXT); CREATE TABLE event_graph (fact TEXT); INSERT INTO stable_graph VALUES ('a'),('b'); INSERT INTO event_graph VALUES ('c')")
      let scan = KnowledgeGraph.scan()
      check(scan?.people == 2 && scan?.interactions == 4 && scan?.facts == 3
        && scan?.apps.map(\.count) == [2, 1] && scan?.apps.first?.name.lowercased().contains("whatsapp") == true,
        "the scan counts the people, interactions and facts macOS collected, and the apps they came from")
      let report = GraphInfo.read(journaled: false)
      check(report.status == .counted && report.scan == scan && report.unknown.isEmpty,
        "the presentation reports verified graph counts")
      try graph.run("ALTER TABLE stable_graph RENAME TO unreadable_graph")
      let partialReport = GraphInfo.read(journaled: true)
      check(partialReport.status == .partial && partialReport.unknown == ["facts"] && !partialReport.stopped,
        "a failed count is unknown, never a verified zero or stopped graph")
      try graph.run("ALTER TABLE unreadable_graph RENAME TO stable_graph")
      try remembers.run("ALTER TABLE interactions RENAME TO unreadable_interactions")
      let unreadableConversations = GraphInfo.read(journaled: true)
      check(unreadableConversations.status == .partial && unreadableConversations.unknown.contains("conversations")
        && !unreadableConversations.stopped, "failed conversation reads cannot be reported as stopped")
      try remembers.run("ALTER TABLE unreadable_interactions RENAME TO interactions")
      try remembers.run("ALTER TABLE interactions RENAME COLUMN bundleId TO unavailableBundle")
      let unreadableSources = GraphInfo.read(journaled: false)
      check(unreadableSources.status == .partial && unreadableSources.unknown.contains("sources")
        && !unreadableSources.unknown.contains("conversations"), "source-query failures preserve verified conversation totals")
      try remembers.run("ALTER TABLE interactions RENAME COLUMN unavailableBundle TO bundleId")

      try views.run("UPDATE viewState SET enabledStatus = 1 WHERE viewOrderedId = 0")
      let natural = KnowledgeGraph.state(journaled: false)
      let untouched = KnowledgeGraph.revert()
      check(natural == .notApplied && untouched.isEmpty && FileManager.default.fileExists(atPath: root + "/views.db"),
        "a view macOS keeps off by itself isn't counted as stopped, and undo leaves that graph alone")
      try views.run("UPDATE viewState SET enabledStatus = 0 WHERE viewOrderedId = 0")
      check(try KnowledgeGraph.access() == .ok && KnowledgeGraph.access() == .ok && (try views.int("SELECT count(*) FROM viewState")) == 3,
        "checking access twice keeps working without closing the database")
      let before = KnowledgeGraph.state(journaled: false)
      let problems = KnowledgeGraph.apply()
      let after = KnowledgeGraph.state(journaled: true)
      check(GraphInfo.read(journaled: true).status == .stopped, "only a verified empty and protected graph is shown as stopped")
      // What macOS does on its own: re-enable a view, and write to the graph.
      try views.run("UPDATE viewState SET enabledStatus = 0")
      try graph.run("INSERT INTO entity VALUES ('person'); INSERT INTO phase_status VALUES ('done')")
      try keyvalue.run("INSERT INTO keyvalue VALUES ('VisionSignalsEntityToVision','face')")
      let states = try views.strings("SELECT enabledStatus FROM viewState ORDER BY viewOrderedId")
      check(try before == .notApplied && problems.isEmpty && after == .applied && states == ["1", "0", "0"]
        && (try graph.int("SELECT count(*) FROM entity")) == 0 && (try graph.int("SELECT count(*) FROM phase_status")) == 1
        && (try siri.int("SELECT count(*) FROM interactions")) == 0 && (try siri.int("SELECT count(*) FROM found WHERE found MATCH 'message'")) == 0
        && (try people.int("SELECT count(*) FROM Person")) == 0
        && (try keyvalue.strings("SELECT key FROM keyvalue")) == ["Mother"],
        "the knowledge graph is emptied, stays off and leaves public views alone")
      try people.run("INSERT INTO Person VALUES ('Asha')")
      check(KnowledgeGraph.state(journaled: true) == .partial, "people left behind in the knowledge graph are noticed")
      try people.run("DROP TRIGGER Person_ad; DELETE FROM Person")
      check(KnowledgeGraph.state(journaled: true) == .applied, "the knowledge graph switch shows as on once they are gone")
      var resets = 0
      Pro.pause = { _ in
        resets += 1
        if resets == 1 { try? views.run("DROP TRIGGER removemacai_views_insert; DROP TRIGGER removemacai_views_update; UPDATE viewState SET enabledStatus = 0") }
      }
      var journal = Engine.Journal()
      journal.entries[KnowledgeGraph.key] = .init(tweak: KnowledgeGraph.key, date: Date(), previous: .service(disabled: false))
      Engine.save(journal)
      Pro.keepKnowledgeGraph(tries: 3)
      Pro.pause = { Thread.sleep(forTimeInterval: $0) }
      check(resets == 2 && KnowledgeGraph.state(journaled: true) == .applied,
        "the knowledge graph switch is put back when macOS turns it on again after login")
      try graph.run("DROP TRIGGER removemacai_entity")
      check(KnowledgeGraph.state(journaled: true) == .applied, "an empty table macOS recreated without its guard still counts as stopped")
      try graph.run("INSERT INTO entity VALUES ('person')")
      check(KnowledgeGraph.state(journaled: true) == .partial, "a rebuilt knowledge graph file is noticed")
      var started = false
      KnowledgeGraph.startService = {
        started = true
        try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: root + "/views.db", contents: nil)
      }
      var undone = false
      var pauses = 0
      var appliedAfterUndo = false
      KnowledgeGraph.stopServices = { if undone { appliedAfterUndo = true } }
      Pro.pause = { _ in
        pauses += 1
        var plan = Plan()
        plan.revert = [Tweaks.tweak(KnowledgeGraph.key)!]
        undone = Engine.runLocal(plan).isEmpty
      }
      Pro.keepKnowledgeGraph(tries: 3)
      check(undone && pauses == 1 && !appliedAfterUndo && Engine.loadJournal().entries[KnowledgeGraph.key] == nil,
        "the login checker rereads the journal after waiting and never reapplies an undone graph switch")
      check(started && !FileManager.default.fileExists(atPath: root + "/graph.db")
        && KnowledgeGraph.state(journaled: false) == .notApplied,
        "undoing the knowledge graph switch makes macOS build it again")
    } catch { check(false, "the knowledge graph switch: \(error)") }
  }

  do {
    let sets = Catalog.availableModelSets.map(\.name)
    func fleet(
      stale: Bool = false, available: Bool = true, bytes: Int64? = 100, after: Int64? = 0,
      failures: [(String, String)] = [], asked: UnsafeMutablePointer<Int>? = nil
    ) -> Fleet.Outcome {
      var removed = false
      return Fleet.deleteBlocked(
        sets: sets, stale: stale, available: { available }, present: { _ in bytes != 0 },
        total: { _ in removed ? after : bytes },
        remove: { _ in removed = true; asked?.pointee += 1; return failures },
        settle: { $0() })
    }
    var asked = 0
    check(fleet(bytes: 0, asked: &asked) == .done && asked == 0, "fleet deletes nothing on a Mac without models")
    check(fleet() == .done, "fleet reports success once the models are gone")
    check(fleet(after: 40) == .modelsRemain && fleet(after: nil) == .modelsRemain
      && fleet(failures: [(sets[0], "in use")]) == .modelsRemain, "fleet never reports success while models may remain")
    check(fleet(available: false) == .noAnswer, "fleet says when the asset service is silent")
    check(fleet(stale: true) == .oldProfile, "fleet says when the profile misses features of this macOS")
    check(Fleet.blockedSets(isForced: { _, _ in false }).isEmpty && Fleet.blockedSets(isForced: { _, _ in true }) == sets,
      "fleet only touches models whose download the profile blocks")
    check(Fleet.person(name: "sam", uid: 501) == 501 && Fleet.person(name: "loginwindow", uid: 0) == nil
      && Fleet.person(name: "_mbsetupuser", uid: 248) == nil && Fleet.person(name: nil, uid: 0) == nil,
      "fleet waits at the login window and in Setup Assistant")
    check(Fleet.userArguments(uid: 502, program: "/tmp/a b/removemacai", minutes: 1.5)
      == ["asuser", "502", "/usr/bin/sudo", "-u", "#502", "-H", "/tmp/a b/removemacai", "fleet", "--wait", "1.50"],
      "fleet runs the deletion as the logged-in user")
    var clock = Date(timeIntervalSince1970: 0)
    var looks = 0
    let gaveUp = !Fleet.wait(until: Date(timeIntervalSince1970: 12), { looks += 1; return false }, now: { clock }, sleep: { clock += $0 })
    check(gaveUp && looks == 4 && clock.timeIntervalSince1970 == 12, "fleet stops waiting at its deadline")
    check(!Fleet.profileReady(Profile.Installed()) && Fleet.profileReady(Profile.Installed(on: true, ai: true)),
      "fleet deletes nothing before the profile is on")
    check(Set(Fleet.Outcome.allCases.map(\.rawValue)).count == Fleet.Outcome.allCases.count
      && Fleet.Outcome.allCases.filter { $0.rawValue == 0 } == [.done], "only a finished fleet run exits 0")
  }

  print(failed == 0 ? Term.green("all checks passed") : Term.red("\(failed) failed"))
  return failed == 0
}

private func checkUpdater(in folder: URL, check: (Bool, String) -> Void) {
  let files = FileManager.default
  let root = folder.appendingPathComponent("update")
  func app(_ name: String, _ version: String) -> URL {
    let url = root.appendingPathComponent(name)
    try? files.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    (["CFBundleShortVersionString": version] as NSDictionary).write(to: url.appendingPathComponent("Contents/Info.plist"), atomically: true)
    return url
  }
  func version(_ url: URL) -> String? {
    NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
  }
  let current = app("RemoveMacAI.app", "1.0"), new = app("new.app", "2.0"), old = root.appendingPathComponent("old.app")

  check((try? Updater.check(new, version: "2.0")) == nil, "an update without the developer's signature is refused")
  check((try? Updater.swap(current, with: root.appendingPathComponent("missing.app"), keeping: old)) == nil
    && version(current) == "1.0" && !files.fileExists(atPath: old.path), "a failed update puts the old app back")
  check((try? Updater.swap(current, with: new, keeping: old)) != nil && version(current) == "2.0" && version(old) == "1.0",
    "an update replaces the app and keeps the old one until it reopens")
  check(Updater.route(app: current, caskrooms: [], problem: nil) == .install
    && Updater.route(app: current, caskrooms: [root.path], problem: nil) == .homebrew
    && Updater.route(app: current, caskrooms: [], problem: "moved") == .download
    && Updater.route(app: root.appendingPathComponent("removemacai"), caskrooms: [], problem: nil) == .download,
    "only a copy that can be replaced offers to install the update")
  let link = "https://github.com/omlahore/RemoveMacAI/releases/download/v2.0/RemoveMacAI.zip"
  check(Updates.zip(in: [["name": "other.zip", "browser_download_url": link], ["name": "RemoveMacAI.zip", "browser_download_url": link]])?.absoluteString == link
    && Updates.zip(in: [["name": "RemoveMacAI.zip", "browser_download_url": "https://example.com/RemoveMacAI.zip"]]) == nil && Updates.zip(in: nil) == nil,
    "an update only downloads the app from this project's releases")
}
