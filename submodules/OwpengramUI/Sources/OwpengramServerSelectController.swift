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

private enum OwpengramPingState: Equatable {
    case pending
    case online(Int)
    case offline
}

private final class OwpengramServerSelectArguments {
    let select: (OwpengramServer) -> Void
    let addServer: () -> Void

    init(select: @escaping (OwpengramServer) -> Void, addServer: @escaping () -> Void) {
        self.select = select
        self.addServer = addServer
    }
}

private enum OwpengramServerSelectSection: Int32 {
    case servers
    case add
}

private enum OwpengramServerSelectEntry: ItemListNodeEntry {
    case header(String)
    case server(Int32, OwpengramServer, UIImage?, OwpengramPingState?, String)
    case add(String)
    case info(String)

    var section: ItemListSectionId {
        switch self {
        case .header, .server:
            return OwpengramServerSelectSection.servers.rawValue
        case .add, .info:
            return OwpengramServerSelectSection.add.rawValue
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
            let labelStyle: ItemListDisclosureLabelStyle
            switch ping {
            case .online:
                labelStyle = .coloredText(UIColor(rgb: 0x34C759))
            case .offline:
                labelStyle = .coloredText(presentationData.theme.list.itemDestructiveColor)
            case .pending, .none:
                labelStyle = .text
            }
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: server.name, label: pingLabel(ping), labelStyle: labelStyle, additionalDetailLabel: detail, sectionId: self.section, style: .blocks, action: {
                arguments.select(server)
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

private func pingLabel(_ state: OwpengramPingState?) -> String {
    switch state {
    case let .online(ms):
        return "● \(ms) ms"
    case .offline:
        return "offline"
    case .pending, .none:
        return "…"
    }
}

private func owpengramServerSelectEntries(servers: [OwpengramServer], rootPath: String, pings: [String: OwpengramPingState]) -> [OwpengramServerSelectEntry] {
    var entries: [OwpengramServerSelectEntry] = []
    entries.append(.header("SERVERS"))
    for (index, server) in servers.enumerated() {
        let detail: String
        if server.isTelegram {
            detail = "Official Telegram cloud"
        } else if server.serverDescription.isEmpty {
            detail = "\(server.host):\(server.port)"
        } else {
            detail = "\(server.host):\(server.port) · \(server.serverDescription)"
        }
        entries.append(.server(Int32(index), server, OwpengramServerIcons.icon(server: server, rootPath: rootPath), pings[server.id], detail))
    }
    entries.append(.add("Add Server…"))
    entries.append(.info("OwpenGram works with any OwpenGram server. Choose the public OwpenGram server, sign in to official Telegram, or add a server by its address."))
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
    var presentControllerImpl: ((ViewController) -> Void)?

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

    // Name, description and icon of custom servers follow what their admins set (cosmetic only: the key, home DC
    // and address stay as added), like Android `refreshServerIdentities` and desktop.
    var identityRefreshStarted = false
    let refreshIdentities: () -> Void = {
        if identityRefreshStarted {
            return
        }
        identityRefreshStarted = true
        for server in OwpengramServers.customServers(rootPath: rootPath) {
            OwpengramServers.fetchServerInfo(host: server.host, port: server.port, completion: { info in
                guard let info else {
                    return
                }
                if var current = OwpengramServers.customServers(rootPath: rootPath).first(where: { $0.id == server.id }) {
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

    let arguments = OwpengramServerSelectArguments(select: { server in
        if server.isBuiltIn {
            selected(server)
            return
        }
        let presentationData = sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: server.name, text: "\(server.host):\(server.port)", actions: [
            TextAlertAction(type: .defaultAction, title: "Connect", action: {
                selected(server)
            }),
            TextAlertAction(type: .destructiveAction, title: "Remove Server", action: {
                OwpengramServers.removeCustomServer(id: server.id, rootPath: rootPath)
                OwpengramServerIcons.removeIcon(serverId: server.id, rootPath: rootPath)
                reloadPromise.set(0)
            }),
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {})
        ], actionLayout: .vertical))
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
        let servers = OwpengramServers.allServers(rootPath: rootPath)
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
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    controller.didAppear = { _ in
        runPings()
        refreshIdentities()
    }
    return controller
}

/// Add a server from host:port. Its key, home DC and name always come from the server itself
/// (`/owpengram/server-info`), never from user input or a link.
public func owpengramAddServerController(sharedContext: SharedAccountContext, rootPath: String, initialHost: String?, initialPort: Int32?, completion: @escaping (OwpengramServer) -> Void, iconUpdated: (() -> Void)? = nil) -> ViewController {
    final class State {
        var host: String
        var port: String
        var fetching = false

        init(host: String, port: String) {
            self.host = host
            self.port = port
        }
    }
    let state = State(host: initialHost ?? "", port: initialPort.flatMap { $0 > 0 ? "\($0)" : nil } ?? "")
    let statePromise = ValuePromise<Int>(0, ignoreRepeated: false)

    var dismissImpl: (() -> Void)?
    var presentControllerImpl: ((ViewController) -> Void)?

    let arguments = OwpengramAddServerArguments(updateHost: { text in
        state.host = text
        statePromise.set(0)
    }, updatePort: { text in
        state.port = text
        statePromise.set(0)
    })

    let submit: () -> Void = {
        let host = state.host.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int32(state.port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? OwpengramServers.owpengram.port
        if host.isEmpty || state.fetching {
            return
        }
        state.fetching = true
        statePromise.set(0)
        OwpengramServers.fetchServerInfo(host: host, port: port, completion: { info in
            state.fetching = false
            statePromise.set(0)
            guard let info else {
                let presentationData = sharedContext.currentPresentationData.with { $0 }
                presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: "Server Unreachable", text: "Couldn't get the server details from \(host):\(port). Check the address and that the server is online.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
                return
            }
            let server = OwpengramServer(
                id: OwpengramServers.makeCustomServerId(),
                name: info.name.isEmpty ? host : info.name,
                host: host,
                port: port,
                serverDescription: info.serverDescription,
                rsaPublicKey: info.rsaPublicKey,
                isTelegram: false,
                mainDcId: info.dcId
            )
            OwpengramServers.addOrUpdateCustomServer(server, rootPath: rootPath)
            OwpengramServerIcons.refreshIcon(server: server, rootPath: rootPath, hasIcon: info.hasIcon, completion: { changed in
                if changed {
                    iconUpdated?()
                }
            })
            completion(server)
            dismissImpl?()
        })
    }

    let signal = combineLatest(queue: .mainQueue(), sharedContext.presentationData, statePromise.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let canSubmit = !state.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let rightButton: ItemListNavigationButton
        if state.fetching {
            rightButton = ItemListNavigationButton(content: .none, style: .activity, enabled: true, action: {})
        } else {
            rightButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Done), style: .bold, enabled: canSubmit, action: {
                submit()
            })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Add Server"), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries: [OwpengramAddServerEntry] = [
            .header("SERVER ADDRESS"),
            .host(state.host),
            .port(state.port),
            .info("Enter the address of an OwpenGram server. Its name and security key are fetched from the server itself.")
        ]
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, focusItemTag: OwpengramAddServerTag.host, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let presentationData = sharedContext.currentPresentationData.with { $0 }
    let controller = ItemListController(presentationData: ItemListPresentationData(presentationData), updatedPresentationData: sharedContext.presentationData |> map(ItemListPresentationData.init(_:)), state: signal, tabBarItem: nil)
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
    return controller
}

private final class OwpengramAddServerArguments {
    let updateHost: (String) -> Void
    let updatePort: (String) -> Void

    init(updateHost: @escaping (String) -> Void, updatePort: @escaping (String) -> Void) {
        self.updateHost = updateHost
        self.updatePort = updatePort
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
    case header(String)
    case host(String)
    case port(String)
    case info(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case .host:
            return 1
        case .port:
            return 2
        case .info:
            return 3
        }
    }

    static func <(lhs: OwpengramAddServerEntry, rhs: OwpengramAddServerEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! OwpengramAddServerArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .host(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "Host"), text: text, placeholder: "server.example.org or IP", type: .regular(capitalization: false, autocorrection: false), spacing: 16.0, tag: OwpengramAddServerTag.host, sectionId: self.section, textUpdated: { value in
                arguments.updateHost(value)
            }, action: {})
        case let .port(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "Port"), text: text, placeholder: "\(OwpengramServers.owpengram.port)", type: .number, spacing: 16.0, sectionId: self.section, textUpdated: { value in
                arguments.updatePort(value)
            }, action: {})
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}
