import Foundation
import UAF

/// Checks the parts that must never go wrong, runnable without Xcode:
/// `removemacai selftest`. Touches nothing on the system.
func selfTest() -> Bool {
  var failed = 0
  func check(_ ok: Bool, _ what: String) {
    print((ok ? Term.green("pass ") : Term.red("FAIL ")) + what)
    if !ok { failed += 1 }
  }
  func throwsFailure(_ body: () throws -> Void) -> Bool {
    do { try body() } catch is Failure { return true } catch { return false }
    return false
  }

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
  let all = Catalog.modelSets.map(\.name)
  let types = Dictionary(uniqueKeysWithValues: Catalog.modelSets.map { ($0.name, $0.assetType) })
  let split = try? Models.matching(all) { $0 == Catalog.spatialModels ? "com.apple.something.else" : types[$0] }
  check(split?.matched == all.filter { $0 != Catalog.spatialModels } && split?.skipped.map { $0.0 } == [Catalog.spatialModels],
    "a set this macOS describes differently is left alone and the rest still go")
  let missing = try? Models.matching(all) { _ in nil }
  check(missing?.matched.isEmpty == true && missing?.skipped.count == all.count,
    "sets this macOS does not have are left alone")
  let parsed = Models.parseInventory(["SystemAssets": [
    ["isPresentOnDevice": true, "metadata": ["AssetType": "a", "_UnarchivedSize": 100]],
    ["isPresentOnDevice": true, "metadata": ["AssetType": "a", "com.apple.UnifiedAssetFramework.UnarchivedSize": "50"]],
    ["isPresentOnDevice": false, "metadata": ["AssetType": "a", "_UnarchivedSize": 999]],
    ["isPresentOnDevice": true, "metadata": ["AssetType": "b"]],
  ]])
  check(parsed == ["a": 150, "b": 0], "the inventory counts only assets that are on disk")

  let sampleSets = ["first", "second"]
  check(Models.total(sampleSets, read: { ["first": Int64(5), "second": 7][$0] }) == 12,
    "known model sizes are added")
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
  check(Storage.soundLibraryUsers(["com.apple.finder": "Finder", "com.example.missing": "Missing"]) == ["Finder"],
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
  }
  // The journal, in a temporary folder instead of the real one.
  let realFolder = Engine.folder
  let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)")
  try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
  Engine.folder = scratch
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
      && Engine.runLocal(Plan()) == [Engine.journalBlocked!],
      "a journal that can't be moved aside is never overwritten and blocks changes")
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scratch.path)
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
    let real = (KnowledgeGraph.folder, KnowledgeGraph.entities, KnowledgeGraph.stopServices, KnowledgeGraph.startService)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("removemacai-selftest-\(UUID().uuidString)").path
    defer {
      try? FileManager.default.removeItem(atPath: root)
      (KnowledgeGraph.folder, KnowledgeGraph.entities, KnowledgeGraph.stopServices, KnowledgeGraph.startService) = real
    }
    (KnowledgeGraph.folder, KnowledgeGraph.entities) = (root, root + "/entities.sqlite3")
    (KnowledgeGraph.stopServices, KnowledgeGraph.startService) = ({}, {})
    check(KnowledgeGraph.state(journaled: false) == .notApplied, "a Mac without a knowledge graph shows the switch as off")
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
      Pro.keepKnowledgeGraph(journaled: true, tries: 3)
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
      check(KnowledgeGraph.revert().isEmpty && started && !FileManager.default.fileExists(atPath: root + "/graph.db")
        && KnowledgeGraph.state(journaled: false) == .notApplied,
        "undoing the knowledge graph switch makes macOS build it again")
    } catch { check(false, "the knowledge graph switch: \(error)") }
  }

  print(failed == 0 ? Term.green("all checks passed") : Term.red("\(failed) failed"))
  return failed == 0
}
