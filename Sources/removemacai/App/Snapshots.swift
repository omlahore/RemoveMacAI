#if DEBUG
import AppKit
import SwiftUI

@MainActor
enum Snapshots {
  static let graph = KnowledgeGraph.Scan(people: 240, interactions: 4_800, facts: 1_120,
    apps: [("Messages", 3_200), ("Mail", 960), ("FaceTime", 480)])

  static let saved = SavedProfile.Report(status: .counted, names: 1_240, topics: 310, places: 24, items: 2_600,
    apps: [("Mail", 1_700), ("Safari", 520), ("Messages", 260)],
    topNames: [("Sample Person", 64), ("Example Company", 41), ("Sample City", 23)])

  static func seed(_ model: AppModel) {
    model.showingWelcome = false
    model.reviewing = false
    model.run = nil
    model.page = .overview
    model.showMoreTools = true
    model.sampleUpdatesAsked = true
    model.samplePro = Pro.State()
    model.sampleGraph = .init(status: .counted, scan: graph)
    model.sampleSaved = saved
    model.snapshot = Snapshot(profile: .init(on: true, ai: true, features: Set(Catalog.availableFeatures.map(\.id))),
                              disabledServices: [], dockApps: [], knowledgeGraph: .notApplied)
    model.states = Dictionary(uniqueKeysWithValues: Tweaks.all.map { ($0.id, TweakState.notApplied) })
    for group in [TweakGroup.privacy, .apps, .finder, .windows] {
      let count = group == .privacy ? 6 : group == .apps ? 1 : group == .finder ? 6 : 4
      for tweak in Tweaks.all.filter({ $0.group == group && $0.id != KnowledgeGraph.key }).prefix(count) {
        model.states[tweak.id] = .applied
        if tweak.inProfile { model.snapshot.profile.tweaks.insert(tweak.id) }
      }
    }
    model.wanted = Set(model.states.filter { $0.value == .applied }.map(\.key))
    model.touched = []
    model.aiOff = true
    model.aiKept = []
    model.loadingModels = false
    model.modelsAvailable = true
    model.snapshot.profile.blockedModels = Set(Catalog.availableModelSets.map(\.name))
    model.modelBytes = Dictionary(uniqueKeysWithValues: Catalog.availableModelSets.map { ($0.name, Int64(0)) })
    model.featureStates = Dictionary(uniqueKeysWithValues: Catalog.availableFeatures.map { ($0.id, FeatureState.lockedOff) })
    model.journal = Engine.Journal()
    for id in model.wanted where !(Tweaks.tweak(id)?.inProfile ?? false) {
      model.journal.entries[id] = .init(tweak: id, date: Date(timeIntervalSince1970: 1_780_000_000), previous: .pref(nil))
    }
    model.background = [
      .init(label: "sample.updater", plist: "/Sample/updater.plist", program: "/Sample/Updater.app/Contents/MacOS/update", system: false),
      .init(label: "sample.helper", plist: "/Sample/helper.plist", program: "/bin/sh", arguments: ["sh", "-c", "sample"], system: true),
      .init(label: "sample.sync", plist: "/Sample/sync.plist", program: "/bin/sh", arguments: ["sh", "-c", "sample"], system: false),
      .init(label: "sample.leftover", plist: "/Sample/leftover.plist", program: "/Sample/Removed.app/Contents/MacOS/helper", system: false),
    ]
    model.backgroundOff = []
    model.backgroundLeftovers = Set(model.background.filter { $0.program.hasPrefix("/Sample/") }.map(\.id))
    model.backgroundBusy = false
    model.storage = [
      .init(id: "installers", title: "macOS installers", detail: "Old \"Install macOS\" apps left in Applications after an upgrade.", bytes: 12_600_000_000),
      .init(id: "derived-data", title: "Xcode build data", detail: "Xcode's DerivedData folder. Xcode rebuilds it on the next build.", bytes: 4_800_000_000),
      .init(id: "device-support", title: "Xcode device support", detail: "Debug symbols Xcode copied from each iPhone, iPad and Watch you connected. They copy again on the next connection.", bytes: 2_400_000_000),
      .init(id: "aerials", title: "Aerial wallpaper videos", detail: "Videos for the moving aerial wallpapers and screen savers. macOS downloads one again when you choose it.", caveat: "You use an aerial wallpaper or screen saver now, so macOS will download it again.", bytes: 1_600_000_000),
      .init(id: "caches", title: "App caches", detail: "Files apps keep to load faster. Apps rebuild them, so the first launch afterwards can be slower.", caveat: "Quit your apps first. The macOS caches RemoveMacAI knows about are left alone.", bytes: 900_000_000),
      .init(id: "imovie", title: "iMovie", detail: "One of Apple's optional apps. It reinstalls free from the App Store.", bytes: 800_000_000),
      .init(id: "simulators", title: "Unavailable simulators", detail: "Simulators for runtimes that are no longer installed, so they can't run.", caveat: "Deleted right away, not moved to the Trash.", kind: .simulators, bytes: 3_200_000_000),
      .init(id: "snapshots", title: "Time Machine local snapshots", detail: "Hourly copies Time Machine keeps on this disk between backups. macOS counts them as System Data.", caveat: "Deleted right away, not moved to the Trash. Your backups on the backup disk aren't touched.", kind: .snapshots, count: 2),
    ]
    model.storageChosen = ["installers", "derived-data", "device-support"]
    model.scanned = true
    model.scanning = false
    model.cleaning = false
    model.cleanMessage = nil
    model.cleanProtected = false
    model.cleanThanks = false
    model.updateReset = []
  }

