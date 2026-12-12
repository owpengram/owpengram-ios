import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramCore
import TelegramPresentationData
import ContextUI
import AccountContext

// OwpenGram: the Settings tab's account switcher (its long press) grouped by server, as Android's
// MainTabsActivity.openAccountSelector: every account, the current one included and checked; the servers in
// alphabetical order (case ignored), each under its name in small bold capitals in the accent colour, a separator
// between them.

/// The name of the server an account (its folder) is on: a self-hosted server's own name, else Telegram.
public func owpengramAccountServerName(accountBasePath: String) -> String {
    return OwpengramServers.server(accountBasePath: accountBasePath)?.name ?? "Telegram"
}

/// Values grouped by their server's name: the groups in alphabetical order (case ignored), each group's values in the
/// order given.
public func owpengramGroupByServer<T>(_ entries: [(server: String, value: T)]) -> [(server: String, values: [T])] {
    var groups: [(server: String, values: [T])] = []
    for entry in entries {
        if let index = groups.firstIndex(where: { $0.server == entry.server }) {
            groups[index].values.append(entry.value)
        } else {
            groups.append((entry.server, [entry.value]))
        }
    }
    // A stable order: groups whose names differ only in case keep the order they came in.
    return groups.enumerated().sorted(by: { lhs, rhs in
        let result = lhs.element.server.caseInsensitiveCompare(rhs.element.server)
        if result != .orderedSame {
            return result == .orderedAscending
        }
        return lhs.offset < rhs.offset
    }).map { $0.element }
}

/// The switcher's account rows under their servers' headers. A tap on the current account only closes the menu; on
/// another it calls `switchToAccount`.
public func owpengramAccountSwitcherItems(context: AccountContext, current: (account: Account, peer: EnginePeer), others: [(account: Account, peer: EnginePeer)], switchToAccount: @escaping (AccountRecordId) -> Void) -> [ContextMenuItem] {
    var entries: [(server: String, value: (account: Account, peer: EnginePeer, isCurrent: Bool))] = []
    entries.append((owpengramAccountServerName(accountBasePath: current.account.basePath), (current.account, current.peer, true)))
    for other in others {
        entries.append((owpengramAccountServerName(accountBasePath: other.account.basePath), (other.account, other.peer, false)))
    }

    var items: [ContextMenuItem] = []
    for (index, group) in owpengramGroupByServer(entries).enumerated() {
        if index != 0 {
            items.append(.separator)
        }
        items.append(.custom(AccountServerHeaderContextItem(title: group.server), false))
        for entry in group.values {
            let id = entry.account.id
            let isCurrent = entry.isCurrent
            items.append(.custom(AccountPeerContextItem(context: context, account: entry.account, peer: entry.peer, isCurrent: isCurrent, action: { _, f in
                if isCurrent {
                    f(.default)
                } else {
                    switchToAccount(id)
                    f(.dismissWithoutContent)
                }
            }), true))
        }
    }
    return items
}

/// A server's name over its accounts in the switcher: not tappable.
public final class AccountServerHeaderContextItem: ContextMenuCustomItem {
    let title: String

    public init(title: String) {
        self.title = title
    }

    public func node(presentationData: PresentationData, getController: @escaping () -> ContextControllerProtocol?, actionSelected: @escaping (ContextMenuActionResult) -> Void) -> ContextMenuCustomNode {
        return AccountServerHeaderContextItemNode(presentationData: presentationData, item: self)
    }
}

private final class AccountServerHeaderContextItemNode: ASDisplayNode, ContextMenuCustomNode {
    private let item: AccountServerHeaderContextItem
    private let textNode: ImmediateTextNode

    init(presentationData: PresentationData, item: AccountServerHeaderContextItem) {
        self.item = item

        self.textNode = ImmediateTextNode()
        self.textNode.isUserInteractionEnabled = false
        self.textNode.displaysAsynchronously = false
        self.textNode.maximumNumberOfLines = 1
        self.textNode.truncationMode = .byTruncatingTail

        super.init()

        self.isAccessibilityElement = true
        self.accessibilityLabel = item.title
        self.accessibilityTraits = .header

        self.addSubnode(self.textNode)
        self.updateText(presentationData: presentationData)
    }

    private func updateText(presentationData: PresentationData) {
        self.textNode.attributedText = NSAttributedString(string: self.item.title.uppercased(), font: Font.semibold(13.0), textColor: presentationData.theme.list.itemAccentColor)
    }

    func updateLayout(constrainedWidth: CGFloat, constrainedHeight: CGFloat) -> (CGSize, (CGSize, ContainedViewLayoutTransition) -> Void) {
        let sideInset: CGFloat = 18.0
        let topInset: CGFloat = 8.0
        let bottomInset: CGFloat = 2.0

        let textSize = self.textNode.updateLayout(CGSize(width: max(1.0, constrainedWidth - sideInset * 2.0), height: .greatestFiniteMagnitude))
        return (CGSize(width: textSize.width + sideInset * 2.0, height: topInset + textSize.height + bottomInset), { size, transition in
            transition.updateFrameAdditive(node: self.textNode, frame: CGRect(origin: CGPoint(x: sideInset, y: topInset), size: CGSize(width: min(textSize.width, size.width - sideInset * 2.0), height: textSize.height)))
        })
    }

    func updateTheme(presentationData: PresentationData) {
        self.updateText(presentationData: presentationData)
    }

    func canBeHighlighted() -> Bool {
        return false
    }

    func updateIsHighlighted(isHighlighted: Bool) {
    }

    func performAction() {
    }
}
