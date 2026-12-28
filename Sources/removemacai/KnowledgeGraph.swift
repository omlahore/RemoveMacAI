import AppKit
import Foundation
import SQLite3

/// The database macOS builds of the people, places and messages on a Mac.
/// Each part of it is a view with its own on/off state, and this sets the
/// personal ones to the off state macOS already has. graph.db and the faces in
/// keyvalue.db are written without a view, so their tables drop new rows instead.
enum KnowledgeGraph {
  /// The self-test points these at a temporary folder and stops nothing.
  static var folder = NSHomeDirectory() + "/Library/IntelligencePlatform"
  static var entities = NSHomeDirectory() + "/Library/Biome/databases/IntelligencePlatform.Entity/IntelligencePlatform.Entity.sqlite3"
  static var stopServices = {
    for name in ["knowledgeconstructiond", "BiomeAgent", "IntelligencePlatformComputeService", "intelligenceplatformd"] {
      _ = Shell.run("/usr/bin/pkill", ["-9", "-U", String(getuid()), "-x", name])
    }
  }
  static var startService = {
    _ = Engine.launchctl(["kickstart", "gui/\(Engine.uid)/com.apple.intelligenceplatformd"])
  }

  static let key = "knowledge-graph"
  static var needsAccess: String {
    String(localized: "RemoveMacAI needs Full Disk Access to change this. Turn it on in System Settings > Privacy & Security, then try again.")
  }

  /// Views holding public data, such as holidays, and Biome's own indexes.
  static let personal = """
    SELECT id FROM viewConfigRecord WHERE generationType != 'biomeIncremental'
    AND name NOT IN ('sportsTeams', 'holidayEvent', 'sourceConfidence', 'initializeGlobalKnowledgeAssets')
    """
  static let publicTables: Set<String> = ["HolidayEvent", "SportsTeams"]
  /// Bookkeeping the pipeline needs to finish a run.
  static let bookkeeping: Set<String> = [
    "schemaMetadata", "phase_status", "construction_phase_status", "progress_tokens", "construction_progress_tokens",
    "graph_state", "configs",
  ]
  static let guardName = "removemacai_views"
  /// Named faces from Photos, and which person each id stands for.
  static let faces = "domain LIKE 'VisionSignals%'"
  static let keyvalueGuard = "removemacai_keyvalue"

  enum Access { case ok, denied, missing }

  private static var probe: (path: String, fd: Int32, inode: ino_t)?
  private static let probeLock = NSLock()

  static func access() -> Access {
    probeLock.lock()
    defer { probeLock.unlock() }
    let path = folder + "/views.db"
    var now = stat()
    let exists = stat(path, &now) == 0
    if let p = probe, p.path == path, exists, now.st_ino == p.inode { return .ok }
    if let p = probe {
      close(p.fd)
      probe = nil
    }
    var fd = open(path, O_RDWR)
    if fd < 0 && errno == EACCES { fd = open(path, O_RDONLY) }
    guard fd >= 0 else { return errno == ENOENT ? .missing : .denied }
    var opened = stat()
    fstat(fd, &opened)
    probe = (path, fd, opened.st_ino)
    return .ok
  }

  // MARK: scan

  /// What the knowledge graph holds about the person using this Mac. Reading
  /// it changes nothing and sends nothing.
  struct Scan: Equatable {
    var people = 0
    var interactions = 0
    var facts = 0
    /// The apps most interactions came from, largest first.
    var apps: [(name: String, count: Int)] = []

    var isEmpty: Bool { people == 0 && interactions == 0 && facts == 0 }

    static func == (a: Scan, b: Scan) -> Bool {
      a.people == b.people && a.interactions == b.interactions && a.facts == b.facts
        && a.apps.map(\.name) == b.apps.map(\.name) && a.apps.map(\.count) == b.apps.map(\.count)
    }
  }

  /// nil when macOS won't let RemoveMacAI read the folder.
  static func scan() -> Scan? {
    if access() == .denied { return nil }
    var scan = Scan()
    scan.people = (try? peopleLeft()) ?? 0
    let remembers = folder + "/Artifacts/siri/remembers/view.db"
    if FileManager.default.fileExists(atPath: remembers), let db = try? Database(remembers, write: false) {
      scan.interactions = (try? db.int("SELECT count(*) FROM interactions")) ?? 0
      let rows = (try? db.strings("""
        SELECT bundleId || char(9) || count(*) FROM interactions WHERE bundleId IS NOT NULL AND bundleId != ''
        GROUP BY bundleId ORDER BY count(*) DESC LIMIT 3
        """)) ?? []
      scan.apps = rows.compactMap { row in
        let parts = row.split(separator: "\t")
        guard parts.count == 2, let n = Int(parts[1]) else { return nil }
        return (appName(String(parts[0])), n)
      }
    }
    let graphPath = folder + "/graph.db"
    if FileManager.default.fileExists(atPath: graphPath), let graph = try? Database(graphPath, write: false) {
      for table in ["stable_graph", "event_graph"] {
        scan.facts += (try? graph.int("SELECT count(*) FROM \(table)")) ?? 0
      }
    }
    return scan
  }

