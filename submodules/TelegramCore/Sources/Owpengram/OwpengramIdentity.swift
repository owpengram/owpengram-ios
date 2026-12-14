import Foundation

/// What identifies a person on an account's server (release/EMAIL_IDENTITY_CONTRACT.md).
///
/// On an email server the email is the identity and the account's number is only an MTProto stand-in
/// (`email_signup_phone_prefixes`, "888" by default) that never leaves the app. A phone server, and
/// official Telegram, are stock.
public enum OwpengramIdentityKind: Equatable {
    case phone
    case email
    /// A kind this build does not know yet ("login", "mnemonic"): numbers are stand-ins as on email servers.
    case other(String)

    /// Whether the server's numbers are stand-ins that are never shown, written or shared.
    public var hidesPhoneNumbers: Bool {
        if case .phone = self {
            return false
        }
        return true
    }
}

public enum OwpengramIdentity {
    /// The default prefix of stand-in numbers (the server's `domain.EncodeEmailPhone`).
    public static let defaultStandInPrefixes: [String] = ["888"]

    /// The server's identity kind from help.getAppConfig: `owpengram_identity`, else `email_signup_enabled`
    /// (true is "email"), else "phone".
    public static func kind(appConfiguration: AppConfiguration) -> OwpengramIdentityKind {
        guard let data = appConfiguration.data else {
            return .phone
        }
        if let value = data["owpengram_identity"] as? String, !value.isEmpty {
            switch value.lowercased() {
            case "phone":
                return .phone
            case "email":
                return .email
            default:
                return .other(value.lowercased())
            }
        }
        if let enabled = data["email_signup_enabled"] as? Bool, enabled {
            return .email
        }
        return .phone
    }

    /// The prefixes of the server's stand-in numbers.
    public static func standInPrefixes(appConfiguration: AppConfiguration) -> [String] {
        if let data = appConfiguration.data, let prefixes = data["email_signup_phone_prefixes"] as? [String] {
            let filtered = prefixes.filter { !$0.isEmpty }
            if !filtered.isEmpty {
                return filtered
            }
        }
        return self.defaultStandInPrefixes
    }

    /// Whether `phone`'s digits start with one of `prefixes`.
    public static func hasStandInPrefix(_ phone: String, prefixes: [String]) -> Bool {
        let digits = phone.filter { $0.isASCII && $0.isNumber }
        if digits.isEmpty {
            return false
        }
        return prefixes.contains(where: { !$0.isEmpty && digits.hasPrefix($0) })
    }

    /// The email address `phone` carries (contract v2: a peer's email reaches the client as
    /// `user.phone = EncodeEmailPhone(email)`), or nil when it is a digits-only stand-in or a real number.
    /// Decode first: a value with a stand-in prefix and at least one letter that decodes to an address with
    /// exactly one "@" is an email.
    public static func decodedEmail(phone: String) -> String? {
        var value = phone.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("+") {
            value.removeFirst()
        }
        guard value.contains(where: { $0 >= "a" && $0 <= "z" }) else {
            return nil
        }
        guard let email = OwpengramServers.decodeEmailSignupPhone(value) else {
            return nil
        }
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            return nil
        }
        return email
    }

    /// `decodedEmail(phone:)` on a server whose numbers are stand-ins and whose prefixes `phone` has.
    public static func decodedEmail(phone: String, appConfiguration: AppConfiguration) -> String? {
        guard self.kind(appConfiguration: appConfiguration).hidesPhoneNumbers else {
            return nil
        }
        guard self.hasStandInPrefix(phone, prefixes: self.standInPrefixes(appConfiguration: appConfiguration)) else {
            return nil
        }
        return self.decodedEmail(phone: phone)
    }

    /// Whether `phone` is a stand-in number on a server with this app config: the server's numbers are
    /// stand-ins and the number has one of its prefixes. An encoded email (`decodedEmail`) has the prefix too:
    /// it is never shown, dialled or exported as a number either; callers that show the email decode it first.
    public static func isStandInPhone(_ phone: String, appConfiguration: AppConfiguration) -> Bool {
        guard self.kind(appConfiguration: appConfiguration).hidesPhoneNumbers else {
            return false
        }
        return self.hasStandInPrefix(phone, prefixes: self.standInPrefixes(appConfiguration: appConfiguration))
    }
}
