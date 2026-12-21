import AppKit
import SwiftUI

struct GraphInfo: Equatable {
  enum Status { case loading, unsupported, missing, denied, failed, partial, counted, empty, stopped }
  var status: Status
  var scan: KnowledgeGraph.Scan?
  var unknown: Set<String> = []
  var stopped: Bool { status == .stopped }

  @MainActor
  static func load() async -> GraphInfo {
    guard !SampleMode.active else { return .init(status: .denied) }
    guard Tweaks.tweak(KnowledgeGraph.key)?.supported == true else { return .init(status: .unsupported) }
    return await Task.detached { read(journaled: Engine.loadJournal().entries[KnowledgeGraph.key] != nil) }.value
  }
}

struct GraphSource: Identifiable {
  var id: Int
  var name: String
  var count: Int

  static func sources(_ scan: KnowledgeGraph.Scan) -> [Self] {
    var remaining = max(0, scan.interactions)
    var result: [Self] = []
    for app in scan.apps where app.count > 0 && remaining > 0 {
      let count = min(app.count, remaining)
      result.append(.init(id: result.count, name: app.name, count: count))
      remaining -= count
    }
    if remaining > 0 { result.append(.init(id: result.count, name: L("Other or unattributed"), count: remaining)) }
    return result
  }
}

/// Slice-and-dice areas retain exact proportions at any count or source count.
enum SourceAreas {
  static func physical(_ rect: CGRect, width: CGFloat, rightToLeft: Bool) -> CGRect {
    CGRect(x: rightToLeft ? width - rect.maxX : rect.minX, y: rect.minY,
           width: rect.width, height: rect.height)
  }

  static func rects(counts: [Int], size: CGSize) -> [CGRect] {
    var remaining = CGRect(origin: .zero, size: size)
    var total = Double(counts.reduce(0, +))
    return counts.enumerated().map { index, count in
      guard total > 0 else { return .zero }
      let fraction = Double(count) / total
      var part = remaining
      if index % 2 == 0 {
        part.size.width *= fraction
        remaining.origin.x += part.width
        remaining.size.width -= part.width
      } else {
        part.size.height *= fraction
        remaining.origin.y += part.height
        remaining.size.height -= part.height
      }
      total -= Double(count)
      return part
    }
  }
}

struct SourceBlocks: View {
  @Environment(\.layoutDirection) private var direction
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  let scan: KnowledgeGraph.Scan
  @State private var width: CGFloat = 0
  var height: CGFloat = 82

  var sources: [GraphSource] { GraphSource.sources(scan) }

  func color(_ index: Int) -> Color {
    let dark: [UInt32] = [0x455E56, 0x465B70, 0x60516D, 0x5B5954]
    let light: [UInt32] = [0xDCE9E2, 0xDEE8F2, 0xE9E0EF, 0xE8E5DF]
    let hex = (scheme == .dark ? dark : light)[index % 4]
    return Color(.sRGB, red: Double((hex >> 16) & 255) / 255,
                 green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
  }

  func labelFits(_ source: GraphSource, _ rect: CGRect) -> Bool {
    let text = source.name + "  " + source.count.formatted()
    let width = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)]).width
    return rect.width >= width + 24 && rect.height >= 32
  }

  var body: some View {
    GeometryReader { geo in
      let rects = SourceAreas.rects(counts: sources.map(\.count), size: CGSize(width: geo.size.width, height: height))
      VStack(alignment: .leading, spacing: 8) {
        ZStack(alignment: .topLeading) {
          ForEach(sources) { source in
            let rect = SourceAreas.physical(rects[source.id], width: geo.size.width, rightToLeft: direction == .rightToLeft)
            Rectangle().fill(color(source.id))
              .overlay {
                Rectangle().strokeBorder(contrast == .increased ? Color.primary : AppStyle.background, lineWidth: contrast == .increased ? 1.5 : 1)
              }
              .overlay {
                if labelFits(source, rect) {
                  Text(source.name + "  " + source.count.formatted())
                    .environment(\.layoutDirection, direction)
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.primary).lineLimit(1).padding(.horizontal, 8)
                }
              }
              .frame(width: max(0, rect.width), height: max(0, rect.height))
              .position(x: rect.midX, y: rect.midY)
          }
        }
        .frame(width: geo.size.width, height: height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
      }
    }
    .frame(height: height)
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    .accessibilityElement(children: .ignore)
    .accessibilityRepresentation {
      VStack {
        ForEach(sources) { source in Text(source.name + ": " + source.count.formatted()) }
      }
    }
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 18) { labels }
      VStack(alignment: .leading, spacing: 6) { labels }
    }
  }

  var labels: some View {
    let rects = SourceAreas.rects(counts: sources.map(\.count), size: CGSize(width: width, height: height))
    return ForEach(sources.filter { !labelFits($0, rects[$0.id]) }) { source in
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Rectangle().fill(color(source.id)).frame(width: 8, height: 8)
          .overlay(Rectangle().strokeBorder(.secondary, lineWidth: 0.5)).accessibilityHidden(true)
        Text(source.name).fixedSize(horizontal: false, vertical: true)
        Text(source.count.formatted()).monospacedDigit().fontWeight(.medium)
      }
      .font(.caption).accessibilityHidden(true)
    }
  }
}

