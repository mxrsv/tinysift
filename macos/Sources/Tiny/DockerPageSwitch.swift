import Foundation

/// The Docker page's switch (spec tiny-cli 2026-12-04-docker-page): on in development and canary builds only (`TINY_SNAPSHOTS`, `TINY_UNRELEASED`) until the
/// maintainer turns it on for release. Checks set `override`.
enum DockerPageSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? built }

    private static var built: Bool {
        #if TINY_SNAPSHOTS || TINY_UNRELEASED
        true
        #else
        false
        #endif
    }
}
