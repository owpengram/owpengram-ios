import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

// OwpenGram: on an email-signup server (app config owpengram_identity "email", or email_signup_enabled
// when the server is older) an account's phone is a random display number made for it (prefix
// email_signup_phone_prefixes, "888" by default). The own account's login email comes in
// owpengram_account_email: it is shown instead of the number, other people's numbers are not shown,
// and nothing offers to change the number. The number never leaves the app (phonebook, CallKit, Siri,
// QR, shared contacts): release/EMAIL_IDENTITY_CONTRACT.md. Official Telegram accounts and phone
// servers stay stock.

/// What identifies a person on this account's server. Official Telegram is always `.phone`.
public func owpengramIdentityKind(context: AccountContext) -> OwpengramIdentityKind {
    if context.owpengramProductBrand == nil {
        return .phone
    }
    return OwpengramIdentity.kind(appConfiguration: context.currentAppConfiguration.with { $0 })
}

/// Whether this account's server identifies people by email.
public func owpengramIsEmailServer(context: AccountContext) -> Bool {
    return owpengramIdentityKind(context: context) == .email
}

/// Whether this account's server's numbers are stand-ins (an email server, or a later non-phone kind):
/// numbers are never written to the phonebook, given to CallKit or Siri, or shared.
public func owpengramHidesPhoneNumbers(context: AccountContext) -> Bool {
    return owpengramIdentityKind(context: context).hidesPhoneNumbers
}

/// The own account's signup email, if its server sent one.
public func owpengramAccountEmail(context: AccountContext) -> String? {
    if let data = context.currentAppConfiguration.with({ $0 }).data, let email = data["owpengram_account_email"] as? String, !email.isEmpty {
        return email
    }
    return nil
}

/// Whether `phone` is an email-signup stand-in number on this account's server.
public func owpengramIsEmailSignupStandInPhone(context: AccountContext, phone: String) -> Bool {
    if context.owpengramProductBrand == nil {
        return false
    }
    return OwpengramIdentity.isStandInPhone(phone, appConfiguration: context.currentAppConfiguration.with { $0 })
}

/// Whether the own account is an email identity: it has a login email and its number (when known)
/// is only a stand-in for it, so the number is never offered for change.
public func owpengramOwnEmailIdentity(context: AccountContext, phone: String?) -> Bool {
    guard owpengramAccountEmail(context: context) != nil else {
        return false
    }
    guard let phone else {
        return true
    }
    return owpengramIsEmailSignupStandInPhone(context: context, phone: phone)
}

/// A user's title where stock falls back to the number (a non-contact's chat title, a nameless user): on an
/// email-signup server never the stand-in, but `title` (the name), else the email the phone carries (contract v2),
/// else @username, else "Unknown user".
public func owpengramTitleWithoutStandInPhone(context: AccountContext, user: TelegramUser, title: String, strings: PresentationStrings) -> String {
    guard title.isEmpty, let phone = user.phone, owpengramIsEmailSignupStandInPhone(context: context, phone: phone) else {
        return title
    }
    // Contract v2: where stock falls back to the number, a user whose phone carries an email gets the email.
    if let email = owpengramPeerEmail(context: context, phone: phone) {
        return email
    }
    if let username = user.addressName, !username.isEmpty {
        return "@\(username)"
    }
    return strings.Notification_StarsGift_UnknownUser
}

/// A contact card without the stand-in numbers of this account's server (and, there, without blanked ones).
public func owpengramContactDataWithoutStandInPhones(context: AccountContext, contactData: DeviceContactExtendedData) -> DeviceContactExtendedData {
    let hidesPhoneNumbers = owpengramHidesPhoneNumbers(context: context)
    let phoneNumbers = contactData.basicData.phoneNumbers.filter { phoneNumber in
        if hidesPhoneNumbers && phoneNumber.value.trimmingCharacters(in: .whitespaces).isEmpty {
            return false
        }
        return !owpengramIsEmailSignupStandInPhone(context: context, phone: phoneNumber.value)
    }
    if phoneNumbers.count == contactData.basicData.phoneNumbers.count {
        return contactData
    }
    return DeviceContactExtendedData(basicData: DeviceContactBasicData(firstName: contactData.basicData.firstName, lastName: contactData.basicData.lastName, phoneNumbers: phoneNumbers), middleName: contactData.middleName, prefix: contactData.prefix, suffix: contactData.suffix, organization: contactData.organization, jobTitle: contactData.jobTitle, department: contactData.department, emailAddresses: contactData.emailAddresses, urls: contactData.urls, addresses: contactData.addresses, birthdayDate: contactData.birthdayDate, socialProfiles: contactData.socialProfiles, instantMessagingProfiles: contactData.instantMessagingProfiles, note: contactData.note)
}

