#if TINY_SNAPSHOTS
import Foundation
import ServiceManagement
import TinyEngine

/// The Login Items sheet's scenes' data (`BoardLoginItemsSnapshot`): the page mock's 24 items (`TYPICAL`, names kept) and its worst
/// case of 80 (`WORST`), as core's records. Nothing is read from this Mac and nothing is switched: `DisplayLoginItemsEngine` answers every call. An app this Mac has
/// installed at the listed path draws its own icon; the others draw the missing-app glyph.
enum LoginItemsFixture {
    enum Owner {
        case app(String, String)
        case gone(String, String)
        case unknown

        var record: FfiLoginItemOwner {
            switch self {
            case .app(let name, let id): FfiLoginItemOwner(state: .installed, name: name, bundleId: id, appPath: "/Applications/\(name).app")
            case .gone(let name, let id): FfiLoginItemOwner(state: .gone, name: name, bundleId: id, appPath: nil)
            case .unknown: FfiLoginItemOwner(state: .unknown, name: nil, bundleId: nil, appPath: nil)
            }
        }
    }

    /// An app that opens at login, read from the Open at Login list (`switchable`) or an app's own item (`systemSettings`).
    static func app(_ name: String, running: Bool, on: Bool = true, own: Bool = false, tinysift: Bool = false) -> FfiLoginItem {
        let path = own ? nil : "/Applications/\(name).app"
        return FfiLoginItem(id: "login:/Applications/\(name).app", kind: .openAtLogin, location: own ? .launchdOverride : .loginItemsList,
                            domain: .session, name: name, label: nil, plistPath: nil, program: nil, appPath: path,
                            owner: Owner.app(name, "fixture.\(name)").record, start: .atLogin, keepAlive: false, enabled: on, loaded: on,
                            pid: running ? 4_200 : nil, control: own ? .systemSettings : .switchable, unreadable: nil, notAppleSigned: false,
                            signatureChecked: true, runsAppExecutable: false, turnedOffByTinysift: !on, turnedBackOn: false, isTinysift: tinysift, removable: false)
    }

    /// A background item: an agent (switchable), a daemon (`admin`) or an app's registered item (`systemSettings`).
    static func helper(_ id: String, _ name: String, label: String, owner: Owner, start: FfiLoginItemStart, running: Bool,
                       control: FfiLoginItemControl = .switchable, on: Bool = true, program: String? = nil, removable: Bool = false) -> FfiLoginItem {
        let daemon = control == .admin
        let folder = daemon ? "/Library/LaunchDaemons" : "/Users/fixture/Library/LaunchAgents"
        return FfiLoginItem(id: "\(daemon ? "system" : "gui"):\(folder)/\(id).plist", kind: daemon ? .launchDaemon : .launchAgent,
                            location: daemon ? .launchDaemons : .userLaunchAgents, domain: daemon ? .system : .gui, name: name,
                            label: program == nil ? label : nil, plistPath: "\(folder)/\(id).plist", program: program, appPath: nil,
                            owner: owner.record, start: start, keepAlive: start == .alwaysOn, enabled: on, loaded: on, pid: running ? 4_300 : nil,
                            control: control, unreadable: nil, notAppleSigned: false, signatureChecked: true, runsAppExecutable: false,
                            turnedOffByTinysift: false, turnedBackOn: false, isTinysift: false,
                            removable: removable)
    }

    private static let chrome = Owner.app("Google Chrome", "com.google.Chrome")
    private static let ghub = Owner.app("Logitech G HUB", "com.logi.ghub")
    private static let logi = Owner.app("Logi Options+", "com.logi.optionsplus")
    private static let logitune = Owner.gone("LogiTune", "com.logitech.logitune")
    private static let docker = Owner.gone("Docker", "com.docker.docker")

