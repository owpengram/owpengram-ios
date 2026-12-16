import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import AlertUI

// OwpenGram: the server picker shown before phone entry (first account and "Add Account"),
// the iOS counterpart of desktop `intro/intro_server_select.cpp` and Android `ServerSelectFragment`.

enum OwpengramPingState: Equatable {
    case pending
    case online(Int)
    case offline
}

let owpengramOnlineColor = UIColor(rgb: 0x34C759)

/// What the picker shows under a server's name: its address only (the description is on the server's details).
func owpengramServerAddress(_ server: OwpengramServer) -> String {
    return "\(server.host):\(server.port)"
}

private final class OwpengramServerSelectArguments {
    let open: (OwpengramServer) -> Void
    let join: (OwpengramServer) -> Void
    let addServer: () -> Void

    init(open: @escaping (OwpengramServer) -> Void, join: @escaping (OwpengramServer) -> Void, addServer: @escaping () -> Void) {
        self.open = open
        self.join = join
        self.addServer = addServer
    }
}

// Every server is a card of its own (a section each), as on Android; Add Server and the note follow.
private let owpengramServerSelectAddSection: ItemListSectionId = 100000

private enum OwpengramServerSelectEntry: ItemListNodeEntry {
    case header(String)
    case server(Int32, OwpengramServer, UIImage?, OwpengramPingState?, String)
    case add(String)
    case info(String)

