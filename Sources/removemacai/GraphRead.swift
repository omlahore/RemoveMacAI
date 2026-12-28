import Foundation

extension GraphInfo {
  static func read(journaled: Bool, access: () -> KnowledgeGraph.Access = KnowledgeGraph.access) -> GraphInfo {
    switch access() {
    case .missing: return .init(status: .missing)
    case .denied: return .init(status: .denied)
    case .ok: break
    }
    var scan = KnowledgeGraph.Scan()
    var unknown: Set<String> = []
    do {
      // Opening each database read-only distinguishes a failed read from a verified zero.
      let people = try KnowledgeGraph.Database(KnowledgeGraph.entities, write: false)
      scan.people = try people.int("SELECT count(*) FROM Person")
    } catch { unknown.insert("people") }
    do {
      let db = try KnowledgeGraph.Database(KnowledgeGraph.folder + "/Artifacts/siri/remembers/view.db", write: false)
      try db.run("BEGIN")
      defer { try? db.run("ROLLBACK") }
      scan.interactions = try db.int("SELECT count(*) FROM interactions")
      do {
        let rows = try db.strings("SELECT bundleId || char(9) || count(*) FROM interactions WHERE bundleId IS NOT NULL AND bundleId != '' GROUP BY bundleId ORDER BY count(*) DESC LIMIT 3")
        scan.apps = rows.compactMap { row in
          let parts = row.split(separator: "\t")
          guard parts.count == 2, let count = Int(parts[1]) else { return nil }
          return (KnowledgeGraph.appName(String(parts[0])), count)
        }
      } catch { unknown.insert("sources") }
    } catch { unknown.insert("conversations") }
    do {
      let graph = try KnowledgeGraph.Database(KnowledgeGraph.folder + "/graph.db", write: false)
      try graph.run("BEGIN")
      defer { try? graph.run("ROLLBACK") }
      scan.facts = try graph.int("SELECT count(*) FROM stable_graph") + graph.int("SELECT count(*) FROM event_graph")
    } catch { unknown.insert("facts") }
    if unknown.isSuperset(of: ["people", "conversations", "facts"]) { return .init(status: .failed) }
    let state = KnowledgeGraph.state(journaled: journaled)
    let status: Status = !unknown.isEmpty || state == .partial ? .partial
      : scan.isEmpty ? (state == .applied ? .stopped : .empty) : .counted
    return .init(status: status, scan: scan, unknown: unknown)
  }
}
