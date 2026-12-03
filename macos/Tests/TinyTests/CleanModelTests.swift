import Foundation
import TinyEngine

/// Local AI models on Smart Clean (AM2–AM6; AC-M6, AC-M7).
@MainActor enum CleanModelTests {
    private typealias T = CleanTests
    private typealias N = CleanModelNames

    static func run() async throws {
        try namesFollowEachStore()
        try confirmationNamesTheModels()
        try await aModelRowCleansOnlyItselfThroughTheTrash()
        try await ollamaRowsCannotBeTicked()
        try await ollamaAloneIsToldUnderTheCards()
        try await theSelectedBoxSaysTheTrashToo()
        print("PASS: 6 AI model checks (row names per store, confirmation names the models, one LM Studio or Hugging Face row cleans only its ID through the Trash in both modes, Ollama never ticked, Ollama alone told under the cards, the pre-preview box says the Trash)")
    }

    private static let home = "/Users/alice"
    private static let qwen = "\(home)/.lmstudio/models/lmstudio-community/Qwen3-8B-GGUF"
    private static let bert = "\(home)/.cache/huggingface/hub/models--google--bert-base"
    private static let llama = "\(home)/.ollama/models/manifests/registry.ollama.ai/library/llama3/latest"

    private static func categories() -> [FfiCleanCategory] {
        [
            T.category(N.lmStudio, risk: .review, candidates: [T.candidate("lm-q", risk: .review, size: 5_000, path: qwen),
                                                               T.candidate("lm-g", risk: .review, size: 3_000, path: "\(home)/.lmstudio/models/google/gemma-3")],
                       comesBack: .redownload),
            T.category(N.huggingFace, risk: .review, candidates: [T.candidate("hf-b", risk: .review, size: 2_000, path: bert)], comesBack: .redownload),
            T.category(N.ollama, risk: .review, desktop: .reportOnly(reason: .notPerPathTrash),
                       candidates: [T.candidate("ol-l", risk: .review, size: 4_000, path: llama)], comesBack: .redownload),
        ]
    }

    private static func namesFollowEachStore() throws {
        try check(N.name(categoryID: N.huggingFace, path: bert) == "google/bert-base", "a Hugging Face repository reads org/name")
        try check(N.name(categoryID: N.huggingFace, path: "\(home)/.cache/huggingface/hub/datasets--squad") == "squad", "a dataset without an org")
        try check(N.name(categoryID: N.huggingFace, path: "\(home)/.cache/huggingface/hub") == nil, "the whole hub keeps its folder name")
        try check(N.name(categoryID: N.lmStudio, path: qwen) == "Qwen3-8B-GGUF", "an LM Studio model reads its folder")
        try check(N.name(categoryID: N.ollama, path: llama) == "llama3:latest", "an Ollama library model reads model:tag")
        try check(N.name(categoryID: N.ollama, path: "\(home)/.ollama/models/manifests/registry.ollama.ai/me/tuned/v2") == "me/tuned:v2",
                  "another namespace is shown")
        try check(N.name(categoryID: "user-caches", path: qwen) == nil, "any other category keeps its folder name")
        let twoTags = T.candidate("ol-2", path: llama, evidence: [.modelTags(names: ["llama3.2:3b", "llama3.2:latest"])])
        try check(N.name(categoryID: N.ollama, path: llama, tags: N.tags(twoTags)) == "llama3.2:3b, llama3.2:latest", "one model under two tags names both")
        let sections = CleanReviewPresentation.sections(categories(), home: home)
        let names = Set(sections.flatMap(\.blocks).flatMap(\.rows).map(\.name))
        try check(names == ["Qwen3-8B-GGUF", "gemma-3", "google/bert-base", "llama3:latest"], "the Review rows show the model names: \(names)")
    }

    private static func confirmationNamesTheModels() throws {
        try check(N.confirmationLine([("user-logs", "/x")]) == nil, "no model, no line")
        try check(N.confirmationLine([(N.lmStudio, qwen)]) == "Removes Qwen3-8B-GGUF. \(N.importedStays)", "one model")
        try check(N.confirmationLine([(N.lmStudio, qwen), (N.huggingFace, bert)]) == "Removes Qwen3-8B-GGUF and google/bert-base. \(N.importedStays)",
                  "two models, in name order")
        let five = (1...5).map { (categoryID: N.lmStudio, path: "\(home)/.lmstudio/models/p/m\($0)") }
        try check(N.confirmationLine(five) == "Removes m1, m2, m3 and 2 more. \(N.importedStays)", "the rest are counted")
    }

