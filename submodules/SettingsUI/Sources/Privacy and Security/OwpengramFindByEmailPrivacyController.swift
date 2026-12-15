import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

// OwpenGram: "Find me by email" (privacyKeyAddedByPhone on an email server, release/EMAIL_IDENTITY_CONTRACT.md).
// It has its own row in Privacy and Security, next to "Email" (who can see my email), so its value is never hidden
// inside another screen. Everybody / My Contacts / Nobody; each tap is saved at once.

private final class OwpengramFindByEmailPrivacyControllerArguments {
    let update: (OwpengramFindByEmailPrivacy) -> Void

    init(update: @escaping (OwpengramFindByEmailPrivacy) -> Void) {
        self.update = update
    }
}

private enum OwpengramFindByEmailPrivacyEntry: ItemListNodeEntry {
    case header(String)
    case everybody(String, Bool)
    case contacts(String, Bool)
    case nobody(String, Bool)
    case info(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case .everybody:
            return 1
        case .contacts:
            return 2
        case .nobody:
            return 3
        case .info:
            return 4
        }
    }

    static func <(lhs: OwpengramFindByEmailPrivacyEntry, rhs: OwpengramFindByEmailPrivacyEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! OwpengramFindByEmailPrivacyControllerArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .everybody(text, value):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: text, style: .left, checked: value, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.update(.everybody)
            })
        case let .contacts(text, value):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: text, style: .left, checked: value, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.update(.contacts)
            })
        case let .nobody(text, value):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: text, style: .left, checked: value, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.update(.nobody)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// The row's value text for a "Find me by email" setting.
func owpengramFindByEmailPrivacyValueText(strings: PresentationStrings, value: OwpengramFindByEmailPrivacy) -> String {
    switch value {
    case .everybody:
        return strings.PrivacySettings_LastSeenEverybody
    case .contacts:
        return strings.PrivacySettings_LastSeenContacts
    case .nobody:
        return strings.PrivacySettings_LastSeenNobody
    }
}

public func owpengramFindByEmailPrivacyController(context: AccountContext, current: OwpengramFindByEmailPrivacy, updated: @escaping (OwpengramFindByEmailPrivacy) -> Void) -> ViewController {
    let statePromise = ValuePromise(current, ignoreRepeated: true)
    let stateValue = Atomic(value: current)
    let updateDisposable = MetaDisposable()

    let arguments = OwpengramFindByEmailPrivacyControllerArguments(update: { value in
        let previous = stateValue.swap(value)
        if previous == value {
            return
        }
        statePromise.set(value)
        updated(value)
        // A later tap replaces an earlier request still in flight, so the last choice wins.
        updateDisposable.set(context.engine.privacy.owpengramUpdateFindByEmailPrivacy(value).start())
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, statePromise.get())
    |> map { presentationData, value -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = presentationData.strings
        let entries: [OwpengramFindByEmailPrivacyEntry] = [
            .header(OwpengramEmailIdentityStrings.findMeByEmailTitle),
            .everybody(strings.PrivacySettings_LastSeenEverybody, value == .everybody),
            .contacts(strings.PrivacySettings_LastSeenContacts, value == .contacts),
            .nobody(strings.PrivacySettings_LastSeenNobody, value == .nobody),
            .info(OwpengramEmailIdentityStrings.findMeByEmailInfo)
        ]
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(OwpengramEmailIdentityStrings.findMeByEmailRow), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: strings.Common_Back), animateChanges: false)
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
