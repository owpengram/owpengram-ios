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
/// email-signup server never the stand-in, but `title` (the name), else @username, else "Unknown user".
public func owpengramTitleWithoutStandInPhone(context: AccountContext, user: TelegramUser, title: String, strings: PresentationStrings) -> String {
    guard title.isEmpty, let phone = user.phone, owpengramIsEmailSignupStandInPhone(context: context, phone: phone) else {
        return title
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

// MARK: - Strings (English only, as every OwpenGram string)

public enum OwpengramEmailIdentityStrings {
    public static let email = "Email"
    public static let emailNotFound = "No account with this email, or they don't allow being found by email."
    public static let emailFound = "This email belongs to an account on this server."
    public static let emailIsContact = "This person is already in your contacts. [View >]()"
    public static let findMeByEmailTitle = "WHO CAN FIND ME BY MY EMAIL"
    public static let findMeByEmailInfo = "People who know your email can find you on this server only if they are allowed above."
    public static let findMeByEmailRow = "Find Me by Email"
    public static let shareOwnEmailTitle = "Share Your Email"

    /// "Share your email name@example.com with <peer>?"
    public static func shareOwnEmailText(email: String, peerTitle: String) -> String {
        if peerTitle.isEmpty {
            return "Share your email \(email)?"
        }
        return "Share your email \(email) with \(peerTitle)?"
    }

    /// The OwpenGram Login approval prompt's share option.
    public static func shareMyEmail(email: String) -> String {
        return "Share my email (\(email))"
    }
}