  static func run(into dir: String) {
    guard SampleMode.active else { return }
    if let icon = NSImage(contentsOf: (Bundle.main.url(forResource: "AppIcon", withExtension: "png") ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/tools/AppIcon.png"))) {
      NSApp.applicationIconImage = icon
    }
    let env = ProcessInfo.processInfo.environment
    NSApp.appearance = NSAppearance(named: env["REMOVEMACAI_APPEARANCE"] == "light" ? .aqua : .darkAqua)
    Task { @MainActor in
      try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
      try? await Task.sleep(for: .milliseconds(300))
      guard let model = AppModel.shared, let window = NSApp.windows.first(where: { $0.contentView != nil && $0.canBecomeMain }) else {
        print("No sample window available")
        NSApp.terminate(nil)
        return
      }
      let small = env["REMOVEMACAI_SMALL"] != nil
      window.setContentSize(NSSize(width: small ? 860 : 1080, height: small ? 600 : 760))
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      seed(model)
      let pages: [(String, Page)] = [("overview", .overview), ("graph", .graph), ("saved", .saved), ("intelligence", .intelligence)]
        + TweakGroup.allCases.map { ($0.rawValue, .group($0)) }
        + [("background", .background), ("storage", .storage), ("undo", .changes), ("pro", .pro)]
      for (name, page) in pages {
        model.page = page
        await save(name, window, dir)
        await saveScrolled(name, window, dir)
      }
      for status in [GraphInfo.Status.loading, .denied, .missing, .unsupported, .failed, .partial, .empty, .stopped] {
        seed(model)
        model.page = .graph
        let counted = status == .partial || status == .empty || status == .stopped
        model.sampleGraph = .init(status: status, scan: counted ? (status == .partial ? graph : .init()) : nil,
                                  unknown: status == .partial ? ["facts"] : [])
        if status == .stopped { model.samplePro?.key = "sample" }
        await save("graph-\(status)", window, dir)
      }
      for status in [SavedProfile.Status.loading, .denied, .missing, .failed, .partial, .empty] {
        seed(model)
        model.page = .saved
        var report = status == .partial ? saved : .init(status: status)
        report.status = status
        if status == .partial { report.unknown = [.places, .apps] }
        model.sampleSaved = report
        await save("saved-\(status)", window, dir)
      }
      for count in [50, 200_000] {
        for sources in 0...4 {
          seed(model)
          var scan = graph
          scan.interactions = count
          scan.apps = sources == 0 ? [] : Array(zip(["Messages", "Mail", "FaceTime", "Sample"], [count * 2 / 3, count / 5, count / 10, 1])).prefix(min(3, sources)).map { ($0, $1) }
          if sources == 1 { scan.apps[0].count = count }
          if sources == 2 { scan.apps[1].count = count - scan.apps[0].count }
          if sources == 3 { scan.apps[2].count = count - scan.apps[0].count - scan.apps[1].count }
          model.sampleGraph = .init(status: .counted, scan: scan)
          await save("overview-\(count)-sources-\(sources)", window, dir)
          model.page = .graph
          await save("graph-\(count)-sources-\(sources)", window, dir)
        }
      }
      seed(model)
      model.sampleGraph = .init(status: .counted, scan: .init(people: 240, interactions: 0, facts: 1_120))
      await save("overview-people-only", window, dir)
      seed(model)
      model.sampleGraph = .init(status: .counted, scan: .init(people: 240, interactions: 50, facts: 1_120,
        apps: [("Nachrichten und Unterhaltungen aus anderen Anwendungen", 48), ("とても長いアプリケーションの名前", 1)]))
      await save("overview-long-sources", window, dir)
      for state in ["first", "lite", "partly-off", "leftovers", "models-loading", "models-unavailable", "old-profile", "updates-question"] {
        seed(model)
        switch state {
        case "first":
          model.snapshot.profile = .init(); model.aiOff = false
          model.states = model.states.mapValues { _ in .notApplied }; model.wanted = []
          model.sampleGraph = .init(status: .denied)
          model.modelBytes[Catalog.foundationModels] = 6_400_000_000
        case "lite": model.showMoreTools = false
        case "partly-off": model.snapshot.profile.kept = ["siri"]; model.aiKept = ["siri"]
        case "leftovers": model.modelBytes[Catalog.foundationModels] = 6_400_000_000
        case "models-loading": model.loadingModels = true
        case "models-unavailable": model.modelsAvailable = false; model.page = .intelligence
        case "old-profile": model.snapshot.profile.retries = true
        default: model.sampleUpdatesAsked = false
        }
        await save("overview-\(state)", window, dir)
        await saveScrolled("overview-\(state)", window, dir)
      }
      for state in ["empty", "busy"] {
        seed(model); model.page = .background
        if state == "empty" { model.background = [] } else { model.backgroundBusy = true }
        await save("background-\(state)", window, dir)
      }
      for state in ["unscanned", "scanning", "empty", "none-selected", "permanent", "cleaning", "success", "protected", "error"] {
        seed(model); model.page = .storage
        switch state {
        case "unscanned": model.scanned = false
        case "scanning": model.scanned = false; model.scanning = true
        case "empty": model.storage = []; model.storageChosen = []
        case "none-selected": model.storageChosen = []
        case "permanent": model.storageChosen = ["simulators", "snapshots"]
        case "cleaning": model.cleaning = true
        case "success": model.cleanMessage = String(localized: "Moved \(UISize.of(19_800_000_000)) to the Trash. Empty the Trash to free the space."); model.cleanThanks = true
        case "protected": model.cleanMessage = L("1 item macOS protects stayed where it was."); model.cleanProtected = true
        default: model.cleanMessage = L("Could not save Pro settings.")
        }
        await save("storage-\(state)", window, dir)
        await saveScrolled("storage-\(state)", window, dir)
      }
      seed(model); model.page = .changes; model.snapshot.profile = .init(); model.journal = .init()
      await save("undo-empty", window, dir)
      seed(model); model.page = .group(.privacy)
      for (index, tweak) in Tweaks.all.filter({ $0.group == .privacy }).prefix(3).enumerated() {
        model.states[tweak.id] = [TweakState.partial, .managed, .unsupported][index]
      }
      await save("privacy-states", window, dir)
      for state in ["active", "monthly", "paused"] {
        seed(model); model.page = .pro
        var pro = Pro.State(); pro.key = "sample"; pro.watch = true; pro.weeklyClean = Pro.cleanable
        if state != "active" { pro.confirmBy = Date().addingTimeInterval(state == "paused" ? -86_400 : 86_400 * 10) }
        model.samplePro = pro
        await save("pro-\(state)", window, dir)
      }
      seed(model)
      await sheet("pro-unavailable", ProView(forSale: false), model, dir, size: .init(width: 820, height: 700))
      await sheet("pro-busy", ProView(key: "sample", busy: true), model, dir, size: .init(width: 820, height: 700))
      await sheet("pro-error", ProView(key: "sample", problem: Pro.LicenseError.notFound.localizedDescription), model, dir, size: .init(width: 820, height: 700))
      await sheet("pro-mac-limit", ProView(key: "sample", problem: Pro.LicenseError.full.localizedDescription, macLimit: true), model, dir, size: .init(width: 820, height: 700))
      model.snapshot.profile = .init(); model.aiOff = false
      for index in 0..<3 {
        model.welcomePage = index
        await sheet("welcome-\(index + 1)", WelcomeSheet(), model, dir, size: .init(width: 680, height: 540))
      }
      seed(model)
      for tweak in Tweaks.all.filter({ !$0.inProfile }).prefix(3) { model.states[tweak.id] = .notApplied; model.wanted.insert(tweak.id) }
      for tweak in Tweaks.all.filter(\.inProfile).suffix(2) { model.states[tweak.id] = .notApplied; model.wanted.insert(tweak.id) }
      await save("pending", window, dir)
      await sheet("review", ReviewSheet(), model, dir, size: .init(width: 730, height: 560))
      await sheet("review-commands", ReviewSheet(showCommands: true), model, dir, size: .init(width: 730, height: 560))
      seed(model)
      model.snapshot.profile = .init()
      model.page = .intelligence
      await save("intelligence-off", window, dir)
      await sheet("review-ai", ReviewSheet(), model, dir, size: .init(width: 730, height: 560))
      for remove in [false, true] {
        await sheet(remove ? "approve-remove" : "approve", ApproveProfileView(remove: remove), model, dir, size: .init(width: 730, height: 560))
      }
      await sheet("approve-details", ApproveProfileView(remove: false, showContents: true, showTrouble: true), model, dir, size: .init(width: 730, height: 560))
      for name in ["working", "finished", "finished-problems"] {
        model.run = name == "working" ? .working("Changing settings") : .finished(problems: name == "finished" ? [] : [KnowledgeGraph.needsAccess], freed: 6_400_000_000)
        await sheet(name, RunSheet(), model, dir, size: .init(width: 560, height: 540))
      }
      print("Sample renders complete: \(dir)"); fflush(stdout)
      model.run = nil
      model.reviewing = false
      model.showingWelcome = false
      for openWindow in NSApp.windows {
        if let sheet = openWindow.attachedSheet { openWindow.endSheet(sheet) }
      }
      try? await Task.sleep(for: .milliseconds(600))
      NSApp.terminate(nil)
    }
  }

  typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
  static let createImage: CreateImage? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
    return unsafeBitCast(symbol, to: CreateImage.self)
  }()

