import Foundation

/// The names, topics and places macOS picks out of a person's apps and keeps
/// for suggestions. Reading them changes nothing.
enum SavedProfile {
  /// The self-test points this at a temporary file.
  static var path = NSHomeDirectory() + "/Library/PersonalizationPortrait/PPSQLDatabase.db"

  enum Status { case loading, missing, denied, failed, partial, counted, empty }
  enum Part { case names, topics, places, apps, topNames }
  typealias Tally = (name: String, count: Int)

  struct Report {
    var status: Status
    var names = 0
    var topics = 0
    var places = 0
    /// Emails and other items something was taken from.
    var items = 0
    /// The apps most items came from, largest first.
    var apps: [Tally] = []
    var topNames: [Tally] = []
    var unknown: Set<Part> = []

    var hasCounts: Bool { status == .counted || status == .partial }
  }

  /// Closing a file drops this process's locks on it, so a second read must
  /// not open and close it while SQLite is still reading.
  private static let lock = NSLock()

  static func read() -> Report {
    lock.lock()
    defer { lock.unlock() }
    let fd = open(path, O_RDONLY)
    guard fd >= 0 else {
      switch errno {
      case ENOENT: return Report(status: .missing)
      case EPERM, EACCES: return Report(status: .denied)
      default: return Report(status: .failed)
      }
    }
    close(fd)
    guard let db = try? KnowledgeGraph.Database(path, write: false), (try? db.run("BEGIN")) != nil else {
      return Report(status: .failed)
    }
    defer { try? db.run("ROLLBACK") }

    var report = Report(status: .counted)
    func part(_ part: Part, _ body: () throws -> Void) {
      do { try body() } catch { report.unknown.insert(part) }
    }
    part(.names) { report.names = try db.int("SELECT count(DISTINCT lc_name) FROM ne_records") }
    part(.topics) { report.topics = try db.int("SELECT count(DISTINCT topic_id) FROM tp_records") }
    part(.places) {
      report.places = try db.int("""
        SELECT count(DISTINCT coalesce(cll_latitude_degrees || ',' || cll_longitude_degrees,
          nullif(trim(coalesce(clp_name, '') || char(9) || coalesce(clp_locality, ''), char(9) || ' '), ''), hex(uuid)))
        FROM loc_records
        """)
    }
    part(.apps) {
      // UNION keeps an item that gave several names and topics from counting twice.
      let used = """
        WITH used AS (SELECT source_id FROM ne_records UNION SELECT source_id FROM tp_records UNION SELECT source_id FROM loc_records)
        """
      report.items = try db.int(used + " SELECT count(*) FROM used")
      report.apps = try tallies(db, used + """
         SELECT count(*) || char(9) || bundle_id FROM used JOIN sources ON sources.id = used.source_id
        WHERE trim(bundle_id) != '' GROUP BY bundle_id ORDER BY count(*) DESC, bundle_id LIMIT 3
        """).map { (KnowledgeGraph.appName($0.name), $0.count) }
    }
    part(.topNames) {
      report.topNames = try tallies(db, """
        SELECT count(DISTINCT source_id) || char(9) || min(name) FROM ne_records
        GROUP BY lc_name ORDER BY count(DISTINCT source_id) DESC, lc_name LIMIT 10
        """)
    }
    if report.unknown.isSuperset(of: [.names, .topics, .places]) { return Report(status: .failed) }
    if !report.unknown.isEmpty {
      report.status = .partial
    } else if report.names + report.topics + report.places == 0 {
      report.status = .empty
    }
    return report
  }

  private static func tallies(_ db: KnowledgeGraph.Database, _ sql: String) throws -> [Tally] {
    try db.strings(sql).compactMap { row in
      let parts = row.split(separator: "\t", maxSplits: 1)
      guard parts.count == 2, let count = Int(parts[0]) else { return nil }
      return (String(parts[1]), count)
    }
  }
}

extension Commands {
  static func saved(names: Bool) -> Bool {
    let report = SavedProfile.read()
    print(Term.bold("What macOS saved about you"))
    switch report.status {
    case .missing:
      print(Term.dim("  The file macOS keeps this in was not found."))
      return true
    case .denied:
      print(Term.dim("  Your terminal app needs Full Disk Access to count this. Turn it on in System Settings > Privacy & Security, then try again."))
      return false
    case .loading, .failed:
      print(Term.dim("  The file could not be read. No counts are available."))
      return false
    case .empty:
      print(Term.dim("  macOS hasn't saved any names, topics or places here."))
      return true
    case .counted, .partial: break
    }
    func line(_ title: String, _ count: Int, _ part: SavedProfile.Part) {
      print("  " + Term.pad(title, 40) + Term.yellow(report.unknown.contains(part) ? "unknown" : count.formatted()))
    }
    line("Names", report.names, .names)
    line("Topics", report.topics, .topics)
    line("Places", report.places, .places)
    line("Items they came from, such as emails", report.items, .apps)
    for app in report.apps {
      print("  " + Term.dim(Term.pad("  from \(app.name)", 40) + app.count.formatted()))
    }
    if names {
      print()
      print(Term.bold("Names saved most often"))
      if report.unknown.contains(.topNames) { print(Term.dim("  unknown")) }
      for name in report.topNames { print("  " + Term.pad(name.name, 40) + name.count.formatted()) }
    } else if !report.topNames.isEmpty {
      print(Term.dim("  See the names saved most often with: removemacai saved --names"))
    }
    print(Term.dim("  This only reads the file. It changes nothing and sends nothing."))
    return true
  }
}