/// The login encoding of an email typed to find someone (`OwpengramServers.encodeEmailSignupPhone`, the
/// server's `domain.EncodeEmailPhone`): nil when it is not an address the encoding supports.
public func owpengramEncodedEmailLookup(_ email: String) -> String? {
    let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let at = trimmed.firstIndex(of: "@"), at != trimmed.startIndex, trimmed.index(after: at) != trimmed.endIndex, trimmed.filter({ $0 == "@" }).count == 1 else {
        return nil
    }
    return OwpengramServers.encodeEmailSignupPhone(trimmed)
}

// MARK: - Contract v2: another user's email travels in user.phone

/// The email another user's `phone` carries on this account's server (contract v2: `user.phone` is
/// `EncodeEmailPhone(email)`, decoded first), nil for an empty value, a digits-only stand-in or a real number.
/// Official Telegram accounts and phone servers: always nil.
public func owpengramPeerEmail(context: AccountContext, phone: String?) -> String? {
    guard context.owpengramProductBrand != nil, let phone, !phone.isEmpty else {
        return nil
    }
    return OwpengramIdentity.decodedEmail(phone: phone, appConfiguration: context.currentAppConfiguration.with { $0 })
}

/// Whether a contact search `query` matches the email `peer` carries: a prefix of the address, or any part of it
/// once the query has three characters or an "@".
public func owpengramPeerEmailMatches(context: AccountContext, peer: EnginePeer, query: String) -> Bool {
    guard case let .user(user) = peer, let email = owpengramPeerEmail(context: context, phone: user.phone) else {
        return false
    }
    let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if normalizedQuery.isEmpty {
        return false
    }
    if email.hasPrefix(normalizedQuery) {
        return true
    }
    if normalizedQuery.count >= 3 || normalizedQuery.contains("@") {
        return email.contains(normalizedQuery)
    }
    return false
}

/// The contacts whose email matches `query` (local search on an email server matches the name, the username and the
/// decoded email; Postbox's index covers the first two). Empty elsewhere.
public func owpengramContactsMatchingEmail(context: AccountContext, query: String) -> Signal<[EnginePeer], NoError> {
    guard owpengramIsEmailServer(context: context), !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return .single([])
    }
    return context.engine.data.get(TelegramEngine.EngineData.Item.Contacts.List(includePresences: false))
    |> map { contactList -> [EnginePeer] in
        return contactList.peers.filter { owpengramPeerEmailMatches(context: context, peer: $0, query: query) }
    }
}

/// A full email typed into a search on an email server asks the server for that person (contacts.resolvePhone with
/// the login encoding); nil elsewhere, for anything that is not a full address, and when nobody is found.
public func owpengramResolveEmailQuery(context: AccountContext, query: String) -> Signal<EnginePeer?, NoError> {
    guard owpengramIsEmailServer(context: context) else {
        return .single(nil)
    }
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let at = trimmed.firstIndex(of: "@"), trimmed[trimmed.index(after: at)...].contains("."), !trimmed.hasSuffix("."), let encoded = owpengramEncodedEmailLookup(trimmed) else {
        return .single(nil)
    }
    return context.engine.peers.resolvePeerByPhone(phone: encoded, ageLimit: 60)
    |> map { peer -> EnginePeer? in
        if let peer, case .user = peer, peer.id != context.account.peerId {
            return peer
        }
        return nil
    }
}

/// Whether a contact picker that stock limits to "contacts with a phone" lists `peer`: on a server whose numbers are
/// stand-ins every contact (one whose email is private is listed too, so nobody seems to vanish, and picking them
/// explains there is nothing to share: `owpengramContactsWithPrivateEmail`); elsewhere, as stock, those with a number.
public func owpengramContactIsShareable(context: AccountContext, peer: EnginePeer) -> Bool {
    guard case let .user(user) = peer else {
        return true
    }
    if owpengramHidesPhoneNumbers(context: context) {
        return true
    }
    return !(user.phone ?? "").isEmpty
}

/// The picked contacts that can't be shared on a server whose numbers are stand-ins: their email is private (the
/// viewer gets phone "" or a stand-in), so a vCard would be empty. Empty elsewhere.
public func owpengramContactsWithPrivateEmail(context: AccountContext, peers: [ContactListPeer]) -> [TelegramUser] {
    guard owpengramHidesPhoneNumbers(context: context) else {
        return []
    }
    var result: [TelegramUser] = []
    for peer in peers {
        if case let .peer(peer, _, _) = peer, case let .user(user) = peer, owpengramPeerEmail(context: context, phone: user.phone) == nil {
            result.append(user)
        }
    }
    return result
}