    var section: ItemListSectionId {
        switch self {
        case .header:
            return 0
        case let .server(index, _, _, _, _):
            return index
        case .add, .info:
            return owpengramServerSelectAddSection
        }
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case let .server(index, _, _, _, _):
            return 1 + index
        case .add:
            return 10000
        case .info:
            return 10001
        }
    }

    static func ==(lhs: OwpengramServerSelectEntry, rhs: OwpengramServerSelectEntry) -> Bool {
        switch lhs {
        case let .header(text):
            if case .header(text) = rhs {
                return true
            }
            return false
        case let .server(index, server, icon, ping, detail):
            if case let .server(rhsIndex, rhsServer, rhsIcon, rhsPing, rhsDetail) = rhs, index == rhsIndex, server == rhsServer, icon === rhsIcon, ping == rhsPing, detail == rhsDetail {
                return true
            }
            return false
        case let .add(text):
            if case .add(text) = rhs {
                return true
            }
            return false
        case let .info(text):
            if case .info(text) = rhs {
                return true
            }
            return false
        }
    }

    static func <(lhs: OwpengramServerSelectEntry, rhs: OwpengramServerSelectEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! OwpengramServerSelectArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .server(_, server, icon, ping, detail):
            return OwpengramServerItem(presentationData: presentationData, icon: icon, title: server.name, address: detail, ping: ping, joinTitle: "Join", sectionId: self.section, open: {
                arguments.open(server)
            }, join: {
                arguments.join(server)
            })
        case let .add(text):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.addServer()
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func owpengramServerSelectEntries(servers: [OwpengramServer], rootPath: String, pings: [String: OwpengramPingState]) -> [OwpengramServerSelectEntry] {
    var entries: [OwpengramServerSelectEntry] = []
    entries.append(.header("SERVERS"))
    for (index, server) in servers.enumerated() {
        entries.append(.server(Int32(index), server, OwpengramServerIcons.icon(server: server, rootPath: rootPath, side: OwpengramServerItemNode.iconSide), pings[server.id], owpengramServerAddress(server)))
    }
    entries.append(.add("Add a Server…"))
    entries.append(.info("Tap Join to sign in on a server, or tap the server for its details. OwpenGram works with any OwpenGram server: add one by its address."))
    return entries
}

/// `selected` is called on the main queue with the picked server.
/// `cancel`, when given, adds a Cancel button (the picker is the root of the "Add Account" flow).
public func owpengramServerSelectController(sharedContext: SharedAccountContext, rootPath: String, title: String = "Choose a Server", cancel: (() -> Void)? = nil, selected: @escaping (OwpengramServer) -> Void) -> ViewController {
    let reloadPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    let pingsPromise = Promise<[String: OwpengramPingState]>([:])
    let pingsValue = Atomic<[String: OwpengramPingState]>(value: [:])
    var activePings: [OwpengramServerPing] = []

    var pushControllerImpl: ((ViewController) -> Void)?

    let updatePing: (String, OwpengramPingState) -> Void = { id, state in
        let updated = pingsValue.modify { current in
            var current = current
            current[id] = state
            return current
        }
        pingsPromise.set(.single(updated))
    }

    let runPings: () -> Void = {
        for ping in activePings {
            ping.cancel()
        }
        activePings.removeAll()
        for server in OwpengramServers.allServers(rootPath: rootPath) {
            updatePing(server.id, .pending)
            guard let ping = OwpengramServerPing(host: server.host, port: server.port) else {
                updatePing(server.id, .offline)
                continue
            }
            activePings.append(ping)
            let serverId = server.id
            ping.start(completion: { result in
                if let result {
                    updatePing(serverId, .online(result))
                } else {
                    updatePing(serverId, .offline)
                }
            })
        }
    }

    // Name, description and icon of OwpenGram servers (built-in and custom) follow what their admins set (cosmetic
    // only: the key, home DC and address stay as added), like Android `refreshServerIdentities` and desktop.
    var identityRefreshStarted = false
    let refreshIdentities: () -> Void = {
        if identityRefreshStarted {
            return
        }
        identityRefreshStarted = true
        for server in OwpengramServers.allServers(rootPath: rootPath) where !server.isTelegram {
            OwpengramServers.fetchServerInfo(host: server.host, port: server.port, completion: { info in
                guard let info else {
                    return
                }
                if server.isBuiltIn {
                    if OwpengramServerIcons.setBuiltInIdentity(serverId: server.id, name: info.name, serverDescription: info.serverDescription, rootPath: rootPath) {
                        reloadPromise.set(0)
                    }
                } else if var current = OwpengramServers.customServers(rootPath: rootPath).first(where: { $0.id == server.id }) {
                    let name = info.name.isEmpty ? current.host : info.name
                    if current.name != name || current.serverDescription != info.serverDescription {
                        current.name = name
                        current.serverDescription = info.serverDescription
                        OwpengramServers.addOrUpdateCustomServer(current, rootPath: rootPath)
                        reloadPromise.set(0)
                    }
                }
                OwpengramServerIcons.refreshIcon(server: server, rootPath: rootPath, hasIcon: info.hasIcon, completion: { changed in
                    if changed {
                        reloadPromise.set(0)
                    }
                })
            })
        }
    }

    let arguments = OwpengramServerSelectArguments(open: { server in
        pushControllerImpl?(owpengramServerInfoController(sharedContext: sharedContext, rootPath: rootPath, server: server, connect: {
            selected(server)
        }, removed: {
            reloadPromise.set(0)
        }))
    }, join: { server in
        selected(server)
    }, addServer: {
        let controller = owpengramAddServerController(sharedContext: sharedContext, rootPath: rootPath, initialHost: nil, initialPort: nil, completion: { _ in
            reloadPromise.set(0)
            runPings()
        }, iconUpdated: {
            reloadPromise.set(0)
        })
        pushControllerImpl?(controller)
    })

    let signal = combineLatest(queue: .mainQueue(), sharedContext.presentationData, reloadPromise.get(), pingsPromise.get())
    |> map { presentationData, _, pings -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let servers = OwpengramServers.allServers(rootPath: rootPath).map { OwpengramServerIcons.displayServer($0, rootPath: rootPath) }
        var leftButton: ItemListNavigationButton?
        if let cancel {
            leftButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Cancel), style: .regular, enabled: true, action: {
                cancel()
            })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: leftButton, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: owpengramServerSelectEntries(servers: servers, rootPath: rootPath, pings: pings), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let presentationData = sharedContext.currentPresentationData.with { $0 }
    let controller = ItemListController(presentationData: ItemListPresentationData(presentationData), updatedPresentationData: sharedContext.presentationData |> map(ItemListPresentationData.init(_:)), state: signal, tabBarItem: nil)
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    controller.didAppear = { _ in
        runPings()
        refreshIdentities()
    }
    return controller
}

// OwpenGram: Add Server, like Android's AddServerFragment. Typing host:port is enough: the server's
// key, DC, name and description are fetched from `/owpengram/server-info` while you type and shown
// below. Everything fetched stays editable, and a server that doesn't answer can be filled in by hand
// (name + DC id + RSA key). An `owpg://addserver` link only ever pre-fills host and port.
public func owpengramAddServerController(sharedContext: SharedAccountContext, rootPath: String, initialHost: String?, initialPort: Int32?, completion: @escaping (OwpengramServer) -> Void, iconUpdated: (() -> Void)? = nil) -> ViewController {
    enum FetchStatus {
        case idle
        case fetching
        case fetched
        case failed
    }
    final class State {
        var host: String
        var port: String
        var name = ""
        var serverDescription = ""
        var dcId = ""
        var rsaPublicKey = ""
        var hasIcon = false
        var pickedIcon: UIImage?
        var nameEdited = false
        var descriptionEdited = false
        var dcIdEdited = false
        var rsaEdited = false
        var status: FetchStatus = .idle
        var fetchedAddress: String?
        var fetchGeneration = 0
        var saving = false

        init(host: String, port: String) {
            self.host = host
            self.port = port
        }

        var trimmedHost: String {
            return self.host.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var resolvedPort: Int32 {
            return Int32(self.port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? OwpengramServers.owpengram.port
        }

        var address: String {
            return "\(self.trimmedHost):\(self.resolvedPort)"
        }
    }
    let state = State(host: initialHost ?? "", port: initialPort.flatMap { $0 > 0 ? "\($0)" : nil } ?? "")
    let statePromise = ValuePromise<Int>(0, ignoreRepeated: false)
    let fetchDebounce = MetaDisposable()

    var dismissImpl: (() -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?
    var presentNativeImpl: ((UIViewController) -> Void)?

    // Fills every field the user hasn't edited from the server's answer.
    let apply: (OwpengramServers.FetchedServerInfo) -> Void = { info in
        if !state.nameEdited {
            state.name = info.name
        }
        if !state.descriptionEdited {
            state.serverDescription = info.serverDescription
        }
        if !state.dcIdEdited {
            state.dcId = info.dcId > 0 ? "\(info.dcId)" : ""
        }
        if !state.rsaEdited {
            state.rsaPublicKey = info.rsaPublicKey
        }
        state.hasIcon = info.hasIcon
    }

    let fetch: () -> Void = {
        let host = state.trimmedHost
        let port = state.resolvedPort
        let address = state.address
        guard !host.isEmpty, port > 0 else {
            state.status = .idle
            state.fetchedAddress = nil
            statePromise.set(0)
            return
        }
        state.fetchGeneration += 1
        let generation = state.fetchGeneration
        state.status = .fetching
        statePromise.set(0)
        OwpengramServers.fetchServerInfo(host: host, port: port, completion: { info in
            guard generation == state.fetchGeneration else {
                return
            }
            if let info {
                apply(info)
                state.status = .fetched
                state.fetchedAddress = address
            } else {
                state.status = .failed
                state.fetchedAddress = nil
            }
            statePromise.set(0)
        })
    }

    // Re-fetch shortly after the address stops changing.
    let addressChanged: () -> Void = {
        state.fetchGeneration += 1
        state.status = state.trimmedHost.isEmpty ? .idle : .fetching
        state.fetchedAddress = nil
        statePromise.set(0)
        if state.trimmedHost.isEmpty {
            fetchDebounce.set(nil)
            return
        }
        fetchDebounce.set((Signal<Void, NoError>.single(Void()) |> delay(0.7, queue: .mainQueue())).startStrict(next: { _ in
            fetch()
        }))
    }

    let arguments = OwpengramAddServerArguments(updateHost: { text in
        state.host = text
        addressChanged()
    }, updatePort: { text in
        state.port = text
        addressChanged()
    }, updateName: { text in
        state.name = text
        state.nameEdited = true
        statePromise.set(0)
    }, updateDescription: { text in
        state.serverDescription = text
        state.descriptionEdited = true
        statePromise.set(0)
    }, updateDcId: { text in
        state.dcId = text
        state.dcIdEdited = true
        statePromise.set(0)
    }, updateRsaPublicKey: { text in
        state.rsaPublicKey = text
        state.rsaEdited = true
        statePromise.set(0)
    }, retry: {
        fetch()
    }, pickIcon: {
        let picker = OwpengramIconPicker(completion: { image in
            if let image {
                state.pickedIcon = OwpengramServerIcons.squareIcon(image)
                statePromise.set(0)
            }
        })
        presentNativeImpl?(picker.controller)
    })

    let save: () -> Void = {
        let host = state.trimmedHost
        let port = state.resolvedPort
        let rsa = state.rsaPublicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let presentationData = sharedContext.currentPresentationData.with { $0 }
        guard rsa.contains("BEGIN RSA PUBLIC KEY"), rsa.contains("END RSA PUBLIC KEY") else {
            presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: "Security Key Missing", text: "Couldn't get the server's RSA public key from \(host):\(port). Check the address and that the server is online, or paste the key under Advanced.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        let name = state.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = OwpengramServer(
            id: OwpengramServers.makeCustomServerId(),
            name: name.isEmpty ? host : name,
            host: host,
            port: port,
            serverDescription: state.serverDescription.trimmingCharacters(in: .whitespacesAndNewlines),
            rsaPublicKey: rsa,
            isTelegram: false,
            mainDcId: Int32(state.dcId.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        )
        OwpengramServers.addOrUpdateCustomServer(server, rootPath: rootPath)
        if let pickedIcon = state.pickedIcon {
            OwpengramServerIcons.setManualIcon(pickedIcon, serverId: server.id, rootPath: rootPath)
        } else if state.hasIcon {
            OwpengramServerIcons.refreshIcon(server: server, rootPath: rootPath, hasIcon: true, completion: { changed in
                if changed {
                    iconUpdated?()
                }
            })
        }
        completion(server)
        dismissImpl?()
    }

    let submit: () -> Void = {
        if state.trimmedHost.isEmpty || state.saving {
            return
        }
        // Fields for this exact address are ready (fetched or typed in): save at once.
        let haveKey = state.rsaPublicKey.contains("BEGIN RSA PUBLIC KEY")
        if state.fetchedAddress == state.address || (haveKey && state.rsaEdited) {
            save()
            return
        }
        // Otherwise fetch now and save with whatever comes back.
        state.saving = true
        state.fetchGeneration += 1
        let generation = state.fetchGeneration
        let address = state.address
        state.status = .fetching
        statePromise.set(0)
        OwpengramServers.fetchServerInfo(host: state.trimmedHost, port: state.resolvedPort, completion: { info in
            state.saving = false
            if generation == state.fetchGeneration {
                if let info {
                    apply(info)
                    state.status = .fetched
                    state.fetchedAddress = address
                } else {
                    state.status = .failed
                }
            }
            statePromise.set(0)
            save()
        })
    }

    let signal = combineLatest(queue: .mainQueue(), sharedContext.presentationData, statePromise.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let canSubmit = !state.trimmedHost.isEmpty
        let rightButton: ItemListNavigationButton
        if state.saving {
            rightButton = ItemListNavigationButton(content: .none, style: .activity, enabled: true, action: {})
        } else {
            rightButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Done), style: .bold, enabled: canSubmit, action: {
                submit()
            })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Add Server"), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))

        var entries: [OwpengramAddServerEntry] = [
            .addressHeader("SERVER ADDRESS"),
            .host(state.host),
            .port(state.port)
        ]
        switch state.status {
        case .idle:
            entries.append(.addressInfo("Enter the address of an OwpenGram server. Its name, security key and DC are filled in from the server automatically.", .generic, false))
        case .fetching:
            entries.append(.addressInfo("Getting the server details…", .generic, true))
        case .fetched:
            entries.append(.addressInfo("Server found. The details below came from the server, you can change them.", .constructive, false))
        case .failed:
            entries.append(.addressInfo("The server didn't answer at this address. Check it, or fill in the name and the fields under Advanced by hand.", .destructive, false))
            entries.append(.retry("Try Again"))
        }
        entries.append(.serverHeader("SERVER"))
        let previewName = state.name.isEmpty ? state.trimmedHost : state.name
        let preview = state.pickedIcon.map { OwpengramServerIcons.roundImage($0, size: OwpengramServerIcons.size) } ?? OwpengramServerIcons.placeholderIcon(name: previewName)
        entries.append(.icon(preview, state.pickedIcon == nil ? "Choose Icon" : "Change Icon"))
        entries.append(.name(state.name))
        entries.append(.serverDescription(state.serverDescription))
        entries.append(.advancedHeader("ADVANCED"))
        entries.append(.dcId(state.dcId))
        entries.append(.rsaPublicKey(state.rsaPublicKey))
        entries.append(.advancedInfo("Filled in automatically. Change them only for a server that doesn't publish its details, or to pin the security key yourself."))

        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, focusItemTag: OwpengramAddServerTag.host, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let presentationData = sharedContext.currentPresentationData.with { $0 }
    let controller = ItemListController(presentationData: ItemListPresentationData(presentationData), updatedPresentationData: sharedContext.presentationData |> map(ItemListPresentationData.init(_:)), state: signal, tabBarItem: nil)
    controller.didDisappear = { _ in
        fetchDebounce.set(nil)
    }
    dismissImpl = { [weak controller] in
        if let navigationController = controller?.navigationController as? NavigationController, navigationController.viewControllers.count > 1 {
            let _ = navigationController.popViewController(animated: true)
        } else {
            controller?.dismiss()
        }
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    presentNativeImpl = { [weak controller] c in
        guard var presenter = controller?.view.window?.rootViewController else {
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        controller?.view.endEditing(true)
        presenter.present(c, animated: true)
    }
    if !state.trimmedHost.isEmpty {
        fetch()
    }
    return controller
}

private final class OwpengramAddServerArguments {
    let updateHost: (String) -> Void
    let updatePort: (String) -> Void
    let updateName: (String) -> Void
    let updateDescription: (String) -> Void
    let updateDcId: (String) -> Void
    let updateRsaPublicKey: (String) -> Void
    let retry: () -> Void
    let pickIcon: () -> Void

    init(updateHost: @escaping (String) -> Void, updatePort: @escaping (String) -> Void, updateName: @escaping (String) -> Void, updateDescription: @escaping (String) -> Void, updateDcId: @escaping (String) -> Void, updateRsaPublicKey: @escaping (String) -> Void, retry: @escaping () -> Void, pickIcon: @escaping () -> Void) {
        self.updateHost = updateHost
        self.updatePort = updatePort
        self.updateName = updateName
        self.updateDescription = updateDescription
        self.updateDcId = updateDcId
        self.updateRsaPublicKey = updateRsaPublicKey
        self.retry = retry
        self.pickIcon = pickIcon
    }
}

private enum OwpengramAddServerTag: ItemListItemTag {
    case host

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? OwpengramAddServerTag, self == other {
            return true
        }
        return false
    }
}

private enum OwpengramAddServerEntry: ItemListNodeEntry {
    case addressHeader(String)
    case host(String)
    case port(String)
    case addressInfo(String, ItemListActivityTextItem.TextColor, Bool)
    case retry(String)
    case serverHeader(String)
    case icon(UIImage?, String)
    case name(String)
    case serverDescription(String)
    case advancedHeader(String)
    case dcId(String)
    case rsaPublicKey(String)
    case advancedInfo(String)

    var section: ItemListSectionId {
        switch self {
        case .addressHeader, .host, .port, .addressInfo, .retry:
            return 0
        case .serverHeader, .icon, .name, .serverDescription:
            return 1
        case .advancedHeader, .dcId, .rsaPublicKey, .advancedInfo:
            return 2
        }
    }

    var stableId: Int32 {
        switch self {
        case .addressHeader:
            return 0
        case .host:
            return 1
        case .port:
            return 2
        case .addressInfo:
            return 3
        case .retry:
            return 4
        case .serverHeader:
            return 5
        case .icon:
            return 6
        case .name:
            return 7
        case .serverDescription:
            return 8
        case .advancedHeader:
            return 9
        case .dcId:
            return 10
        case .rsaPublicKey:
            return 11
        case .advancedInfo:
            return 12
        }
    }

    static func ==(lhs: OwpengramAddServerEntry, rhs: OwpengramAddServerEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.addressHeader(a), .addressHeader(b)), let (.host(a), .host(b)), let (.port(a), .port(b)), let (.retry(a), .retry(b)), let (.serverHeader(a), .serverHeader(b)), let (.name(a), .name(b)), let (.serverDescription(a), .serverDescription(b)), let (.advancedHeader(a), .advancedHeader(b)), let (.dcId(a), .dcId(b)), let (.rsaPublicKey(a), .rsaPublicKey(b)), let (.advancedInfo(a), .advancedInfo(b)):
            return a == b
        case let (.addressInfo(a, colorA, activityA), .addressInfo(b, colorB, activityB)):
            return a == b && colorA == colorB && activityA == activityB
        case let (.icon(imageA, titleA), .icon(imageB, titleB)):
            return imageA === imageB && titleA == titleB
        default:
            return false
        }
    }

    static func <(lhs: OwpengramAddServerEntry, rhs: OwpengramAddServerEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! OwpengramAddServerArguments
        switch self {
        case let .addressHeader(text), let .serverHeader(text), let .advancedHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .host(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "Host", textColor: presentationData.theme.list.itemPrimaryTextColor), text: text, placeholder: "server.example.org or IP", type: .regular(capitalization: false, autocorrection: false), spacing: 16.0, tag: OwpengramAddServerTag.host, sectionId: self.section, textUpdated: { value in
                arguments.updateHost(value)
            }, action: {})
        case let .port(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "Port", textColor: presentationData.theme.list.itemPrimaryTextColor), text: text, placeholder: "\(OwpengramServers.owpengram.port)", type: .number, spacing: 16.0, sectionId: self.section, textUpdated: { value in
                arguments.updatePort(value)
            }, action: {})
        case let .addressInfo(text, color, activity):
            return ItemListActivityTextItem(displayActivity: activity, presentationData: presentationData, text: text, color: color, sectionId: self.section)
        case let .retry(text):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.retry()
            })
        case let .icon(image, title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: image, title: title, titleColor: .accent, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.pickIcon()
            })
        case let .name(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "Name", textColor: presentationData.theme.list.itemPrimaryTextColor), text: text, placeholder: "Server name", type: .regular(capitalization: true, autocorrection: false), spacing: 16.0, sectionId: self.section, textUpdated: { value in
                arguments.updateName(value)
            }, action: {})
        case let .serverDescription(text):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: text, placeholder: "Description", maxLength: nil, sectionId: self.section, style: .blocks, textUpdated: { value in
                arguments.updateDescription(value)
            })
        case let .dcId(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "DC ID", textColor: presentationData.theme.list.itemPrimaryTextColor), text: text, placeholder: "1", type: .number, spacing: 16.0, sectionId: self.section, textUpdated: { value in
                arguments.updateDcId(value)
            }, action: {})
        case let .rsaPublicKey(text):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: text, placeholder: "-----BEGIN RSA PUBLIC KEY-----", maxLength: nil, sectionId: self.section, style: .blocks, capitalization: false, autocorrection: false, textUpdated: { value in
                arguments.updateRsaPublicKey(value)
            })
        case let .advancedInfo(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}
