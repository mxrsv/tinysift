import SwiftUI

extension View {
    /// Says this text may end in "…" when its place has no room for all of it: a name, a path or a list whose length the app does not
    /// choose. A scene render reads the "…" it drew back from the picture, and `scripts/test-native.sh` fails the scene for one outside
    /// a text marked here, unless the app's own copy ends in "…" (`scripts/check-scene-text.py`). Draws and measures nothing in the app.
    func mayCutOff() -> some View { modifier(MayCutOff()) }
}

private struct MayCutOff: ViewModifier {
    #if TINY_SNAPSHOTS
    @State private var probe = CutTextCensus.Probe()
    #endif

    func body(content: Content) -> some View {
        #if TINY_SNAPSHOTS
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { frame in
            probe.frame = frame
            CutTextCensus.saw(probe)
        })
        #else
        content
        #endif
    }
}

#if TINY_SNAPSHOTS
import AppKit
import Vision

/// Scene renders only: where the texts marked `mayCutOff()` sit, and every "…" the rendered pictures show. Text recognition reads the
/// pictures, because SwiftUI gives a view no way to ask whether its text was cut, and its own debug tree crashed on 194 of 512 scenes
/// (2026-12-12). One process reads every picture after the renders (`--read-scene-text`): eight renders that each started the
/// recognition at once hung setting up its model cache.
@MainActor enum CutTextCensus {
    /// One marked text's frame in the window.
    final class Probe {
        var frame = CGRect.zero
    }

    static private var probes: [Probe] = []
    static func saw(_ probe: Probe) {
        if !probes.contains(where: { $0 === probe }) { probes.append(probe) }
    }

    /// A render's own lines: each marked text's frame, then the picture's size in points (the frames' unit, from the top left).
    static func report(size: NSSize) {
        for frame in probes.map(\.frame) {
            print("May cut off: \(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width.rounded(.up))) \(Int(frame.height.rounded(.up)))")
        }
        print("Picture: \(Int(size.width)) \(Int(size.height)) pt; texts marked mayCutOff: \(probes.count)")
    }

    /// `--read-scene-text <folder>`: for each `<scene>.png` beside the `<scene>.scene.txt` its render printed, one `Ellipsis:` line per
    /// recognised line of text that holds "…", saying whether a marked text covers it, then the count `scripts/check-scene-text.py`
    /// requires for every scene.
    static func read(folder: URL) throws {
        let pictures = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for picture in pictures {
            let scene = picture.deletingPathExtension().lastPathComponent
            print("Scene: \(scene)")
            guard let output = try? String(contentsOf: folder.appendingPathComponent("\(scene).scene.txt"), encoding: .utf8),
                  let image = NSImage(contentsOf: picture)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            func numbers(_ line: Substring, after prefix: String) -> [CGFloat] {
                line.dropFirst(prefix.count).split(separator: " ").prefix(4).compactMap { Double($0) }.map { CGFloat($0) }
            }
            let lines = output.split(separator: "\n")
            guard let size = lines.first(where: { $0.hasPrefix("Picture: ") }).map({ numbers($0, after: "Picture: ") }), size.count >= 2 else { continue }
            let marked = lines.filter { $0.hasPrefix("May cut off: ") }.map { numbers($0, after: "May cut off: ") }.filter { $0.count == 4 }
                .map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]).insetBy(dx: -4, dy: -4) }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: image).perform([request])
            let read = request.results ?? []
            for line in read {
                guard let candidate = line.topCandidates(1).first, case let text = candidate.string,
                      text.contains("…") || text.contains("..") else { continue }
                // Vision's box is a fraction of the picture, from the bottom left; the window counts points from the top left.
                func points(_ part: CGRect) -> CGRect {
                    CGRect(x: part.minX * size[0], y: (1 - part.maxY) * size[1], width: part.width * size[0], height: part.height * size[1])
                }
                let box = points(line.boundingBox)
                // Texts side by side are read as one line, so its middle may stand on a neighbour of the marked text: the words that hold
                // each "…" are looked up too, and all of them must stand on a marked text.
                let cuts = text.ranges(of: /…|\.{2,}/).map { try? candidate.boundingBox(for: $0)?.boundingBox }
                let cutsMarked = !cuts.isEmpty && cuts.allSatisfy { cut in
                    guard let cut = cut.map(points) else { return false }
                    return marked.contains { $0.contains(CGPoint(x: cut.midX, y: cut.midY)) }
                }
                let isMarked = cutsMarked
                    || marked.contains { $0.contains(CGPoint(x: box.midX, y: box.midY)) || $0.contains(CGPoint(x: box.maxX - 4, y: box.midY)) }
                print("Ellipsis: \(isMarked ? "marked" : "unmarked") [\(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))x\(Int(box.height))] \(text)")
            }
            print("Text lines read: \(read.count)")
        }
    }
}
#endif