/// Drops the contacts with a private email from a share selection (`owpengramContactsWithPrivateEmail`) and, if
/// there were any, shows "<Name> keeps their email private, so there is nothing to share." through `present`.
/// Returns what is left to send.
public func owpengramFilterContactsWithPrivateEmail(context: AccountContext, peers: [ContactListPeer], present: (String) -> Void) -> [ContactListPeer] {
    let privateUsers = owpengramContactsWithPrivateEmail(context: context, peers: peers)
    if privateUsers.isEmpty {
        return peers
    }
    let privateIds = Set(privateUsers.map(\.id))
    let names = privateUsers.map { user -> String in
        let name = [user.firstName ?? "", user.lastName ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        if name.isEmpty, let username = user.addressName, !username.isEmpty {
            return "@\(username)"
        }
        return name
    }
    present(OwpengramEmailIdentityStrings.emailPrivateNothingToShare(names: names))
    return peers.filter { peer in
        if case let .peer(peer, _, _) = peer {
            return !privateIds.contains(peer.id)
        }
        return true
    }
}

/// A shared contact for a user whose phone carries an email (contract v2): `phone_number` "" and a vCard with EMAIL.
public func owpengramEmailContactMedia(context: AccountContext, user: TelegramUser) -> TelegramMediaContact? {
    guard let email = owpengramPeerEmail(context: context, phone: user.phone) else {
        return nil
    }
    let contactData = DeviceContactExtendedData(basicData: DeviceContactBasicData(firstName: user.firstName ?? "", lastName: user.lastName ?? "", phoneNumbers: []), middleName: "", prefix: "", suffix: "", organization: "", jobTitle: "", department: "", emailAddresses: [DeviceContactEmailAddressData(label: "_$!<Other>!$_", value: email)], urls: [], addresses: [], birthdayDate: nil, socialProfiles: [], instantMessagingProfiles: [], note: "")
    return TelegramMediaContact(firstName: user.firstName ?? "", lastName: user.lastName ?? "", phoneNumber: "", peerId: user.id, vCardData: contactData.serializedVCard())
}

/// Whether a picked contact carries an email (contract v2): such a selection is sent as vCards with EMAIL, without
/// the stock flow that matches a number against the phonebook.
public func owpengramContactSelectionCarriesEmail(context: AccountContext, peers: [ContactListPeer]) -> Bool {
    return peers.contains(where: { peer in
        if case let .peer(peer, _, _) = peer, case let .user(user) = peer {
            return owpengramPeerEmail(context: context, phone: user.phone) != nil
        }
        return false
    })
}

// MARK: - Strings (English only, as every OwpenGram string)

public enum OwpengramEmailIdentityStrings {
    public static let email = "Email"
    public static let emailNotFound = "No account with this email, or they don't allow being found by email."
    public static let emailFound = "This email belongs to an account on this server."
    public static let emailIsContact = "This person is already in your contacts. [View >]()"
    /// Privacy and Security row and screen title for privacyKeyAddedByPhone on an email server.
    public static let findMeByEmailRow = "Find Me by Email"
    public static let findMeByEmailTitle = "WHO CAN FIND ME BY MY EMAIL"
    public static let findMeByEmailInfo = "Who can find you by searching your full email address."
    public static let whoCanSeeMyEmailTitle = "WHO CAN SEE MY EMAIL"
    public static let shareOwnEmailTitle = "Share Your Email"

    /// "Share your email name@example.com with <peer>?"
    public static func shareOwnEmailText(email: String, peerTitle: String) -> String {
        if peerTitle.isEmpty {
            return "Share your email \(email)?"
        }
        return "Share your email \(email) with \(peerTitle)?"
    }

    /// Picking a contact whose email is private on an email server (the same words as Android's
    /// OwpgContactEmailPrivate): "<Name> keeps their email private, so there is nothing to share."
    public static func emailPrivateNothingToShare(names: [String]) -> String {
        let named = names.filter { !$0.isEmpty }
        if named.isEmpty {
            return "This person keeps their email private, so there is nothing to share."
        }
        if named.count == 1 {
            return "\(named[0]) keeps their email private, so there is nothing to share."
        }
        return "\(named.joined(separator: ", ")) keep their emails private, so there is nothing to share for them."
    }

    /// The OwpenGram Login approval prompt's share option.
    public static func shareMyEmail(email: String) -> String {
        return "Share my email (\(email))"
    }
}
