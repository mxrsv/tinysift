#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The Browsers page's two blocks look v2 lacked (task 08, look v2 BM4; mock
/// `avatar`, `runGate`): the profile avatar at a list row's size and a detail
/// head's, with a picture or the letter fallback, with and without the browser's badge, on long and odd names; and the quit line with a
/// short and a long browser name, at the page's width and at the detail column's least. Hand-made data; no page uses them yet. A
/// render, not the running app.
struct LookV2AvatarSpecimen: View {
    var body: some View {
        LookV2SpecimenLabel(text: "Profile avatar, row size (18 pt): picture, letter on the profile's colour, no colour (idle), odd names")
        HStack(alignment: .top, spacing: LookFrame.gap) {
            VStack(alignment: .leading, spacing: 0) {
                band
                ForEach(LookV2Profiles.rows) { profile in row(profile) }
            }
            .padding(Theme.Space.card)
            .frame(width: LookV2Profiles.listWidth)
            .lookCard()
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                LookV2SpecimenLabel(text: "Header size (36 pt): badge on, badge off, no picture, no colour")
                HStack(spacing: Theme.Space.s6) {
                    ForEach(LookV2Profiles.heads) { profile in
                        VStack(spacing: Theme.Space.s2) {
                            avatar(profile, size: .header)
                            LookV2SpecimenLabel(text: profile.caption)
                        }
                    }
                }
                LookV2SpecimenLabel(text: "In a detail head on the page, and in a compact detail card (badge ringed by the card)")
                LookDetailHeader(name: LookV2Profiles.heads[0].name, icon: { avatar(LookV2Profiles.heads[0], size: .header) }) {
                    Text(verbatim: "Google Chrome").font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
                }
                .environment(\.lookDetailCompact, true)
                LookDetailCard(compact: true) {
                    LookDetailHeader(name: LookV2Profiles.longName, icon: { avatar(LookV2Profiles.heads[1], size: .header, ring: .card) }) {
                        Text(verbatim: "Safari").font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
                    }
                } actions: { EmptyView() }
                .frame(width: LookDetailCard<EmptyView, EmptyView>.minimumWidth)
            }
        }
    }

    /// The browser's band over its profiles, so the row avatar can be checked against the logo above it.
    private var band: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(nsImage: LookV2Profiles.chrome).resizable().frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo)
            Text(verbatim: "Google Chrome").font(.scaled(.base, .title))
            Spacer(minLength: 0)
        }
        .frame(height: Theme.LookSize.tableRow)
    }

    private func row(_ profile: LookV2Profiles.Profile) -> some View {
        HStack(spacing: Theme.Space.s3) {
            avatar(profile, size: .row)
            VStack(alignment: .leading, spacing: 0) {
                if !profile.name.isEmpty { Text(verbatim: profile.name).font(.scaled(.base)).lineLimit(1).truncationMode(.tail) }
                Text(verbatim: profile.caption).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: "2.6 GB").font(.scaled(.base, .value)).numerals().fixedSize()
        }
        .frame(height: Theme.LookSize.stackedRow)
    }

    private func avatar(_ profile: LookV2Profiles.Profile, size: LookProfileAvatar.Size, ring: LookSurfaceRole = .panel) -> some View {
        LookProfileAvatar(name: profile.name, picture: profile.picture, tone: profile.tone, badge: profile.badge, size: size, ring: ring)
    }
}

struct LookV2QuitLineSpecimen: View {
    var body: some View {
        LookV2SpecimenLabel(text: "Quit line: a short name and a long one, at a detail column's width")
        LookQuitLine(browser: "Chrome")
        LookQuitLine(browser: "Microsoft Edge")
        LookV2SpecimenLabel(text: "At the detail card's least width (250 pt): the line wraps, nothing is cut")
        HStack(alignment: .top, spacing: LookFrame.gap) {
            LookQuitLine(browser: "Microsoft Edge").frame(width: LookDetailCard<EmptyView, EmptyView>.minimumWidth)
            LookQuitLine(browser: "Brave Browser Nightly").frame(width: LookDetailCard<EmptyView, EmptyView>.minimumWidth)
        }
    }
}

/// The specimens' profiles. Account pictures are macOS's own user pictures; the badges are the installed browsers' icons, or the
/// system's generic app icon where one is missing.
@MainActor enum LookV2Profiles {
    struct Profile: Identifiable {
        let id: Int
        let name: String
        let caption: String
        var picture: NSImage?
        var tone: Color?
        var badge: NSImage?
    }

    static let listWidth: CGFloat = 300
    static let longName = "Work profile for the client engagement that never ends"
    static let chrome = NSWorkspace.shared.icon(forFile: "/Applications/Google Chrome.app")
    static let safari = NSWorkspace.shared.icon(forFile: "/Applications/Safari.app")
    static let eagle = NSImage(contentsOfFile: "/Library/User Pictures/Animals/Eagle.heic")
    static let dahlia = NSImage(contentsOfFile: "/Library/User Pictures/Flowers/Dahlia.heic")

    static let rows: [Profile] = [
        Profile(id: 0, name: "alex", caption: "Picture", picture: eagle),
        Profile(id: 1, name: "personal", caption: "Letter on the profile's colour", tone: Theme.Look.parts[1]),
        Profile(id: 2, name: "Sam", caption: "Letter, no colour: idle"),
        Profile(id: 3, name: longName, caption: "Long name truncates", tone: Theme.Look.parts[3]),
        Profile(id: 4, name: "ßtraße", caption: "One letter where upper-casing makes two", tone: Theme.Look.parts[2]),
        Profile(id: 5, name: "東京", caption: "Non-Latin", tone: Theme.Look.parts[4]),
        Profile(id: 6, name: "🦊 Fox", caption: "No letter: a person", tone: Theme.Look.parts[0]),
        Profile(id: 7, name: "", caption: "Empty name: a person"),
    ]

    static let heads: [Profile] = [
        Profile(id: 0, name: "alex", caption: "Picture, badge", picture: eagle, badge: chrome),
        Profile(id: 1, name: "Work", caption: "Letter, badge", tone: Theme.Look.parts[1], badge: safari),
        Profile(id: 2, name: "Personal", caption: "Picture, no badge", picture: dahlia),
        Profile(id: 3, name: "guest", caption: "Idle, badge", badge: chrome),
    ]
}
#endif