struct GraphTotals: View {
  let info: GraphInfo
  var body: some View {
    if let scan = info.scan {
      HStack(spacing: 24) {
        total("people", scan.people)
        total("facts", scan.facts)
      }
    }
  }
  func total(_ name: String, _ count: Int) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Text(info.unknown.contains(name) ? L("Not counted") : count.formatted()).fontWeight(.semibold).monospacedDigit()
      Text(L(name)).foregroundStyle(.secondary)
    }.accessibilityElement(children: .combine)
  }
}

struct KnowledgeGraphHero: View {
  @Environment(AppModel.self) private var model
  let info: GraphInfo

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(headline).font(.system(size: 28, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 570, alignment: .leading)
      if info.stopped {
        Text(model.proState.on()
          ? "The personal knowledge graph is stopped and empty. Pro checks it at every login and stops it again if macOS turned it back on."
          : "The personal knowledge graph is stopped and empty. macOS may turn it back on after a restart, and only Pro stops it again.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else if model.currentAI?.isEmpty == true && info.status == .counted {
        Text("Apple Intelligence is off, but your Mac still builds its personal knowledge graph.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if let scan = info.scan {
        if !info.unknown.contains("conversations"), scan.interactions > 0 {
          SourceBlocks(scan: scan)
        }
        GraphTotals(info: info)
      }
      if info.status == .partial {
        Text(info.unknown.isEmpty
          ? "Partly applied. It stays as it is unless you switch it."
          : "Some records could not be checked. Count again before relying on these totals.")
          .font(.callout).foregroundStyle(.secondary)
      }
      HStack {
        if !info.stopped { GraphAction() }
        Button { model.page = .graph } label: { Label("Open Knowledge Graph", systemImage: "rectangle.stack") }
          .buttonStyle(RoseLinkStyle())
      }
    }
  }

  var headline: String {
    if info.stopped { return L("The knowledge graph is stopped") }
    if info.status == .empty { return L("What macOS remembers") }
    guard let scan = info.scan else { return L("Your Mac keeps a record of who you talk to.") }
    if scan.interactions > 0 {
      return String(localized: "macOS has logged \(scan.interactions.formatted()) of your conversations.")
    }
    if scan.people > 0 { return String(localized: "macOS has logged \(scan.people.formatted()) people in your life.") }
    return L("Your Mac keeps a record of who you talk to.")
  }
}

struct KnowledgeGraphView: View {
  @Environment(AppModel.self) private var model
  @State private var info = GraphInfo(status: .loading)
  @State private var loads = 0

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        PageHeading(title: info.stopped ? "The knowledge graph is stopped" : "What macOS remembers")
        if let scan = info.scan {
          counts(scan)
        } else {
          unavailable
        }
      }
      .padding(36).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity)
    }
    .background(AppStyle.background)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if info.scan != nil || info.status == .denied || info.status == .failed {
        HStack {
          if info.status == .denied {
            Button("Open Full Disk Access Settings") { Commands.openFullDiskAccessSettings() }.buttonStyle(PrimaryActionStyle())
          } else if info.status == .failed {
            Button("Try Again") { Task { await refresh() } }.buttonStyle(PrimaryActionStyle())
          } else
          if info.stopped {
            Button("Undo…") { model.page = .changes }.buttonStyle(PrimaryActionStyle())
          } else { GraphAction() }
          Spacer()
        }.padding(.horizontal, 36).padding(.vertical, 14).frame(maxWidth: 920).frame(maxWidth: .infinity).background(.bar)
      }
    }
    .navigationTitle("Knowledge Graph")
    .toolbar { ToolbarItem { Button { Task { await refresh() } } label: { Label("Reload", systemImage: "arrow.clockwise") } } }
    .task(id: model.graphRefresh) { await refresh() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await refresh() }
    }
  }

  func refresh() async {
    loads += 1
    let load = loads
    let next: GraphInfo
    if let sample = model.sampleGraph { next = sample } else { next = await GraphInfo.load() }
    if load == loads { info = next }
  }

  @ViewBuilder
  func counts(_ scan: KnowledgeGraph.Scan) -> some View {
    if info.stopped {
      EmptyView()
    } else {
      Text("It holds who you talk to and how often, the names you gave faces in Photos, relationships like Mother or Partner, and places you have been.")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    if info.status == .partial {
      Label(info.unknown.isEmpty
        ? "Partly applied. It stays as it is unless you switch it."
        : "Some records could not be checked. Count again before relying on these totals.", systemImage: "exclamationmark.triangle")
        .foregroundStyle(.secondary)
    }
    VStack(alignment: .leading, spacing: 12) {
      Text("Counted on this Mac").font(.headline)
      Divider()
      countRow("people", scan.people)
      Divider()
      countRow("conversations", scan.interactions)
      if scan.interactions > 0, !info.unknown.contains("conversations") {
        SourceBlocks(scan: scan, height: 170)
      }
      Divider()
      countRow("facts", scan.facts)
      Divider()
      Text("Counts only. No names or message text. Nothing sent.").font(.caption).foregroundStyle(.secondary)
    }
    if info.stopped {
      Text(model.proState.on()
        ? "The personal knowledge graph is stopped and empty. Pro checks it at every login and stops it again if macOS turned it back on."
        : "The personal knowledge graph is stopped and empty. macOS may turn it back on after a restart, and only Pro stops it again.")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    VStack(alignment: .leading, spacing: 8) {
      Text("Siri and Spotlight may suggest people and places less well.")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Text("Apps and Siri keep their own activity logs. Undo lets macOS rebuild this graph from those logs.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  func countRow(_ name: String, _ count: Int) -> some View {
    HStack {
      Text(L(name).prefix(1).localizedUppercase + L(name).dropFirst()).fontWeight(.medium)
      Spacer()
      Text(info.unknown.contains(name) ? L("Not counted") : count.formatted()).monospacedDigit()
    }.padding(.vertical, 6).accessibilityElement(children: .combine)
  }

  @ViewBuilder
  var unavailable: some View {
    switch info.status {
    case .loading:
      ProgressView("Counting…")
    case .denied:
      Text("Apple calls it the knowledge graph. macOS fills it from your messages, calls and photos, even with Apple Intelligence turned off, and System Settings has nothing that stops it.")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Label("To count it, RemoveMacAI needs Full Disk Access", systemImage: "lock.doc").font(.headline)
      Divider()
      VStack(alignment: .leading, spacing: 22) {
        step(1, "Open Full Disk Access Settings.")
        step(2, "Turn on RemoveMacAI.")
        step(3, "If macOS asks, choose Quit & Reopen, then come back here.")
      }
      Divider()
      Text("Full Disk Access can allow access to all your files. This count reads only the graph's files. You can revoke access in System Settings.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Text("Free. The count never leaves your Mac.").font(.caption).foregroundStyle(.secondary)
    case .missing:
      Text("The knowledge graph files were not found.").foregroundStyle(.secondary)
    case .unsupported:
      let since = Tweaks.tweak(KnowledgeGraph.key)?.since ?? (27, 0)
      Text("Needs macOS \(since.0).\(since.1) or newer.").foregroundStyle(.secondary)
    default:
      Label("The graph could not be read. No counts are available.", systemImage: "exclamationmark.triangle")
      Button("Open Full Disk Access Settings") { Commands.openFullDiskAccessSettings() }
    }
  }

  func step(_ number: Int, _ title: LocalizedStringKey) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      StepBadge(number: number, active: false)
      Text(title).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct GraphAction: View {
  @Environment(AppModel.self) private var model
  var source = "app-knowledge-graph"
  var body: some View {
    if model.proState.on(), let tweak = Tweaks.tweak(KnowledgeGraph.key) {
      Button("Stop It…") { model.toggle(tweak, true); model.reviewing = true }
        .buttonStyle(PrimaryActionStyle()).controlSize(.large)
    } else if model.proState.paused() {
      Button("Confirm Subscription") { model.page = .pro }.buttonStyle(PrimaryActionStyle())
    } else if Pro.forSale {
      Link("Stop It with Pro", destination: Pro.buyURL(from: source)).buttonStyle(PrimaryActionStyle()).controlSize(.large)
    }
  }
}

struct KnowledgeGraphPrivacyRow: View {
  @Environment(AppModel.self) private var model
  let tweak: Tweak
  @State private var info = GraphInfo(status: .loading)
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if model.proState.on() { TweakRow(tweak: tweak) }
      else {
        Text(L(tweak.title)).font(.headline)
        Text(L(tweak.detail)).font(.callout).foregroundStyle(.secondary)
        if let caveat = tweak.caveat { Text(L(caveat)).font(.caption).foregroundStyle(.secondary) }
      }
      if info.stopped {
        Text("The knowledge graph is stopped").foregroundStyle(.secondary)
        Button("Undo…") { model.page = .changes }.buttonStyle(RoseLinkStyle())
      } else {
        if let scan = info.scan, !info.unknown.contains("conversations") {
          Text("macOS has logged \(scan.interactions.formatted()) of your conversations.")
            .font(.callout).foregroundStyle(.secondary)
        } else if info.status == .denied {
          Text("To count it, RemoveMacAI needs Full Disk Access").font(.callout).foregroundStyle(.secondary)
        }
        if !model.proState.on() { GraphAction(source: "app-privacy-knowledge-graph") }
      }
      Button("Inspect…") { model.page = .graph }.buttonStyle(RoseLinkStyle())
    }.padding(.vertical, 8)
    .task(id: model.graphRefresh) {
      if let sample = model.sampleGraph { info = sample } else { info = await GraphInfo.load() }
    }
  }
}
