import Foundation

/// The CLEAN row mark's one rule (SR1, SD28, AC-S1); the AppState feed is checked in
/// `ParallelScansTests.everyJobIsOnItsRow`.
enum SidebarJobsTests {
    static func run() throws {
        let done = SidebarOutcome.result("a", "up to 1.6 GB")
        let failed = SidebarOutcome.failure("b")
        try check(SidebarMark.make(jobs: [], outcome: nil, seen: false) == nil, "idle, nothing to say: no mark (SD22)")
        try check(SidebarMark.make(jobs: [], outcome: done, seen: true) == nil, "a result already seen: no mark")
        try check(SidebarMark.make(jobs: [], outcome: done, seen: false) == .result("up to 1.6 GB"), "an unseen result in words (SD17)")
        try check(SidebarMark.make(jobs: [], outcome: .result("c", nil), seen: false) == nil, "a result with nothing to say: no mark")
        try check(SidebarMark.make(jobs: [.reading], outcome: failed, seen: false) == .failed,
                  "an unseen failure outranks a running job (SD19)")
        try check(SidebarMark.make(jobs: [.reading], outcome: done, seen: false) == .running(count: 1),
                  "a running job outranks an unseen result, and shows no progress (SD28)")
        try check(SidebarMark.make(jobs: [.writing], outcome: nil, seen: true) == .running(count: 1),
                  "a write is the same spinner as a read (SD28)")
        try check(SidebarMark.make(jobs: [.reading, .reading], outcome: nil, seen: true) == .running(count: 2),
                  "two jobs on one row count 2 (SD23)")
        try check(SidebarMark.running(count: 1).spoken == "Running" && SidebarMark.running(count: 2).spoken == "Running, 2 jobs"
                  && SidebarMark.failed.spoken == "Couldn't finish", "VoiceOver reads what the mark shows")
        print("PASS: 9 sidebar status checks (idle, seen and unseen results, failure first, one spinner for reads and writes, two jobs, spoken)")
    }
}
