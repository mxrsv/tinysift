import Foundation

/// S7: the order the process list opens in. It opens from the CPU or the Memory tile, so `Highest use` is that tile's own figure.
enum ProcessOrder: String, CaseIterable, Sendable {
    case use, name

    static let title = "Sort the list by"

    var title: String {
        switch self {
        case .use: "Highest use"
        case .name: "Name"
        }
    }

    var sort: LookTableSort {
        switch self {
        case .use: .main
        case .name: LookTableSort(key: .name, ascending: true)
        }
    }
}
