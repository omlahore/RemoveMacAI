import AppKit
import SwiftUI

struct RemoveMacAIApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  @State private var model = AppModel()

  var body: some Scene {
    Window("RemoveMacAI", id: "main") {
      ContentView()
        .environment(model)
        .environment(\.layoutDirection, AppStyle.direction)
        .frame(minWidth: 860, minHeight: 600)
        .tint(AppStyle.accent).accentColor(AppStyle.accent)
    }
    .defaultSize(width: 1080, height: 760)
    .commands {
      CommandGroup(replacing: .newItem) {}
      CommandGroup(replacing: .appInfo) {
        Button("About RemoveMacAI") { AppDelegate.showAbout() }
        Button("Check for Updates…") { AppDelegate.checkForUpdates() }
        Toggle("Check for updates every week", isOn: $model.weeklyUpdates)
          .disabled(model.changingWeeklyUpdates)
      }
      CommandGroup(after: .appSettings) {
        Button("Install Command Line Tool…") { AppDelegate.installCommandLineTool() }
      }
      CommandGroup(after: .toolbar) {
        Button("Reload") { model.reload(resetChoices: true) }.keyboardShortcut("r")
      }
      CommandGroup(replacing: .help) {
        Button("How RemoveMacAI Works") { model.openWelcome() }
        Divider()
        Link("RemoveMacAI on GitHub", destination: URL(string: "https://github.com/omlahore/RemoveMacAI")!)
          .buttonStyle(RoseLinkStyle())
        Link("Report a Problem", destination: URL(string: "https://github.com/omlahore/RemoveMacAI/issues/new/choose")!)
          .buttonStyle(RoseLinkStyle())
        Divider()
        Link("Sponsor RemoveMacAI", destination: URL(string: "https://github.com/sponsors/omlahore")!)
          .buttonStyle(RoseLinkStyle())
      }
    }
  }
}

// Inside an NSObject subclass `version` resolves to NSObject.version(), not this string.
private let appVersion = version

