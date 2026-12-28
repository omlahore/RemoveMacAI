import SwiftUI

struct SavedProfileView: View {
  @Environment(AppModel.self) private var model
  @State private var report = SavedProfile.Report(status: .loading)
  @State private var loads = 0
  @State private var showingNames = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        PageHeading(title: "What macOS saved about you")
        if report.status != .empty {
          Text("macOS picks names, topics and places out of what you do in your apps and keeps them in a file on this Mac. It uses them for suggestions.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if report.hasCounts { counts } else { unavailable }
      }
      .padding(36).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity)
    }
    .background(AppStyle.background)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if report.status == .denied || report.status == .failed {
        HStack {
          if report.status == .denied {
            FullDiskAccessButton(hint: false, primary: true)
          } else {
            Button("Try Again") { Task { await refresh() } }.buttonStyle(PrimaryActionStyle())
          }
          Spacer()
        }.padding(.horizontal, 36).padding(.vertical, 14).frame(maxWidth: 920).frame(maxWidth: .infinity).background(.bar)
      }
    }
    .navigationTitle("Saved About You")
    .toolbar { ToolbarItem { Button { Task { await refresh() } } label: { Label("Reload", systemImage: "arrow.clockwise") } } }
    .task(id: model.sampleSavedID) { await refresh() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await refresh() }
    }
  }

  func refresh() async {
    loads += 1
    let load = loads
    let next: SavedProfile.Report
    if SampleMode.active {
      next = model.sampleSaved ?? .init(status: .denied)
    } else {
      next = await Task.detached { SavedProfile.read() }.value
    }
    guard load == loads else { return }
    if !next.hasCounts { showingNames = false }
    report = next
  }

  @ViewBuilder
  var counts: some View {
    if report.status == .partial {
      Label("Some records could not be checked. Count again before relying on these totals.", systemImage: "exclamationmark.triangle")
        .foregroundStyle(.secondary)
    }
    VStack(alignment: .leading, spacing: 12) {
      Text("Counted on this Mac").font(.headline)
      Divider()
      row(L("Names"), report.names, .names)
      Divider()
      row(L("Topics"), report.topics, .topics)
      Divider()
      row(L("Places"), report.places, .places)
      Divider()
      Text("macOS saves topics as codes without names, so this page can only count them.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    if report.items > 0, !report.unknown.contains(.apps) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Where they came from").font(.headline)
        SourceBlocks(scan: .init(interactions: report.items, apps: report.apps), height: 170)
        itemsNote
      }
    }
    if !report.topNames.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Names saved most often").font(.headline)
          Spacer()
          Button(showingNames ? "Hide Names" : "Show Names") { showingNames.toggle() }.buttonStyle(RoseLinkStyle())
        }
        if showingNames {
          ForEach(report.topNames, id: \.name) { name in
            Divider()
            HStack {
              Text(name.name).fontWeight(.medium)
              Spacer()
              Text(name.count.formatted()).monospacedDigit()
            }.padding(.vertical, 2).accessibilityElement(children: .combine)
          }
          itemsNote
        }
      }
    }
    Text("RemoveMacAI only reads this file. It changes nothing and sends nothing.").font(.caption).foregroundStyle(.secondary)
  }

  var itemsNote: some View {
    Text("Each number counts items, such as emails.").font(.caption).foregroundStyle(.secondary)
  }

  func row(_ title: String, _ count: Int, _ part: SavedProfile.Part) -> some View {
    HStack {
      Text(title).fontWeight(.medium)
      Spacer()
      Text(report.unknown.contains(part) ? L("Not counted") : count.formatted()).monospacedDigit()
    }.padding(.vertical, 6).accessibilityElement(children: .combine)
  }

  @ViewBuilder
  var unavailable: some View {
    switch report.status {
    case .loading:
      ProgressView("Counting…")
    case .denied:
      FullDiskAccessSteps()
      Text("Full Disk Access can allow access to all your files. This page reads only one file. You can revoke access in System Settings.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Text("Free. The count never leaves your Mac.").font(.caption).foregroundStyle(.secondary)
    case .missing:
      Text("The file macOS keeps this in was not found.").foregroundStyle(.secondary)
    case .empty:
      Text("macOS hasn't saved any names, topics or places here.").foregroundStyle(.secondary)
    default:
      Label("The file could not be read. No counts are available.", systemImage: "exclamationmark.triangle")
    }
  }
}
