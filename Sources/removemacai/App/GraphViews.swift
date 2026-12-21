import AppKit
import SwiftUI

/// A drawing of the personal knowledge graph: you in the middle, with the
/// people, conversations and facts macOS keeps around you.
struct GraphPicture: View {
  enum Style { case unknown, counted, stopped }
  var style: Style
  var scan: KnowledgeGraph.Scan?
  var labels = true

  static let people = Color.indigo
  static let conversations = Color.teal
  static let facts = Color.orange
  static let size = CGSize(width: 500, height: 430)

  struct Cluster {
    var center: CGPoint
    var color: Color
    var dots: [(CGPoint, CGFloat)]
    var links: [(CGPoint, CGPoint)]
  }

  /// The same layout every time, so the picture doesn't jump between visits.
  static let clusters: [Cluster] = {
    var rng = SplitMix(seed: 11)
    let mid = CGPoint(x: size.width / 2, y: size.height * 0.52)
    let plan: [(CGPoint, Color, Int, CGFloat)] = [
      (CGPoint(x: mid.x - 150, y: mid.y - 105), people, 16, 92),
      (CGPoint(x: mid.x + 150, y: mid.y - 40), conversations, 24, 108),
      (CGPoint(x: mid.x - 95, y: mid.y + 125), facts, 18, 92),
    ]
    return plan.map { center, color, count, reach in
      var dots: [(CGPoint, CGFloat)] = []
      for _ in 0..<count {
        let angle = rng.next(0, 2 * .pi), distance = rng.next(34, reach)
        let x = min(max(center.x + cos(angle) * distance, 14), size.width - 14)
        let y = min(max(center.y + sin(angle) * distance * 0.85, 14), size.height - 14)
        dots.append((CGPoint(x: x, y: y), [2.5, 3, 3.5, 4, 5][Int(rng.next(0, 4.99))]))
      }
      var links: [(CGPoint, CGPoint)] = []
      for _ in 0..<(count / 3) {
        links.append((dots[Int(rng.next(0, CGFloat(count) - 0.01))].0, dots[Int(rng.next(0, CGFloat(count) - 0.01))].0))
      }
      return Cluster(center: center, color: color, dots: dots, links: links)
    }
  }()

