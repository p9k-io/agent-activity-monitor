#if DEBUG
  import AAMCore

  /// Which Session and which Project the CPU time in History belongs to.
  nonisolated extension DemoData {
    /// - Parameter used: The CPU time of each program, in seconds. Every Session has a part of what
    ///   the programs used that ran for it.
    static func usage(of used: [String: Double]) -> UsageReport {
      guard used.values.contains(where: { $0 > 0 }) else {
        return UsageReport(totals: [], peaks: [], titles: [:])
      }
      func total(
        _ folder: String, _ session: SessionID?, _ kind: ProcessKind, _ parts: [String: Double]
      ) -> UsageTotal {
        let seconds = parts.reduce(0) { $0 + (used[$1.key] ?? 0) * $1.value }
        return UsageTotal(
          project: project(folder), session: session, kind: kind, cpuSeconds: seconds)
      }
      let totals = [
        total(storefront, checkout, .testRunner, ["vitest": 0.72]),
        total(storefront, checkout, .harness, ["Claude Code": 0.6]),
        total(storefront, checkout, .devServer, ["vite": 0.6, "esbuild": 0.8]),
        total(storefront, checkout, .mcpServer, ["MCP server": 0.3]),
        total(storefront, searchIndex, .testRunner, ["vitest": 0.16]),
        total(storefront, searchIndex, .harness, ["OpenCode": 0.3]),
        total(storefront, searchIndex, .languageServer, ["tsserver": 1]),
        total(storefront, searchIndex, .devServer, ["vite": 0.2]),
        total(storefront, flaky, .testRunner, ["vitest": 0.12]),
        total(storefront, flaky, .harness, ["Codex": 1]),
        total(storefront, nil, .browserContent, ["Headless Chrome": 1]),
        total(api, limiter, .harness, ["Claude Code": 0.35]),
        total(api, limiter, .mcpServer, ["MCP server": 0.4]),
        total(api, invoiceExport, .harness, ["OpenCode": 0.2]),
        total(api, invoiceExport, .devServer, ["vite": 0.1]),
        total(api, nil, .devServer, ["Next.js": 0.6]),
        total(churn, churnReport, .other, ["Python": 0.35]),
        total(churn, churnReport, .harness, ["OpenCode": 0.25]),
        total(churn, nil, .other, ["Python": 0.65, "Jupyter": 1]),
        total(churn, nil, .devServer, ["Next.js": 0.4]),
        total(docs, releaseNotes, .harness, ["OpenCode": 0.15]),
      ]
      func peak(_ folder: String, _ session: SessionID?, megabytes: UInt64) -> UsagePeak {
        // About as much more is resident as in the processes of `DemoData`.
        let held = megabytes * 1_048_576
        return UsagePeak(
          project: project(folder), session: session, residentBytes: held + held / 8,
          memoryBytes: held)
      }
      let peaks = [
        peak(storefront, checkout, megabytes: 1900),
        peak(storefront, searchIndex, megabytes: 1120),
        peak(storefront, flaky, megabytes: 620), peak(storefront, nil, megabytes: 760),
        peak(api, limiter, megabytes: 540), peak(api, invoiceExport, megabytes: 640),
        peak(api, nil, megabytes: 880), peak(churn, churnReport, megabytes: 760),
        peak(churn, nil, megabytes: 3710), peak(docs, releaseNotes, megabytes: 190),
      ]
      let all = sessions.sessions + openCode.sessions
      return UsageReport(
        totals: totals, peaks: peaks,
        titles: Dictionary(
          all.compactMap { one in one.title.map { (one.id, $0) } },
          uniquingKeysWith: { first, _ in first }))
    }
  }
#endif
