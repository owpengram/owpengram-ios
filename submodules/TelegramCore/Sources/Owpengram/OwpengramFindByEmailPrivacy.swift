import Foundation
internal import TelegramApi
import SwiftSignalKit

/// OwpenGram: privacyKeyAddedByPhone read and written with all three values. On an email server it is
/// "Find me by email" (release/EMAIL_IDENTITY_CONTRACT.md), and Nobody must round-trip: stock
/// `phoneDiscoveryEnabled` only knows Everybody / My Contacts and would show Nobody as My Contacts.
public enum OwpengramFindByEmailPrivacy: Equatable {
    case everybody
    case contacts
    case nobody
}

func _internal_owpengramFindByEmailPrivacy(account: Account) -> Signal<OwpengramFindByEmailPrivacy, NoError> {
    return account.network.request(Api.functions.account.getPrivacy(key: .inputPrivacyKeyAddedByPhone))
    |> map(Optional.init)
    |> `catch` { _ -> Signal<Api.account.PrivacyRules?, NoError> in
        return .single(nil)
    }
    |> mapToSignal { result -> Signal<OwpengramFindByEmailPrivacy, NoError> in
        guard let result else {
            return .complete()
        }
        switch result {
        case let .privacyRules(privacyRulesData):
            var hasAllowAll = false
            var hasAllowContacts = false
            for rule in privacyRulesData.rules {
                switch rule {
                case .privacyValueAllowAll:
                    hasAllowAll = true
                case .privacyValueAllowContacts:
                    hasAllowContacts = true
                default:
                    break
                }
            }
            if hasAllowAll {
                return .single(.everybody)
            } else if hasAllowContacts {
                return .single(.contacts)
            } else {
                return .single(.nobody)
            }
        }
    }
}

func _internal_owpengramUpdateFindByEmailPrivacy(account: Account, value: OwpengramFindByEmailPrivacy) -> Signal<Never, NoError> {
    let rules: [Api.InputPrivacyRule]
    switch value {
    case .everybody:
        rules = [.inputPrivacyValueAllowAll]
    case .contacts:
        rules = [.inputPrivacyValueAllowContacts, .inputPrivacyValueDisallowAll]
    case .nobody:
        rules = [.inputPrivacyValueDisallowAll]
    }
    return account.network.request(Api.functions.account.setPrivacy(key: .inputPrivacyKeyAddedByPhone, rules: rules))
    |> retryRequest
    |> ignoreValues
}