  var body: some View {
    Canvas { context, canvas in
      let scale = min(canvas.width / Self.size.width, canvas.height / Self.size.height)
      context.translateBy(x: (canvas.width - Self.size.width * scale) / 2, y: (canvas.height - Self.size.height * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      let mid = CGPoint(x: Self.size.width / 2, y: Self.size.height * 0.52)
      let line = Color.secondary.opacity(style == .counted ? 0.3 : 0.18)
      let grey = Color.secondary.opacity(0.35)

      if style != .stopped {
        for cluster in Self.clusters {
          var path = Path()
          path.move(to: mid)
          path.addLine(to: cluster.center)
          context.stroke(path, with: .color(line), lineWidth: 1.6)
          var thin = Path()
          for dot in cluster.dots {
            thin.move(to: cluster.center)
            thin.addLine(to: dot.0)
          }
          for link in cluster.links {
            thin.move(to: link.0)
            thin.addLine(to: link.1)
          }
          context.stroke(thin, with: .color(line), lineWidth: 0.8)
        }
        for cluster in Self.clusters {
          let color = style == .counted ? cluster.color : grey
          for (point, r) in cluster.dots {
            context.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                         with: .color(style == .counted ? color.opacity(0.6) : color))
          }
          let hub = CGRect(x: cluster.center.x - 13, y: cluster.center.y - 13, width: 26, height: 26)
          context.fill(Path(ellipseIn: hub.insetBy(dx: -3, dy: -3)), with: .color(Color(nsColor: .controlBackgroundColor)))
          context.fill(Path(ellipseIn: hub), with: .color(color))
        }
      } else {
        let safe = Color.green
        let ring = CGRect(x: mid.x - 52, y: mid.y - 52, width: 104, height: 104)
        context.fill(Path(ellipseIn: ring), with: .color(safe.opacity(0.08)))
        context.stroke(Path(ellipseIn: ring), with: .color(safe.opacity(0.55)), lineWidth: 1.5)
        let ghost = Color.secondary.opacity(0.22)
        for cluster in Self.clusters {
          let dx = cluster.center.x - mid.x, dy = cluster.center.y - mid.y
          let length = (dx * dx + dy * dy).squareRoot()
          let at = { (d: CGFloat) in CGPoint(x: mid.x + dx / length * d, y: mid.y + dy / length * d) }
          var cut = Path()
          cut.move(to: at(60))
          cut.addLine(to: at(length / 2 - 8))
          cut.move(to: at(length / 2 + 8))
          cut.addLine(to: at(length - 20))
          context.stroke(cut, with: .color(ghost), style: StrokeStyle(lineWidth: 1.2, dash: [4, 5]))
          for (point, r) in cluster.dots {
            context.stroke(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                           with: .color(ghost), lineWidth: 0.8)
          }
          let hub = CGRect(x: cluster.center.x - 13, y: cluster.center.y - 13, width: 26, height: 26)
          context.stroke(Path(ellipseIn: hub), with: .color(cluster.color.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        }
      }

      let you = CGRect(x: mid.x - 30, y: mid.y - 30, width: 60, height: 60)
      context.fill(Path(ellipseIn: you), with: .color(style == .counted ? Color.primary : style == .stopped ? Color.green : Color.secondary))
      context.draw(Text("You").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(nsColor: .controlBackgroundColor)), at: mid)

      guard labels else { return }
      let values = [scan?.people, scan?.interactions, scan?.facts]
      let names: [LocalizedStringKey] = ["people", "conversations", "facts"]
      let spots: [(CGPoint, UnitPoint)] = [
        (CGPoint(x: Self.clusters[0].center.x + 20, y: Self.clusters[0].center.y - 40), .leading),
        (CGPoint(x: Self.clusters[1].center.x + 6, y: Self.clusters[1].center.y + 112), .center),
        (CGPoint(x: Self.clusters[2].center.x + 20, y: Self.clusters[2].center.y + 22), .leading),
      ]
      for i in 0..<3 {
        let number = style == .counted ? (values[i] ?? 0).formatted() : style == .stopped ? 0.formatted() : "?"
        let point = spots[i].0
        context.draw(Text(number).font(.system(size: 24, weight: .bold)).monospacedDigit()
          .foregroundStyle(style == .counted ? Color.primary : Color.secondary), at: point, anchor: anchor(spots[i].1, top: true))
        context.draw(Text(names[i]).font(.system(size: 12)).foregroundStyle(.secondary),
                     at: CGPoint(x: point.x, y: point.y + 30), anchor: anchor(spots[i].1, top: true))
      }
    }
    .accessibilityElement()
    .accessibilityLabel(accessibilityText)
  }

  func anchor(_ side: UnitPoint, top: Bool) -> UnitPoint {
    side == .leading ? .topLeading : .top
  }

  var accessibilityText: Text {
    switch style {
    case .counted:
      return Text("The knowledge graph on this Mac holds \((scan?.people ?? 0).formatted()) people, \((scan?.interactions ?? 0).formatted()) conversations and \((scan?.facts ?? 0).formatted()) facts.")
    case .unknown: return Text("Personal knowledge graph")
    case .stopped: return Text("macOS isn't building a profile of you")
    }
  }
}

/// A small seeded random number generator, so the graph has the same shape every time.
struct SplitMix {
  var state: UInt64
  init(seed: UInt64) { state = seed }
  mutating func next(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return low + (high - low) * CGFloat(z >> 11) / CGFloat(1 << 53)
  }
}

/// What the knowledge graph views show, read off the main thread.
struct GraphInfo: Equatable {
  var scan: KnowledgeGraph.Scan?
  var stopped: Bool

  /// nil when this Mac has no knowledge graph, or it's empty and nobody stopped it.
  @MainActor
  static func load() async -> GraphInfo? {
    guard Tweaks.tweak(KnowledgeGraph.key)?.supported == true else { return nil }
    let journaled = Engine.loadJournal().entries[KnowledgeGraph.key] != nil
    return await Task.detached {
      guard KnowledgeGraph.access() != .missing else { return nil }
      let info = GraphInfo(scan: KnowledgeGraph.scan(), stopped: KnowledgeGraph.state(journaled: journaled) == .applied)
      return info.scan?.isEmpty == true && !info.stopped ? nil : info
    }.value
  }
}

/// The big Overview card: the graph on the left, what it means and what to do on the right.
struct KnowledgeGraphHero: View {
  @Environment(AppModel.self) private var model
  let info: GraphInfo

  var style: GraphPicture.Style { info.stopped ? .stopped : info.scan == nil ? .unknown : .counted }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 0) {
        picture.frame(minWidth: 330, maxWidth: .infinity).frame(height: style == .stopped ? 320 : 380)
          .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14))
        text.padding(.vertical, 26).padding(.trailing, 26).padding(.leading, 6)
          .frame(width: 340, alignment: .topLeading)
          .frame(maxHeight: .infinity, alignment: .topLeading)
      }
      VStack(alignment: .leading, spacing: 0) {
        picture.frame(height: style == .stopped ? 260 : 300).frame(maxWidth: .infinity)
          .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
        text.padding(22)
      }
    }
    .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
  }

  var picture: some View {
    ZStack(alignment: .topLeading) {
      DotGrid()
      GraphPicture(style: style, scan: info.scan).padding(.top, 26).padding(10)
      Text("Personal knowledge graph").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(16)
    }
  }

  @ViewBuilder
  var text: some View {
    VStack(alignment: .leading, spacing: 12) {
      switch style {
      case .stopped:
        Text("macOS isn't building a profile of you").font(.title.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        Text(Pro.unlocked
          ? "The personal knowledge graph is stopped and empty. Pro checks it at every login and stops it again if macOS turned it back on."
          : "The personal knowledge graph is stopped and empty. macOS may turn it back on after a restart, and only Pro stops it again.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      case .counted:
        let scan = info.scan ?? .init()
        Text(scan.interactions > 0
          ? String(localized: "macOS has logged \(scan.interactions.formatted()) of your conversations.")
          : scan.people > 0
            ? String(localized: "macOS has logged \(scan.people.formatted()) people in your life.")
            : String(localized: "Your Mac keeps a record of who you talk to."))
          .font(.title.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        if !scan.apps.isEmpty {
          Text("Most of it came from \(appList(scan)).").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Text("RemoveMacAI counted this on your Mac and sent nothing. The numbers keep going up with Apple Intelligence off, and Apple gives you no setting to stop it.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Text("It holds who you talk to and how often, the names you gave faces in Photos, relationships like Mother or Partner, and places you have been.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 4)
        action
      case .unknown:
        Text("Your Mac keeps a record of who you talk to.").font(.title.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        Text("Apple calls it the knowledge graph. macOS fills it from your messages, calls and photos, even with Apple Intelligence turned off, and System Settings has nothing that stops it.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 4)
        Text("To count it, RemoveMacAI needs Full Disk Access").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 7) {
          step(1, "Open Full Disk Access Settings.")
          step(2, "Turn on RemoveMacAI.")
          step(3, "If macOS asks, choose Quit & Reopen, then come back here.")
        }
        HStack(spacing: 12) {
          Button("Open Full Disk Access Settings") { Commands.openFullDiskAccessSettings() }
            .buttonStyle(.borderedProminent).controlSize(.large)
          Text("Free. The count never leaves your Mac.").font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Text("macOS will warn that the app could read all your files. It only reads the knowledge graph's own files.")
          .font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 9) {
      Text(verbatim: "\(n)").font(.caption.weight(.bold)).foregroundStyle(.tint)
        .frame(width: 20, height: 20).background(Circle().fill(.tint.opacity(0.14)))
      Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  var action: some View {
    if Pro.unlocked, let tweak = Tweaks.tweak(KnowledgeGraph.key) {
      Button("Stop It…") {
        model.toggle(tweak, true)
        model.reviewing = true
      }
      .buttonStyle(.borderedProminent).controlSize(.large)
    } else if Pro.load().paused() {
      Button("Confirm Subscription") { model.page = .pro }
        .buttonStyle(.borderedProminent).controlSize(.large)
    } else if Pro.forSale {
      Link("Stop It with Pro", destination: Pro.buyURL(from: "app-knowledge-graph"))
        .buttonStyle(.borderedProminent).controlSize(.large)
      Text("$49 once. Pro deletes all of it and checks again every time you log in.")
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  func appList(_ scan: KnowledgeGraph.Scan) -> String {
    scan.apps.map { $0.name + " (" + $0.count.formatted() + ")" }.formatted(.list(type: .and))
  }
}

struct DotGrid: View {
  var body: some View {
    Canvas { context, size in
      let dot = Color.secondary.opacity(0.16)
      var y: CGFloat = 9
      while y < size.height {
        var x: CGFloat = 9
        while x < size.width {
          context.fill(Path(ellipseIn: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)), with: .color(dot))
          x += 18
        }
        y += 18
      }
    }
    .accessibilityHidden(true)
  }
}

/// The knowledge graph at the top of Privacy, with a small copy of the graph.
struct KnowledgeGraphPrivacyRow: View {
  @Environment(AppModel.self) private var model
  let tweak: Tweak
  @State private var info: GraphInfo?

  var body: some View {
    HStack(alignment: .center, spacing: 16) {
      GraphPicture(style: info?.stopped == true ? .stopped : info?.scan == nil ? .unknown : .counted, scan: info?.scan, labels: false)
        .padding(4)
        .frame(width: 112, height: 96)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
      if Pro.unlocked {
        TweakRow(tweak: tweak)
      } else if info?.stopped == true {
        VStack(alignment: .leading, spacing: 4) {
          Text(L(tweak.title)).font(.headline)
          Text("macOS isn't building a profile of you").font(.callout).foregroundStyle(.secondary)
        }
        Spacer(minLength: 8)
      } else {
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Text(L(tweak.title)).font(.headline)
            Text("Pro").font(.caption.weight(.semibold)).foregroundStyle(.tint)
              .padding(.horizontal, 6).padding(.vertical, 1)
              .background(RoundedRectangle(cornerRadius: 5).fill(.tint.opacity(0.14)))
          }
          if let scan = info?.scan, !scan.isEmpty {
            Text("Your Mac has logged \(scan.people.formatted()) people and \(scan.interactions.formatted()) conversations. This deletes them and keeps the list from growing back.")
              .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          } else {
            Text(L(tweak.detail)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          Text("Siri and Spotlight will be worse at suggesting people and places. Undo lets macOS start logging again.")
            .font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 8)
        if Pro.load().paused() {
          Button("Confirm Subscription") { model.page = .pro }
            .buttonStyle(.borderedProminent)
        } else if Pro.forSale {
          Link("Stop It with Pro", destination: Pro.buyURL(from: "app-privacy-knowledge-graph"))
            .buttonStyle(.borderedProminent)
        }
      }
    }
    .padding(.vertical, 4)
    .task(id: model.graphRefresh) { info = await GraphInfo.load() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { info = await GraphInfo.load() }
    }
  }
}
