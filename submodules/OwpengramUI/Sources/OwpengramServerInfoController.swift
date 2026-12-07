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
import TextFormat

// OwpenGram: a server's details, opened by tapping it in the server picker (Android `ServerInfoFragment`):
// icon, name, address, connection status, the admin's description, the accounts signed in to it, Connect and
// (custom servers) Remove, which also logs out every account on that server.

private final class OwpengramServerInfoArguments {
    let checkAgain: () -> Void
    let connect: () -> Void
    let remove: () -> Void

    init(checkAgain: @escaping () -> Void, connect: @escaping () -> Void, remove: @escaping () -> Void) {
        self.checkAgain = checkAgain
        self.connect = connect
        self.remove = remove
    }
}

private enum OwpengramServerInfoSection: Int32 {
    case server
    case status
    case about
    case accounts
    case actions
}

private enum OwpengramServerInfoEntry: ItemListNodeEntry {
    case server(OwpengramServer, UIImage?)
    case statusHeader
    case status(OwpengramPingState?)
    case checkAgain
    case aboutHeader
    case about(String)
    case accountsHeader
    case accounts(Int)
    case connect
    case remove

    var section: ItemListSectionId {
        switch self {
        case .server:
            return OwpengramServerInfoSection.server.rawValue
        case .statusHeader, .status, .checkAgain:
            return OwpengramServerInfoSection.status.rawValue
        case .aboutHeader, .about:
            return OwpengramServerInfoSection.about.rawValue
        case .accountsHeader, .accounts:
            return OwpengramServerInfoSection.accounts.rawValue
        case .connect, .remove:
            return OwpengramServerInfoSection.actions.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .server:
            return 0
        case .statusHeader:
            return 1
        case .status:
            return 2
        case .checkAgain:
            return 3
        case .aboutHeader:
            return 4
        case .about:
            return 5
        case .accountsHeader:
            return 6
        case .accounts:
            return 7
        case .connect:
            return 8
        case .remove:
            return 9
        }
    }

    static func ==(lhs: OwpengramServerInfoEntry, rhs: OwpengramServerInfoEntry) -> Bool {
        switch lhs {
        case let .server(server, icon):
            if case let .server(rhsServer, rhsIcon) = rhs, server == rhsServer, icon === rhsIcon {
                return true
            }
            return false
        case let .status(ping):
            if case let .status(rhsPing) = rhs, ping == rhsPing {
                return true
            }
            return false
        case let .about(text):
            if case let .about(rhsText) = rhs, text == rhsText {
                return true
            }
            return false
        case let .accounts(count):
            if case let .accounts(rhsCount) = rhs, count == rhsCount {
                return true
            }
            return false
        case .statusHeader, .checkAgain, .aboutHeader, .accountsHeader, .connect, .remove:
            return lhs.stableId == rhs.stableId
        }
    }

    static func <(lhs: OwpengramServerInfoEntry, rhs: OwpengramServerInfoEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! OwpengramServerInfoArguments
        switch self {
        case let .server(server, icon):
            var badges: [String] = []
            if server.isTelegram {
                badges.append("Telegram")
            } else if server.isBuiltIn {
                badges.append("Official")
            }
            let detail = ([owpengramServerAddress(server)] + badges).joined(separator: " · ")
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: server.name, titleFont: .bold, label: "", additionalDetailLabel: detail, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case .statusHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "CONNECTION STATUS", sectionId: self.section)
        case let .status(ping):
            let title: String
            let label: String
            let labelStyle: ItemListDisclosureLabelStyle
            switch ping {
            case let .online(ms):
                title = "Online"
                label = "● \(ms) ms"
                labelStyle = .coloredText(owpengramOnlineColor)
            case .offline:
                title = "Offline"
                label = "Unreachable"
                labelStyle = .coloredText(presentationData.theme.list.itemDestructiveColor)
            case .pending, .none:
                title = "Checking…"
                label = ""
                labelStyle = .text
            }
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, labelStyle: labelStyle, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case .checkAgain:
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: "Check Again", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.checkAgain()
            })
        case .aboutHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ABOUT", sectionId: self.section)
        case let .about(text):
            return ItemListMultilineTextItem(presentationData: presentationData, text: text, enabledEntityTypes: [], sectionId: self.section, style: .blocks)
        case .accountsHeader:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: "ACCOUNTS", sectionId: self.section)
        case let .accounts(count):
            let title = count == 0 ? "No connected accounts" : "\(count) \(count == 1 ? "account" : "accounts") connected"
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case .connect:
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: "Connect", kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.connect()
            })
        case .remove:
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: "Delete Server", kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.remove()
            })
        }
    }
}

