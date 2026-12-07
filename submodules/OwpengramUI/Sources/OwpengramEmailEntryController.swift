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

// OwpenGram: email sign-in / sign-up on self-hosted servers (desktop `intro_email_signup`, Android `EmailSignupView`).
// The email is sent as a synthetic "888…" phone (`OwpengramServers.encodeEmailSignupPhone`) through the normal
// phone login, so the code, sign-up and 2FA steps are the stock ones.

private final class OwpengramEmailEntryArguments {
    let updateEmail: (String) -> Void
    let submit: () -> Void

    init(updateEmail: @escaping (String) -> Void, submit: @escaping () -> Void) {
        self.updateEmail = updateEmail
        self.submit = submit
    }
}

private enum OwpengramEmailEntryTag: ItemListItemTag {
    case email

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? OwpengramEmailEntryTag, self == other {
            return true
        }
        return false
    }
}

private enum OwpengramEmailEntryEntry: ItemListNodeEntry {
    case header(String)
    case email(String)
    case info(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case .email:
            return 1
        case .info:
            return 2
        }
    }

    static func <(lhs: OwpengramEmailEntryEntry, rhs: OwpengramEmailEntryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! OwpengramEmailEntryArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .email(text):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: ""), text: text, placeholder: "you@example.com", type: .email, returnKeyType: .next, spacing: 0.0, tag: OwpengramEmailEntryTag.email, sectionId: self.section, textUpdated: { value in
                arguments.updateEmail(value)
            }, action: {
                arguments.submit()
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// `completion` gets the encoded "888…" login number and is called on the main queue.
public func owpengramEmailEntryController(sharedContext: SharedAccountContext, completion: @escaping (String) -> Void) -> ViewController {
    final class State {
        var email = ""
    }
    let state = State()
    let statePromise = ValuePromise<Int>(0, ignoreRepeated: false)

    var presentControllerImpl: ((ViewController) -> Void)?

    let submit: () -> Void = {
        guard let number = OwpengramServers.encodeEmailSignupPhone(state.email) else {
            let presentationData = sharedContext.currentPresentationData.with { $0 }
            presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: nil, text: "Enter a valid email address. Only letters, digits and . - _ + are supported.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        completion(number)
    }

    let arguments = OwpengramEmailEntryArguments(updateEmail: { text in
        state.email = text
        statePromise.set(0)
    }, submit: {
        submit()
    })

    let signal = combineLatest(queue: .mainQueue(), sharedContext.presentationData, statePromise.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let canSubmit = state.email.contains("@")
        let rightButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Next), style: .bold, enabled: canSubmit, action: {
            submit()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Your Email"), leftNavigationButton: nil, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries: [OwpengramEmailEntryEntry] = [
            .header("EMAIL"),
            .email(state.email),
            .info("We'll send a login code to this email. A new account is created if there is none for it on this server.")
        ]
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, focusItemTag: OwpengramEmailEntryTag.email, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let presentationData = sharedContext.currentPresentationData.with { $0 }
    let controller = ItemListController(presentationData: ItemListPresentationData(presentationData), updatedPresentationData: sharedContext.presentationData |> map(ItemListPresentationData.init(_:)), state: signal, tabBarItem: nil)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    return controller
}
