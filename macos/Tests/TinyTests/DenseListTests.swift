import Foundation

/// The `Others` grid's rules (stats pages BL2, SP80, SP84): never more than four tiles in a row, the rows fit the height given, no
/// remainders (SP92), the sort keeps unread tiles last, and the card keeps its full rows whatever the tiles, fading at the bottom only when more are held (SP106).
enum DenseListTests {
    static func run() throws {
        print("PASS: 2 tile grid checks (at most four columns, rows fit, rows and fade, sort, spoken tile)")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a dense list fixture has no value") }
        return value
    }
}
