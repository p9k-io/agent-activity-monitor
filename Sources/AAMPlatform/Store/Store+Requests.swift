import AAMCore
import Foundation

extension Store {
  public func add(_ request: CleanupRequest) throws {
    try locked { database in
      try database.run(
        "INSERT INTO requests VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
        .text(request.id), .date(request.createdAt),
        // A Harness without an identifier means that somebody asked inside its engine.
        .optional(request.requester?.harness ?? request.engine) { .text($0.rawValue) },
        .optional(request.requester) { .text($0.value) },
        .text(request.reason), .json(request.targets), .text(request.status.rawValue),
        .optional(request.decidedAt, Database.Value.date),
        .optional(request.outcome) { .json($0) })
    }
  }

  /// Records a decision: the status, when it was made and what the Cleanup did.
  public func update(_ request: CleanupRequest) throws {
    try locked { database in
      try database.run(
        "UPDATE requests SET status = ?, decided_at = ?, outcome = ? WHERE id = ?",
        .text(request.status.rawValue), .optional(request.decidedAt, Database.Value.date),
        .optional(request.outcome) { .json($0) }, .text(request.id))
    }
  }

  /// Cleanup requests, the oldest first. With a status, only those in it.
  public func requests(status: CleanupRequest.Status? = nil) throws -> [CleanupRequest] {
    try locked { database in
      try database.rows(
        """
        SELECT id, created_at, requester_harness, requester_id, reason, targets, status,
               decided_at, outcome
        FROM requests ORDER BY created_at, id
        """
      ) { row in
        let harness = row.optionalText(2).map(HarnessID.init)
        let requester = harness.flatMap { harness in
          row.optionalText(3).map { SessionID(harness: harness, value: $0) }
        }
        return CleanupRequest(
          id: row.text(0),
          createdAt: row.date(1),
          requester: requester,
          engine: requester == nil ? harness : nil,
          reason: row.text(4),
          targets: row.json(5, as: [ProcessRecord.Key].self) ?? [],
          status: CleanupRequest.Status(rawValue: row.text(6)) ?? .pending,
          decidedAt: row.optionalDate(7),
          outcome: row.json(8, as: CleanupRequest.Outcome.self))
      }
      .filter { status == nil || $0.status == status }
    }
  }
}