  /// The app's own name when it's installed, else the last part of its id.
  static func appName(_ bundleID: String) -> String {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
      return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
  }

  // MARK: state

  static func state(journaled: Bool = Engine.loadJournal().entries[key] != nil) -> TweakState {
    switch access() {
    case .missing: return .notApplied
    case .denied: return journaled ? .partial : .notApplied
    case .ok: break
    }
    do {
      let views = try Database(folder + "/views.db", write: false)
      let graph = try Database(folder + "/graph.db", write: false)
      let keyvalue = try Database(folder + "/keyvalue.db", write: false)
      let faceGuard = try keyvalue.int("SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name = '\(keyvalueGuard)'")
      let on = try views.int("SELECT count(*) FROM viewState WHERE enabledStatus = 0 AND viewOrderedId IN (\(personal))")
      let guards = try views.int("SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name LIKE '\(guardName)%'")
      let blocked = Set(try graph.strings("SELECT tbl_name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'removemacai_%'"))
      // macOS recreates its working tables on each run, which drops their
      // guards. An empty one holds nothing, so only a filled one counts.
      let open = try graph.dataTables().filter {
        try !blocked.contains($0) && graph.int("SELECT count(*) FROM \"\($0)\"") > 0
      }
      if on == 0 && guards == 2 && faceGuard == 1 && open.isEmpty { return try peopleLeft() == 0 ? .applied : .partial }
      return guards == 0 && faceGuard == 0 && blocked.isEmpty ? .notApplied : .partial
    } catch {
      return journaled ? .partial : .notApplied
    }
  }

  static func marked() -> Bool {
    let views = try? Database(folder + "/views.db", write: false)
    let graph = try? Database(folder + "/graph.db", write: false)
    let keyvalue = try? Database(folder + "/keyvalue.db", write: false)
    let count = { (db: Database?, sql: String) in (try? db?.int(sql)) ?? 0 }
    return count(views, "SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name LIKE '\(guardName)%'") > 0
      || count(graph, "SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'removemacai_%'") > 0
      || count(keyvalue, "SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name = '\(keyvalueGuard)'") > 0
  }

  static func peopleLeft() throws -> Int {
    guard FileManager.default.fileExists(atPath: entities) else { return 0 }
    let db = try Database(entities, write: false)
    guard try db.int("SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name = 'Person'") == 1 else { return 0 }
    return try db.int("SELECT count(*) FROM Person")
  }

  // MARK: changing it

  static func apply() -> [String] {
    if access() == .missing {
      startService()
      guard appeared() else { return [String(localized: "macOS hasn't built a personal knowledge graph on this Mac.")] }
    }
    guard access() != .denied else { return [needsAccess] }
    do {
      let views = try Database(folder + "/views.db", write: true)
      try views.transaction {
        for (suffix, event) in [("insert", "INSERT"), ("update", "UPDATE OF enabledStatus")] {
          try views.run("""
            CREATE TRIGGER IF NOT EXISTS "\(guardName)_\(suffix)" AFTER \(event) ON viewState
            WHEN NEW.enabledStatus = 0 AND NEW.viewOrderedId IN (\(personal))
            BEGIN UPDATE viewState SET enabledStatus = 1 WHERE viewOrderedId = NEW.viewOrderedId; END
            """)
        }
        try views.run("UPDATE viewState SET enabledStatus = 1 WHERE viewOrderedId IN (\(personal))")
      }
      let graph = try Database(folder + "/graph.db", write: true)
      try graph.transaction {
        for table in try graph.dataTables() {
          try graph.run("CREATE TRIGGER IF NOT EXISTS \"removemacai_\(table)\" BEFORE INSERT ON \"\(table)\" BEGIN SELECT RAISE(IGNORE); END")
        }
      }
      let keyvalue = try Database(folder + "/keyvalue.db", write: true)
      try keyvalue.run("CREATE TRIGGER IF NOT EXISTS \"\(keyvalueGuard)\" BEFORE INSERT ON keyvalue WHEN NEW.\(faces) BEGIN SELECT RAISE(IGNORE); END")
      stopServices()
      try keyvalue.run("DELETE FROM keyvalue WHERE \(faces) OR domain = 'EntityToGraphIdResolver'; VACUUM")
      var problems: [String] = []
      for file in [folder + "/graph.db"] + artifacts() + [entities] where FileManager.default.fileExists(atPath: file) {
        do { try empty(file) } catch { problems.append("\(file): \(error)") }
      }
      startService()
      return problems
    } catch { return [String(describing: error)] }
  }

