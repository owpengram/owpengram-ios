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
    let phoneFallback: () -> Void

    init(updateEmail: @escaping (String) -> Void, submit: @escaping () -> Void, phoneFallback: @escaping () -> Void) {
        self.updateEmail = updateEmail
        self.submit = submit
        self.phoneFallback = phoneFallback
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
    case phoneFallback(String)

    var section: ItemListSectionId {
        switch self {
        case .header, .email, .info:
            return 0
        case .phoneFallback:
            return 1
        }
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case .email:
            return 1
        case .info:
            return 2
        case .phoneFallback:
            return 3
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
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: "", textColor: presentationData.theme.list.itemPrimaryTextColor), text: text, placeholder: "Enter Login Email", type: .email, returnKeyType: .next, spacing: 0.0, tag: OwpengramEmailEntryTag.email, sectionId: self.section, textUpdated: { value in
                arguments.updateEmail(value)
            }, action: {
                arguments.submit()
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .phoneFallback(text):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: .generic, alignment: .center, sectionId: self.section, style: .blocks, action: {
                arguments.phoneFallback()
            })
        }
    }
}

/// The email sign-in screen, the first login screen on a server with email sign-in (Android `EmailSignupView`).
/// `completion` gets the encoded "888…" login number and is called on the main queue. `back`, when given, replaces
/// the Back button (the screen stands in for phone entry, the root of the flow); `backIsClose` shows a close button
/// instead, as phone entry does in "Add Account". `phoneFallback`, when given, adds "Log in with phone number instead",
/// which warns first, as Android does. `inProgress` shows a spinner in place of Next while the code is being sent.
public func owpengramEmailEntryController(sharedContext: SharedAccountContext, initialEmail: String = "", back: (() -> Void)? = nil, backIsClose: Bool = false, inProgress: Signal<Bool, NoError> = .single(false), phoneFallback: (() -> Void)? = nil, completion: @escaping (String) -> Void) -> ViewController {
    final class State {
        var email: String

        init(email: String) {
            self.email = email
        }
    }
    let state = State(email: initialEmail)
    let statePromise = ValuePromise<Int>(0, ignoreRepeated: false)

    var presentControllerImpl: ((ViewController) -> Void)?

    let submit: () -> Void = {
        guard let number = OwpengramServers.encodeEmailSignupPhone(state.email) else {
            let presentationData = sharedContext.currentPresentationData.with { $0 }
            presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: nil, text: "Please enter a valid email address. Only letters, digits and . - _ + are supported.", actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        completion(number)
    }

    let arguments = OwpengramEmailEntryArguments(updateEmail: { text in
        state.email = text
        statePromise.set(0)
    }, submit: {
        submit()
    }, phoneFallback: {
        guard let phoneFallback else {
            return
        }
        let presentationData = sharedContext.currentPresentationData.with { $0 }
        presentControllerImpl?(textAlertController(sharedContext: sharedContext, title: "Log in with phone number", text: "Even if you log in with a phone number, you'll still need to link an email to your account right after — this server cannot deliver a real SMS code.\n\nUsing your real phone number here is not recommended for privacy.\n\nOnly use this if you already had an account on this server before email sign-up was turned on.", actions: [TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}), TextAlertAction(type: .defaultAction, title: "Use Phone Number", action: {
            phoneFallback()
        })]))
    })

    let signal = combineLatest(queue: .mainQueue(), sharedContext.presentationData, statePromise.get(), inProgress)
    |> map { presentationData, _, inProgress -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let canSubmit = state.email.contains("@")
        let rightButton: ItemListNavigationButton
        if inProgress {
            rightButton = ItemListNavigationButton(content: .none, style: .activity, enabled: true, action: {})
        } else {
            rightButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Next), style: .bold, enabled: canSubmit, action: {
                submit()
            })
        }
        var leftButton: ItemListNavigationButton?
        if let back {
            leftButton = ItemListNavigationButton(content: .text(backIsClose ? presentationData.strings.Common_Close : presentationData.strings.Common_Back), style: .regular, enabled: true, action: {
                back()
            })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Login Email"), leftNavigationButton: leftButton, rightNavigationButton: rightButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        var entries: [OwpengramEmailEntryEntry] = [
            .header("CHOOSE A LOGIN EMAIL"),
            .email(state.email),
            .info("You will receive OwpenGram login codes via email and not SMS. Please enter an email address to which you have access. A new account is created if there is none for it on this server.")
        ]
        if phoneFallback != nil {
            entries.append(.phoneFallback("Log in with phone number instead"))
        }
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

/// Shown while the login flow asks a freshly picked server whether it signs in by email, so the first login
/// screen is the right one at once (Android `ServerSelectFragment` waits the same way, with a progress dialog).
public func owpengramConnectingController(sharedContext: SharedAccountContext, back: @escaping () -> Void, backIsClose: Bool) -> ViewController {
    let signal = sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let leftButton = ItemListNavigationButton(content: .text(backIsClose ? presentationData.strings.Common_Close : presentationData.strings.Common_Back), style: .regular, enabled: true, action: {
            back()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text("Connecting…"), leftNavigationButton: leftButton, rightNavigationButton: nil, backNavigationButton: nil)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: [OwpengramEmailEntryEntry](), style: .blocks, emptyStateItem: ItemListLoadingIndicatorEmptyStateItem(theme: presentationData.theme), animateChanges: false)
        return (controllerState, (listState, OwpengramEmailEntryArguments(updateEmail: { _ in }, submit: {}, phoneFallback: {})))
    }
    let presentationData = sharedContext.currentPresentationData.with { $0 }
    return ItemListController(presentationData: ItemListPresentationData(presentationData), updatedPresentationData: sharedContext.presentationData |> map(ItemListPresentationData.init(_:)), state: signal, tabBarItem: nil)
}