    /// The mock's `TYPICAL`: 6 apps that open at login, 18 background items; one of them already off when read.
    static let typical: [FfiLoginItem] = [
        app("BetterDisplay", running: true), app("GoNhanh", running: true), app("Shottr", running: true), app("Tinycast", running: true),
        app("Zen", running: false), app("Raycast", running: true, own: true),
        helper("com.lwouis.alt-tab-macos", "AltTab", label: "com.lwouis.alt-tab-macos", owner: .app("AltTab", "com.lwouis.alt-tab-macos"),
               start: .atLogin, running: true),
        helper("com.google.keystone.agent", "Google Updater", label: "com.google.keystone.agent", owner: chrome, start: .scheduled, running: false),
        helper("com.google.keystone.xpcservice", "Google Updater service", label: "com.google.keystone.xpcservice", owner: chrome,
               start: .onDemand, running: false),
        helper("com.google.keystone.daemon", "Google Updater for all users", label: "com.google.keystone.daemon", owner: chrome,
               start: .onDemand, running: false, control: .admin),
        helper("com.google.GoogleUpdater.wake.system", "Google Updater wake", label: "com.google.GoogleUpdater.wake.system", owner: chrome,
               start: .scheduled, running: false, control: .admin),
        helper("com.logi.ghub", "lghub_agent", label: "com.logi.ghub", owner: ghub, start: .atLogin, running: true),
        helper("com.logi.ghub.updater", "lghub_updater", label: "com.logi.ghub.updater", owner: ghub, start: .alwaysOn, running: true,
               control: .admin),
        helper("com.logi.optionsplus", "logioptionsplus_agent", label: "com.logi.optionsplus", owner: logi, start: .atLogin, running: true),
        helper("com.logi.optionsplus.updater", "logioptionsplus_updater", label: "com.logi.optionsplus.updater", owner: logi,
               start: .alwaysOn, running: true, control: .admin),
        helper("com.cloudflare.1dot1dot1dot1.macos.warp.daemon", "CloudflareWARP", label: "com.cloudflare.1dot1dot1dot1.macos.warp.daemon",
               owner: .app("Cloudflare WARP", "com.cloudflare.1dot1dot1dot1.macos"), start: .alwaysOn, running: true, control: .systemSettings),
        helper("com.apphousekitchen.aldente-pro-setapp.helper", "AlDente helper", label: "com.apphousekitchen.aldente-pro-setapp.helper",
               owner: .app("AlDente Pro", "com.apphousekitchen.aldente-pro-setapp"), start: .alwaysOn, running: true, control: .admin),
        helper("com.logitech.logitune.agent", "LogiTuneAgent", label: "com.logitech.logitune.agent", owner: logitune, start: .atLogin, running: false),
        helper("com.logitech.logitune.updater", "LogiTune updater", label: "com.logitech.logitune.updater", owner: logitune, start: .alwaysOn,
               running: false, control: .admin),
        helper("com.docker.socket", "com.docker.socket", label: "", owner: docker, start: .onDemand, running: false, control: .admin,
               program: "/Library/PrivilegedHelperTools/com.docker.socket"),
        helper("com.docker.vmnetd", "com.docker.vmnetd", label: "", owner: docker, start: .alwaysOn, running: true, control: .admin,
               program: "/Library/PrivilegedHelperTools/com.docker.vmnetd"),
        helper("com.proxyman.NSProxy.HelperTool", "Proxyman helper", label: "com.proxyman.NSProxy.HelperTool",
               owner: .gone("Proxyman", "com.proxyman.NSProxy"), start: .onDemand, running: false, control: .admin),
        helper("ccblocks", "ccblocks", label: "", owner: .unknown, start: .scheduled, running: false,
               program: "/opt/homebrew/opt/ccblocks/libexec/ccblocks-daemon.sh"),
        // Already off when read (`launchctl print-disabled` lists it disabled): drawn off; its switch turns it on.
        helper("tool-scout", "tool-scout", label: "", owner: .unknown, start: .scheduled, running: false, on: false, program: "~/bin/tool-scout.sh"),
    ]

    /// `typical` with three startup files removed apps left, beside LogiTune's agent, whose program is still there.
    static let leftBehind: [FfiLoginItem] = typical + [
        helper("com.acme.paint.helper", "com.acme.paint.helper", label: "", owner: .gone("Paint Box", "com.acme.paint"), start: .atLogin,
               running: false, removable: true),
        helper("com.acme.sketchbook.sync", "com.acme.sketchbook.sync", label: "", owner: .gone("Sketchbook", "com.acme.sketchbook"), start: .alwaysOn,
               running: false, removable: true),
        helper("com.acme.vpn.agent", "com.acme.vpn.agent", label: "", owner: .gone("Old VPN", "com.acme.vpn"), start: .atLogin, running: false,
               removable: true),
    ]