  /// Removes the emptied folder. macOS makes a new one and fills it from its
  /// own logs; switched back on in place, views only pick up what is new.
  static func revert() -> [String] {
    switch access() {
    case .missing: return []
    case .denied: return [needsAccess]
    case .ok: break
    }
    guard marked() else { return [] }
    do {
      stopServices()
      try FileManager.default.removeItem(atPath: folder)
      stopServices() // One that restarted in between still has the old files open.
      startService()
      _ = appeared()
      return []
    } catch { return [error.localizedDescription] }
  }

  static func appeared() -> Bool {
    for _ in 0..<40 where access() == .missing { Thread.sleep(forTimeInterval: 0.25) }
    return access() != .missing
  }

  static func artifacts() -> [String] {
    let root = folder + "/Artifacts"
    return (FileManager.default.enumerator(atPath: root)?.allObjects as? [String] ?? [])
      .filter { $0.hasSuffix(".db") && !$0.hasSuffix("sourceConfidence.db") }
      .map { root + "/" + $0 }.sorted()
  }

  static func empty(_ file: String) throws {
    let db = try Database(file, write: true)
    try db.knowAppleTokenizer()
    let indexes = try db.strings("SELECT name FROM sqlite_master WHERE sql LIKE 'CREATE VIRTUAL TABLE%USING fts5%content=%'")
    func rebuild() throws {
      for index in indexes { try db.run("INSERT INTO \"\(index)\"(\"\(index)\") VALUES ('rebuild')") }
    }
    try db.transaction {
      // Deleting fails as "malformed" when an index doesn't match its table,
      // and macOS's own tokenizer makes that likely.
      try rebuild()
      for table in try db.dataTables() { try db.run("DELETE FROM \"\(table)\"") }
      // The indexes keep the words of deleted rows until they are rebuilt.
      try rebuild()
    }
    try db.run("VACUUM")
    try db.run("PRAGMA wal_checkpoint(TRUNCATE)")
  }

  // MARK: SQLite

  final class Database {
    private var handle: OpaquePointer?
    /// SQLite compares this after the call returns, so it has to stay allocated.
    private static let apiType = strdup("fts5_api_ptr")

    init(_ path: String, write: Bool) throws {
      let flags = write ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY
      guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else { throw failure() }
      sqlite3_busy_timeout(handle, write ? 20_000 : 2_000)
    }
    deinit { sqlite3_close(handle) }

    private func failure() -> Failure { Failure(String(cString: sqlite3_errmsg(handle))) }

    func run(_ sql: String) throws {
      guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    func transaction(_ body: () throws -> Void) throws {
      try run("BEGIN IMMEDIATE")
      do { try body(); try run("COMMIT") } catch { try? run("ROLLBACK"); throw error }
    }

    func strings(_ sql: String) throws -> [String] {
      var statement: OpaquePointer?
      guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
      defer { sqlite3_finalize(statement) }
      var rows: [String] = []
      while true {
        switch sqlite3_step(statement) {
        case SQLITE_ROW: rows.append(sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? "")
        case SQLITE_DONE: return rows
        default: throw failure()
        }
      }
    }

    func int(_ sql: String) throws -> Int { Int(try strings(sql).first ?? "") ?? 0 }

    /// Some of Apple's indexes use a tokenizer only its own process has, and
    /// SQLite refuses to touch them without one. The indexes are emptied, so
    /// the standard tokenizer can stand in under that name.
    func knowAppleTokenizer() throws {
      var statement: OpaquePointer?
      guard sqlite3_prepare_v2(handle, "SELECT fts5(?1)", -1, &statement, nil) == SQLITE_OK else { throw failure() }
      defer { sqlite3_finalize(statement) }
      var api: UnsafeMutablePointer<fts5_api>?
      withUnsafeMutablePointer(to: &api) { pointer in
        _ = sqlite3_bind_pointer(statement, 1, pointer, Self.apiType, nil)
        _ = sqlite3_step(statement)
      }
      guard let api else { throw Failure("SQLite has no full-text search") }
      var data: UnsafeMutableRawPointer?
      var tokenizer = fts5_tokenizer()
      guard api.pointee.xFindTokenizer(api, "unicode61", &data, &tokenizer) == SQLITE_OK,
        api.pointee.xCreateTokenizer(api, "unicode61wrapper", data, &tokenizer, nil) == SQLITE_OK
      else { throw failure() }
    }

    /// Tables with personal rows. Full-text indexes follow the table they index.
    func dataTables() throws -> [String] {
      try strings("""
        SELECT name FROM pragma_table_list WHERE schema = 'main' AND type = 'table'
        AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
        """).filter { !bookkeeping.contains($0) && !publicTables.contains($0) }
    }
  }
}
