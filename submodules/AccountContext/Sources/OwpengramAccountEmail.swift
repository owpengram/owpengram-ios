import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

// OwpenGram: on an email-signup server (app config email_signup_enabled) an account's phone is a
// random display number made for it (prefix email_signup_phone_prefixes, "888" by default). The
// own account's login email comes in owpengram_account_email: it is shown instead of the number,
// other people's numbers are not shown, and nothing offers to change the number.

/// The own account's signup email, if its server sent one.
public func owpengramAccountEmail(context: AccountContext) -> String? {
    if let data = context.currentAppConfiguration.with({ $0 }).data, let email = data["owpengram_account_email"] as? String, !email.isEmpty {
        return email
    }
    return nil
}

/// Whether `phone` is an email-signup stand-in number on this account's server.
public func owpengramIsEmailSignupStandInPhone(context: AccountContext, phone: String) -> Bool {
    guard let data = context.currentAppConfiguration.with({ $0 }).data, let enabled = data["email_signup_enabled"] as? Bool, enabled else {
        return false
    }
    let prefixes = (data["email_signup_phone_prefixes"] as? [String]) ?? ["888"]
    let digits = phone.filter { $0.isASCII && $0.isNumber }
    return prefixes.contains(where: { !$0.isEmpty && digits.hasPrefix($0) })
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