    /// The mock's `WORST`: 80 items, long names and labels, many owners, several gone or unknown.
    static let worst: [FfiLoginItem] = {
        let longName = "Enterprise Endpoint Protection Real-Time Scanner Network Extension Helper"
        let longLabel = "com.example-enterprise.endpoint-protection.realtime-scanner.network-extension.helper.launcher.v2"
        var items = typical
        let apps = ["Claude", "Visual Studio Code", "OBS", "Wispr Flow", "TextSniper"]
        items += apps.enumerated().map { index, name in app(name, running: index % 2 == 0) }
        // A name and a path too long for any window: both cut, whole in the tooltip.
        items.append(app("\(longName) for Managed Macs", running: true))
        let owners: [Owner] = [.gone(longName, "com.example-enterprise.endpoint"), .unknown, chrome, ghub, docker, logi,
                               .app("Cloudflare WARP", "com.cloudflare.1dot1dot1dot1.macos")]
        let starts: [FfiLoginItemStart] = [.atLogin, .alwaysOn, .scheduled, .onDemand]
        var index = 0
        // 79 here: the worst scene adds TinySift's own item, the 80th.
        while items.count < 79 {
            let control: FfiLoginItemControl = index % 3 == 0 ? .admin : index % 5 == 0 ? .systemSettings : .switchable
            let name = index % 4 == 0 ? "\(longName) \(index)" : "helper-\(index < 10 ? "0" : "")\(index)"
            let label = index % 4 == 1 ? "\(longLabel).\(index)" : "com.example.helper.\(index)"
            items.append(helper("w-\(index)", name, label: label, owner: owners[index % owners.count], start: starts[index % starts.count],
                                running: index % 3 != 1, control: control))
            index += 1
        }
        return items
    }()

    /// TinySift's own Open at login setting, on, for the worst case (Swift adds that row; core cannot see it).
    struct OwnItem: LoginItem {
        let status = SMAppService.Status.enabled
        func register() throws {}
        func unregister() throws {}
    }
}

/// Answers the sheet's calls from `LoginItemsFixture`. `stallsRead` holds the first read (`Reading…`); `failsRead` throws it;
/// `stallsChange` holds a switch press (the result line's spinner). A turned-off item reads back off and stopped, or off for an app that
/// opens at login.
final class DisplayLoginItemsEngine: LoginItemsEngine, @unchecked Sendable {
    let items: [FfiLoginItem]
    var stallsRead = false
    var failsRead = false
    var stallsChange = false

    init(items: [FfiLoginItem], stallsRead: Bool = false, failsRead: Bool = false, stallsChange: Bool = false) {
        self.items = items
        self.stallsRead = stallsRead
        self.failsRead = failsRead
        self.stallsChange = stallsChange
    }

    func loginItems(startupFiles: Bool) async throws -> FfiLoginItemsReport {
        if stallsRead { try await Task.sleep(for: .seconds(3_600)) }
        if failsRead { throw FfiError.Busy }
        return FfiLoginItemsReport(items: items, openAtLoginAvailable: true, warnings: [], deferred: [])
    }

    func loginItemSignatures(background: Bool) async -> [FfiLoginItemCheck] { [] }

    func loginItemTurnOff(_ id: String) async throws -> FfiLoginItemChange {
        if stallsChange { try await Task.sleep(for: .seconds(3_600)) }
        let item = items.first { $0.id == id }
        let outcome: FfiLoginItemOutcome = item?.kind == .openAtLogin || item?.pid == nil ? .off : .offAndStopped
        return FfiLoginItemChange(id: id, outcome: outcome, succeeded: true, enabled: false, loaded: false,
                                  pid: item?.kind == .openAtLogin ? item?.pid : nil, refusal: nil, detail: nil, recordError: nil)
    }

    func loginItemsStartupPreview(_ ids: [String]) async throws -> FfiStartupFilesPreview { throw FfiError.Busy }

    func loginItemsMoveStartupFiles(_ previewId: String) async throws -> FfiStartupFilesReport { throw FfiError.Busy }

    func loginItemTurnOn(_ id: String) async throws -> FfiLoginItemChange {
        FfiLoginItemChange(id: id, outcome: .on, succeeded: true, enabled: true, loaded: true, pid: nil, refusal: nil, detail: nil,
                           recordError: nil)
    }
}
#endif
