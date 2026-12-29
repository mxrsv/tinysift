import TinyEngine

enum LookDuplicatesChips {
    static func mark(_ tick: DuplicatesTick) -> SmartCleanCard.Mark {
        switch tick {
        case .on: .on
        case .mixed: .mixed
        case .off: .off
        }
    }
}