final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    // A bare binary run from Terminal has no bundle, so it must ask to be a real app.
    if SampleMode.active { atexit { print("sample-process-exited"); fflush(stdout) } }
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    // Started outside Launch Services (Homebrew, Terminal), SwiftUI never opens the window on its own.
    DispatchQueue.main.async {
      guard !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) else { return }
      let reopen = NSAppleEventDescriptor(
        eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
        targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
      _ = try? reopen.sendEvent(options: [.noReply], timeout: 1)
    }
    if !SampleMode.active { Task.detached { Pro.repairAgents(); Pro.rememberActivation() } }
    #if DEBUG
      if let dir = ProcessInfo.processInfo.environment["REMOVEMACAI_SNAPSHOTS"] { Snapshots.run(into: dir) }
    #endif
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    AppModel.shared?.loadKnowledgeGraph()
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if SampleMode.active { print("sample-termination-approved"); return .terminateNow }
    guard AppModel.shared?.run?.blocksDismissal == true else { return .terminateNow }
    let alert = NSAlert()
    alert.messageText = String(localized: "Quit RemoveMacAI?")
    alert.informativeText = String(localized: "Changes are still running. Quitting can leave some steps unfinished. Completed changes remain in Undo.")
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.addButton(withTitle: String(localized: "Quit"))
    return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
  }

  func applicationWillTerminate(_ notification: Notification) {
    if SampleMode.active { print("sample-application-terminated"); fflush(stdout) }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  /// Asks GitHub for the latest release, only when chosen from the menu.
  static func checkForUpdates() {
    Task { @MainActor in
      let alert = NSAlert()
      switch await Updates.latest() {
      case .success(let release) where Updates.isNewer(release.version, than: appVersion):
        offer(release)
        return
      case .success:
        alert.messageText = String(localized: "RemoveMacAI is up to date.")
        alert.informativeText = String(localized: "You have \(appVersion), the latest version.")
      case .failure(let error):
        alert.messageText = String(localized: "RemoveMacAI couldn't check for updates.")
        alert.informativeText = error.localizedDescription
      }
      alert.runModal()
    }
  }

  @MainActor private static func offer(_ release: Updates.Release) {
    let app = Bundle.main.bundleURL
    let route = release.zip == nil ? .download : Updater.route(app: app)
    let alert = NSAlert()
    alert.messageText = String(localized: "RemoveMacAI \(release.version) is available.")
    switch route {
    case .install:
      alert.informativeText = String(localized: "You have \(appVersion). RemoveMacAI downloads the new version from GitHub, checks its signature, replaces this app and opens again.")
      alert.addButton(withTitle: String(localized: "Install and Relaunch"))
    case .homebrew:
      alert.informativeText = String(localized: "You have \(appVersion), installed with Homebrew. To update it, run this in Terminal:") + "\n\n" + Updater.homebrewCommand
      alert.addButton(withTitle: String(localized: "Copy Command"))
    case .download:
      alert.informativeText = String(localized: "You have \(appVersion). Download the new version from GitHub and replace this app with it.")
      alert.addButton(withTitle: String(localized: "Download"))
    }
    alert.addButton(withTitle: String(localized: "Not Now"))
    if route != .download { alert.addButton(withTitle: String(localized: "What's New")) }
    switch (alert.runModal(), route) {
    case (.alertFirstButtonReturn, .install): install(release, over: app)
    case (.alertFirstButtonReturn, .homebrew):
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(Updater.homebrewCommand, forType: .string)
    case (.alertFirstButtonReturn, .download), (.alertThirdButtonReturn, _): NSWorkspace.shared.open(release.page)
    default: break
    }
  }

  @MainActor private static var installing = false

  @MainActor private static func install(_ release: Updates.Release, over app: URL) {
    guard !installing else { return }
    guard AppModel.shared?.run?.blocksDismissal != true else {
      return message(String(localized: "The update wasn't installed."), String(localized: "Changes are still running. Wait for them to finish, then try again."))
    }
    installing = true
    let panel = progressPanel(String(localized: "Installing RemoveMacAI \(release.version)…"))
    Task { @MainActor in
      defer { installing = false; panel.close() }
      do {
        let staging = try await Updater.install(release, over: app)
        Updater.reopen(app, deleting: staging)
        NSApp.terminate(nil)
      } catch {
        panel.close()
        let alert = NSAlert()
        alert.messageText = String(localized: "The update wasn't installed.")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: String(localized: "OK"))
        alert.addButton(withTitle: String(localized: "Download"))
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(release.page) }
      }
    }
  }

  @MainActor private static func progressPanel(_ text: String) -> NSPanel {
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 84), styleMask: [.titled], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.contentView = NSHostingView(rootView: VStack(alignment: .leading, spacing: 10) {
      Text(verbatim: text)
      ProgressView().progressViewStyle(.linear)
    }.padding(20).frame(width: 340).environment(\.layoutDirection, AppStyle.direction))
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    return panel
  }

  /// Links the app's binary into /usr/local/bin, so the app from the zip gets
  /// the removemacai command the installer and Homebrew give. Asks first, and
  /// never replaces a file there that isn't a link.
  static func installCommandLineTool() {
    guard let binary = Bundle.main.executablePath else { return }
    if let problem = Pro.persistentProblem(binary) {
      return message(String(localized: "The removemacai command wasn't installed."), problem)
    }
    let path = CommandLineTool.path
    let fm = FileManager.default
    if let existing = try? fm.destinationOfSymbolicLink(atPath: path) {
      if existing == binary {
        return message(String(localized: "The removemacai command is already installed."),
          String(localized: "Open Terminal and run removemacai status."))
      }
    } else if fm.fileExists(atPath: path) {
      return message(String(localized: "Something else is already at \(path)."),
        String(localized: "RemoveMacAI left it as it is. Remove it first, then try again."))
    }
    let confirm = NSAlert()
    confirm.messageText = String(localized: "Install the removemacai command?")
    confirm.informativeText = String(localized: "This links \(path) to this app, so you can run removemacai in Terminal. If you move or delete the app, the command stops working. macOS asks for your password.")
    confirm.addButton(withTitle: String(localized: "Install"))
    confirm.addButton(withTitle: String(localized: "Cancel"))
    guard confirm.runModal() == .alertFirstButtonReturn else { return }
    Task {
      let result = await Task.detached {
        CommandLineTool.link(to: binary, prompt: String(localized: "RemoveMacAI needs your password to install the removemacai command."))
      }.value
      if result.ok {
        message(String(localized: "The removemacai command is installed."),
          String(localized: "Open a new Terminal window and run removemacai status."))
      } else {
        message(String(localized: "The removemacai command wasn't installed."), localizedMessage(Shell.adminError(result)))
      }
    }
  }

  private static func message(_ title: String, _ text: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    alert.runModal()
  }

  static func showAbout() {
    let credits = NSMutableAttributedString(
      string: String(localized: "Changes macOS settings and can restore them.\n\nThe Apple Intelligence part builds on pared by 4evy, which first mapped Apple's asset service and model sets."),
      attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
    NSApp.orderFrontStandardAboutPanel(options: [
      .applicationName: "RemoveMacAI",
      .applicationVersion: appVersion,
      .version: "",
      .credits: credits,
    ])
  }
}