/// `connect` and `removed` are called on the main queue; the caller decides where to go next.
func owpengramServerInfoController(sharedContext: SharedAccountContext, rootPath: String, server: OwpengramServer, connect: @escaping () -> Void, removed: @escaping () -> Void) -> ViewController {
    let pingPromise = ValuePromise<OwpengramPingState?>(nil, ignoreRepeated: true)
    var activePing: OwpengramServerPing?

    var presentControllerImpl: ((ViewController) -> Void)?
    var popImpl: (() -> Void)?

    // Signed-in accounts bound to this server (their `owpengram_server.json`).
    let serverAccounts: Signal<[AccountRecordId], NoError> = sharedContext.activeAccountContexts
    |> map { activeAccounts -> [AccountRecordId] in
        return activeAccounts.accounts.compactMap { item -> AccountRecordId? in
            if OwpengramServers.server(accountBasePath: item.1.account.basePath)?.id == server.id {
                return item.0
            }
            return nil
        }
    }
    |> distinctUntilChanged
    let serverAccountsValue = Atomic<[AccountRecordId]>(value: [])

    let runPing: () -> Void = {
        activePing?.cancel()
        activePing = nil
        pingPromise.set(.pending)
        guard let ping = OwpengramServerPing(host: server.host, port: server.port) else {
            pingPromise.set(.offline)
            return
        }
        activePing = ping
        ping.start(completion: { result in
            if let result {
                pingPromise.set(.online(result))
            } else {
                pingPromise.set(.offline)
            }
        })
    }

    let arguments = OwpengramServerInfoArguments(checkAgain: {
        runPing()
    }, connect: {
        connect()
    }, remove: {
        let presentationData = sharedContext.currentPresentationData.with { $0 }
        // Like Android `ServerInfoFragment.confirmDelete`: an account left on a server that is no longer in the list
        // would only break later, so removing the server logs its accounts out in the same step.
        let affected = serverAccountsValue.with { $0 }
        var text = "Server \"\(server.name)\" and all related settings will be deleted."
        if !affected.isEmpty {
            text += " This will log out \(affected.count) \(affected.count == 1 ? "account" : "accounts") signed in to it."
        }
        presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: "Delete Server?", text: text, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: "Delete", action: {
                for id in serverAccountsValue.with({ $0 }) {
                    let _ = logoutFromAccount(id: id, accountManager: sharedContext.accountManager, alreadyLoggedOutRemotely: false).startStandalone()
                }
                OwpengramServers.removeCustomServer(id: server.id, rootPath: rootPath)
                OwpengramServerIcons.removeIcon(serverId: server.id, rootPath: rootPath)
                removed()
                popImpl?()
            })
        ]))
    })

    let signal = combineLatest(queue: .mainQueue(), sharedContext.presentationData, pingPromise.get(), serverAccounts)
    |> map { presentationData, ping, accounts -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let _ = serverAccountsValue.swap(accounts)
        var entries: [OwpengramServerInfoEntry] = []
        entries.append(.server(server, OwpengramServerIcons.icon(server: server, rootPath: rootPath)))
        entries.append(.statusHeader)
        entries.append(.status(ping))
        entries.append(.checkAgain)
        if !server.serverDescription.isEmpty {
            entries.append(.aboutHeader)
            entries.append(.about(server.serverDescription))
        }
        entries.append(.accountsHeader)
        entries.append(.accounts(accounts.count))
        entries.append(.connect)
        if !server.isBuiltIn {
            entries.append(.remove)
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Server"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let presentationData = sharedContext.currentPresentationData.with { $0 }
    let controller = ItemListController(presentationData: ItemListPresentationData(presentationData), updatedPresentationData: sharedContext.presentationData |> map(ItemListPresentationData.init(_:)), state: signal, tabBarItem: nil)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    popImpl = { [weak controller] in
        if let navigationController = controller?.navigationController as? NavigationController {
            let _ = navigationController.popViewController(animated: true)
        }
    }
    controller.didAppear = { firstTime in
        if firstTime {
            runPing()
        }
    }
    return controller
}
