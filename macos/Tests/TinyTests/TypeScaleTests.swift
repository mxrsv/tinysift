import SwiftUI

/// The type tokens (task 05; LV-T2, LV-T3, A9): no text step draws
/// under 10 pt, a surface drawn at the older type values (`lookV2: false`) keeps every older size and weight, and the weight roles are
/// exactly the three weights.
@MainActor enum TypeScaleTests {
    static func run() throws {
        try noTextUnderTheFloorInLookV2()
        try todayKeepsEverySize()
        try threeWeightsByRole()
        try todayKeepsItsWeight()
        print("PASS: 4 type token checks (no text step under 10 pt, the older sizes kept at lookV2: false, three weights by role, the older weight kept there)")
    }

    private static func noTextUnderTheFloorInLookV2() throws {
        try check(TypeScale.floor == 10, "the floor is 10 pt (LV-T3)")
        for step in TypeScale.Step.allCases {
            try check(TypeScale.size(step, lookV2: true) >= TypeScale.floor, "\(step) draws at least 10 pt")
        }
        try check(TypeScale.size(.micro, lookV2: true) == 10, "the smallest text token draws 10 pt, not 9")
        let above = TypeScale.Step.allCases.filter { $0.rawValue * TypeScale.factor >= TypeScale.floor }
        try check(above.allSatisfy { TypeScale.size($0, lookV2: true) == TypeScale.size($0, lookV2: false) },
                  "a step already at or over 10 pt keeps its size")
    }

    private static func todayKeepsEverySize() throws {
        for step in TypeScale.Step.allCases {
            try check(TypeScale.size(step, lookV2: false) == step.rawValue * TypeScale.factor, "\(step) keeps its older size at lookV2: false")
            try check(TypeScale.size(step) == TypeScale.size(step, lookV2: true), "\(step) draws at the floor everywhere else")
        }
        try check(TypeScale.size(.micro, lookV2: false) == 9, "the older micro stays 9 pt")
    }

    private static func threeWeightsByRole() throws {
        try check(TypeScale.Weight.allCases.map(\.font) == [.semibold, .medium, .regular],
                  "titles and key figures Semibold, a value and a control's label Medium, the rest Regular (LV-T2)")
        try check(TypeScale.Weight.allCases.map(\.appKit) == [.semibold, .medium, .regular], "AppKit measures the same three weights")
    }

    private static func todayKeepsItsWeight() throws {
        let todays: [Font.Weight] = [.bold, .light, .semibold, .medium, .regular]
        for role in TypeScale.Weight.allCases {
            for today in todays {
                try check(TypeScale.weight(role, today: today, lookV2: false) == today, "the older \(today) stands at lookV2: false")
                try check(TypeScale.weight(role, today: today, lookV2: true) == role.font, "lookV2: true draws \(role)'s weight")
                try check(TypeScale.weight(role) == role.font, "every other site draws \(role)'s weight")
            }
            try check(TypeScale.weight(role, today: nil, lookV2: false) == role.font, "a site with no today draws its role either way")
        }
    }
}