  static func save(_ name: String, _ window: NSWindow, _ dir: String) async {
    if window.styleMask.contains(.resizable) {
      for (suffix, size) in [("small", NSSize(width: 860, height: 600)), ("large", NSSize(width: 1440, height: 960))] {
        window.setContentSize(size)
        await saveFrame(name + "-" + suffix, window, dir)
      }
      window.setContentSize(NSSize(width: 1080, height: 760))
    }
    await saveFrame(name, window, dir)
  }

  static func saveFrame(_ name: String, _ window: NSWindow, _ dir: String) async {
    try? await Task.sleep(for: .milliseconds(50))
    guard SampleMode.active, let view = window.contentView else { return }
    view.layoutSubtreeIfNeeded()
    try? await Task.sleep(for: .milliseconds(30))
    if let captured = createImage?(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue() {
      let rep = NSBitmapImageRep(cgImage: captured)
      try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
      return
    }
    print("compositor-unavailable: \(name)")
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
  }

  static func scrollViews(_ view: NSView) -> [NSScrollView] {
    (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
  }

  static func saveScrolled(_ name: String, _ window: NSWindow, _ dir: String) async {
    guard let content = window.contentView else { return }
    let scrolls = scrollViews(content).filter { $0.bounds.width > content.bounds.width * 0.45 }
    for scroll in scrolls {
      guard let document = scroll.documentView, document.bounds.height > scroll.bounds.height + 20 else { continue }
      let original = scroll.contentView.bounds.origin
      scroll.contentView.scroll(to: NSPoint(x: original.x, y: document.isFlipped ? max(0, document.bounds.height - scroll.contentView.bounds.height) : 0))
      scroll.reflectScrolledClipView(scroll.contentView)
      await saveFrame(name + "-bottom", window, dir)
      scroll.contentView.scroll(to: original)
      scroll.reflectScrolledClipView(scroll.contentView)
    }
  }

  static func sheet<V: View>(_ name: String, _ view: V, _ model: AppModel, _ dir: String, size: NSSize) async {
    let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view.environment(model).environment(\.layoutDirection, AppStyle.direction).tint(AppStyle.accent).accentColor(AppStyle.accent))
    window.orderFront(nil)
    await save(name, window, dir)
    await saveScrolled(name, window, dir)
    window.close()
  }
}
#endif