    /// AM4, AM5, AC-M7: nothing starts ticked; one ticked row, LM Studio's or Hugging Face's, asks for exactly its ID and goes to the
    /// Trash in both delete modes, and the confirmation names the model and never says apps make it again.
    private static func aModelRowCleansOnlyItselfThroughTheTrash() async throws {
        for (row, name) in [("lm-q", "Qwen3-8B-GGUF"), ("hf-b", "google/bert-base")] {
        for trashMode in [false, true] {
            let (clean, engine, _, cleanup) = T.make()
            defer { cleanup() }
            clean.setTrashesRebuilt(trashMode)
            await engine.useCategories(categories())
            await clean.scan()?.value
            try check(clean.selection.isEmpty, "AM4: a scan ticks no model")
            clean.toggle(candidate: row)
            await clean.requestPreview()?.value
            guard let preview = clean.preview else { throw CheckFailure(message: "preview") }
            let asked = await engine.previewRequests.last
            try check(asked == [row], "only the ticked row's ID is asked for: \(asked ?? [])")
            try check(preview.items.map(\.candidateId) == [row] && preview.items.allSatisfy { !$0.permanent },
                      "\(row) goes to the Trash (trash mode \(trashMode))")
            guard let copy = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
            try check(copy.message.contains("Removes \(name).") && copy.message.contains(N.importedStays)
                      && !copy.message.contains(CleanCopy.rebuildsAgain) && !copy.isDestructive, "the confirmation names the model: \(copy.message)")
        }
        }
    }

    /// AM6, AC-M6: an Ollama row is listed and never ticked, by a scan or a click.
    private static func ollamaRowsCannotBeTicked() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories())
        await clean.scan()?.value
        clean.toggle(candidate: "ol-l")
        try check(!clean.selection.contains("ol-l"), "a click never ticks an Ollama row")
        let panes = CleanReviewPanesModel(clean: clean, screen: .developer)
        try check(panes.note(for: N.ollama) == "Report only. \(N.ollamaListedOnly)", "the row says why: \(panes.note(for: N.ollama) ?? "nil")")
        try check(CleanCopy.reviewFacts(cardID: "models", categories: [], mode: .permanent, idleDays: 14).map(\.text).first == N.reviewTrash,
                  "the card's Review says models go to the Trash")
        try check(clean.categories.contains { $0.id == N.ollama && $0.candidates.map(\.id) == ["ol-l"] }, "the row is still listed")
    }

    /// AM6 with no model to clean: the AI Models card is not drawn, so the Ollama models are told under the cards with a command that
    /// only lists them; with a model to clean the card holds them and the line is not repeated.
    private static func ollamaAloneIsToldUnderTheCards() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(categories().filter { $0.id == N.ollama })
        await clean.scan()?.value
        let lines = SmartCleanManual.lines(clean: clean, xcode: .absent)
        try check(lines.map(\.id) == [N.ollama] && lines.first?.action == .copyCommand(N.ollamaList) && lines.first?.sentence == N.ollamaManual,
                  "Ollama alone is told under the cards: \(lines.map(\.id))")
        let (both, bothEngine, _, cleanupBoth) = T.make()
        defer { cleanupBoth() }
        await bothEngine.useCategories(categories())
        await both.scan()?.value
        try check(!SmartCleanManual.lines(clean: both, xcode: .absent).contains { $0.id == N.ollama }, "with a model to clean the card holds Ollama")
    }

    /// The box `Review Selected…` opens reads the selection before any preview: in Permanent mode a model still goes to the Trash, never
    /// "can't be put back", as the dialog says.
    private static func theSelectedBoxSaysTheTrashToo() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        clean.setTrashesRebuilt(false)
        await engine.useCategories(categories())
        await clean.scan()?.value
        clean.toggle(candidate: "lm-q")
        try check(!CleanState.isPermanent(clean.categories.first { $0.id == N.lmStudio }!, mode: .permanent), "a model is never permanent")
        let base = SmartCleanSelectedToClean.confirmationBase(removal: clean.ownClean(in: [N.lmStudio]), clean: clean)
        try check(!base.message.contains("can’t be put back") && base.message.contains("Removes"), "the box says the Trash: \(base.message)")
    }
}
