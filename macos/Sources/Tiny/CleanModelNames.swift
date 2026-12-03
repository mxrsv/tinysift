import Foundation
import TinyEngine

/// Local AI models on Smart Clean's AI Models card (AM2, AM3, AM5): the name a model row
/// shows instead of its folder, and the confirmation's line naming the models it removes. Pure: no disk reads.
enum CleanModelNames {
    static let huggingFace = "huggingface"
    static let lmStudio = "lmstudio-models"
    static let ollama = "ollama-models"

    /// The categories whose rows are models. A downloaded model comes back only by downloading it again, and an imported one not at
    /// all, so a confirmation holding one never opens with "Apps and tools make these again".
    static let categories: Set<String> = [huggingFace, lmStudio, ollama]

    /// At most this many names in the confirmation; the rest are counted.
    static let namedInConfirmation = 3

    /// "org/name" for a Hugging Face repository folder (`models--org--name`), the model folder for LM Studio, "model:tag" for an
    /// Ollama manifest (`…/<namespace>/<model>/<tag>`, the namespace shown unless it is `library`). Nil for any other row, and for a
    /// path not in its store's shape, which keeps its folder name.
    static func name(categoryID: String, path: String, tags: [String] = []) -> String? {
        // One Ollama model under several tags is one row naming them all (core's `ModelTags`).
        if categoryID == ollama, !tags.isEmpty { return tags.joined(separator: ", ") }
        let parts = path.split(separator: "/").map(String.init)
        guard let last = parts.last else { return nil }
        switch categoryID {
        case huggingFace:
            for prefix in ["models--", "datasets--", "spaces--"] where last.hasPrefix(prefix) {
                let repo = last.dropFirst(prefix.count).components(separatedBy: "--").filter { !$0.isEmpty }
                return repo.isEmpty ? nil : repo.joined(separator: "/")
            }
            return nil
        case lmStudio:
            return last
        case ollama:
            guard parts.count >= 3 else { return nil }
            let model = parts[parts.count - 2], namespace = parts[parts.count - 3]
            return (namespace == "library" ? "" : namespace + "/") + model + ":" + last
        default:
            return nil
        }
    }

    /// The names core gives a candidate standing for several tags of one model; empty for any other.
    static func tags(_ candidate: FfiCleanCandidate) -> [String] {
        for case .modelTags(let names) in candidate.evidence { return names }
        return []
    }

    /// "Removes Qwen3-8B-GGUF, org/bert and 2 more. A model you imported or built on this Mac does not download again." Nil when
    /// `models` (category ID and path of each item the Clean takes) holds no model.
    static func confirmationLine(_ models: [(categoryID: String, path: String)]) -> String? {
        let names = models.compactMap { categories.contains($0.categoryID) ? (name(categoryID: $0.categoryID, path: $0.path) ?? $0.path) : nil }
        guard !names.isEmpty else { return nil }
        let shown = Array(names.sorted().prefix(namedInConfirmation))
        let rest = names.count - shown.count
        let list: String
        switch (shown.count, rest) {
        case (1, _): list = shown[0]
        case (_, 0): list = shown.dropLast().joined(separator: ", ") + " and " + shown[shown.count - 1]
        default: list = shown.joined(separator: ", ") + " and \(rest) more"
        }
        return "Removes \(list). \(importedStays)"
    }

    static let importedStays = "A model you imported or built on this Mac does not download again."

    /// Why an Ollama row has no checkbox (AM6), in place of the generic report-only sentence.
    static let ollamaListedOnly = "Ollama removes its own models: run ollama rm with the model’s name in Terminal."

    /// Smart Clean's "can't remove these" line for Ollama when no other model is found, and the command it copies.
    static let ollamaManual = "Ollama removes its own models. Paste the command in Terminal to list them, remove one with ollama rm, then scan again."
    static let ollamaList = "ollama list"

    /// The report-only sentence for `categoryID` when it has its own; nil for every other category.
    static func reportOnly(categoryID: String) -> String? { categoryID == ollama ? ollamaListedOnly : nil }

    /// The AI Models card's Review facts: where a model goes, and which come back.
    static let reviewTrash = "Goes to the Trash in either delete mode."
    static let reviewComesBack = "A downloaded model downloads again when you ask for it; one you imported does not."
}
