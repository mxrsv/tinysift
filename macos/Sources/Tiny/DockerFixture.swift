import Foundation
import TinyEngine

/// Made-up Docker objects for the scenes and checks.
final class DockerFixture: DockerEngine {
    private let down: Bool
    /// The runtime a stopped scan names, and the two answers no list has: nothing in Docker, and a scan that throws.
    private let runtime: FfiDockerRuntime
    private let empty: Bool
    private let fails: Bool
    /// A removal stops answering after this many objects, so a render can catch it mid-run.
    private let stallsAfter: Int?
    /// Objects a removal leaves, as Docker refusing them.
    private let refuses: [FfiDockerObject]

    /// Extra unused images, so the list outgrows its card.
    private let many: Int

    init(many: Int = 0, down: Bool = false, runtime: FfiDockerRuntime = .orbStack, empty: Bool = false, fails: Bool = false,
         stallsAfter: Int? = nil, refuses: [FfiDockerObject] = [.volume(name: "es-data")]) {
        self.many = many
        self.down = down
        self.runtime = runtime
        self.empty = empty
        self.fails = fails
        self.stallsAfter = stallsAfter
        self.refuses = refuses
    }

    func dockerScan() async throws -> FfiDockerScan {
        if fails { throw FfiError.Operation(detail: "The Docker engine did not answer.") }
        if down { return .notRunning(runtime: runtime, diskBytes: 21_000_000_000,
                                        others: [FfiDockerDisk(runtime: runtime == .orbStack ? .dockerDesktop : .orbStack, bytes: 14_000_000_000, running: false)]) }
        guard empty else { return .ready(report: Self.report(many: many)) }
        return .ready(report: FfiDockerReport(generation: 1, engine: "fixture", runtime: .orbStack, images: [], containers: [], volumes: [],
                                              cache: FfiDockerBuildCache(staleRecords: 0, staleBytes: 0, recentRecords: 0, recentBytes: 0), builders: [], allBuilders: true,
                                              imagesBytes: 0, containersBytes: 0, volumesBytes: 0, buildCacheBytes: 0, diskBytes: nil))
    }

    func dockerRemove(generation: UInt64, objects: [FfiDockerObject], token: CancellationToken,
                      listener: any DockerRemovalListener) async throws -> FfiDockerRemoval {
        var results: [FfiDockerResult] = []
        for (index, object) in objects.enumerated() {
            listener.onStarted(object: object)
            if index == stallsAfter { try await Task.sleep(for: .seconds(60)) }
            let outcome: FfiDockerOutcome = refuses.contains(object) ? .failed(reason: "volume is in use") : .removed
            listener.onFinished(object: object, outcome: outcome)
            results.append(FfiDockerResult(object: object, outcome: outcome))
        }
        return FfiDockerRemoval(results: results, freedBytes: 8_100_000_000, diskBeforeBytes: 64_000_000_000,
                                diskAfterBytes: 56_000_000_000)
    }

    static func image(_ id: String, _ tags: [String], _ bytes: UInt64, repository: String? = nil,
                      containers: [String] = [], taggedDays: UInt64? = 2) -> FfiDockerImage {
        FfiDockerImage(id: "sha256:" + id, tags: tags, repository: repository, uniqueBytes: bytes, sharedBytes: 0,
                       created: "8 months ago", taggedDays: taggedDays,
                       oldAndUnused: !tags.isEmpty && containers.isEmpty && (taggedDays ?? 0) >= 30, containers: containers)
    }

    static func container(_ id: String, running: Bool, volumes: [String] = []) -> FfiDockerContainer {
        FfiDockerContainer(id: id, name: id, image: "image", status: running ? "Up 2 days" : "Exited (0) 2 weeks ago",
                           stopped: !running, bytes: 180_000_000, project: "shop", volumes: volumes)
    }

    static func report(many: Int = 0) -> FfiDockerReport {
        let extra = (0..<many).map { image("m\($0)", ["ghcr.io/acme/service-\($0):dev"], 40_000_000) }
        let images = [
            image("web", ["ghcr.io/acme/storefront-web:dev"], 2_310_000_000, containers: ["storefront-web-1"]),
            image("api", ["ghcr.io/acme/storefront-api:dev"], 1_620_000_000, containers: ["storefront-api-1"]),
            image("dev", ["mcr.microsoft.com/devcontainers/typescript-node:20"], 2_900_000_000, taggedDays: 90),
            image("python", ["python:3.12"], 1_020_000_000, taggedDays: 62),
            image("old1", [], 3_400_000_000),
            image("old2", [], 2_100_000_000)
        ] + extra
        return FfiDockerReport(
            generation: 1, engine: "fixture", runtime: .orbStack, images: images,
            containers: [container("storefront-web-1", running: true), container("storefront-api-1", running: false, volumes: ["node_modules"])],
            volumes: [
                FfiDockerVolume(name: "shop_pgdata", bytes: 3_400_000_000, anonymous: false, containers: ["storefront-web-1"], role: .data),
                FfiDockerVolume(name: "es-data", bytes: 2_200_000_000, anonymous: false, containers: [], role: .data),
                FfiDockerVolume(name: "node_modules", bytes: 1_100_000_000, anonymous: false, containers: ["storefront-api-1"], role: .data),
                FfiDockerVolume(name: "buildx_buildkit_multi0_state", bytes: 3_900_000_000, anonymous: false, containers: [], role: .listedCache),
                FfiDockerVolume(name: "buildx_buildkit_old0_state", bytes: 4_100_000_000, anonymous: false, containers: [], role: .leftoverCache)
            ],
            cache: FfiDockerBuildCache(staleRecords: 412, staleBytes: 9_600_000_000, recentRecords: 38, recentBytes: 2_100_000_000),
            builders: [FfiDockerBuilder(name: "multi", cache: FfiDockerBuildCache(staleRecords: 51, staleBytes: 3_600_000_000, recentRecords: 4, recentBytes: 300_000_000))],
            allBuilders: true,
            imagesBytes: 17_150_000_000 + UInt64(many) * 40_000_000, containersBytes: 360_000_000, volumesBytes: 6_700_000_000, buildCacheBytes: 19_700_000_000,
            diskBytes: 64_000_000_000)
    }
}
