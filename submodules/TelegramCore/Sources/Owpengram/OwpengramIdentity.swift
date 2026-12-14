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

    /// Whether `phone` is a stand-in number on a server with this app config: the server's numbers are
    /// stand-ins and the number has one of its prefixes.
    public static func isStandInPhone(_ phone: String, appConfiguration: AppConfiguration) -> Bool {
        guard self.kind(appConfiguration: appConfiguration).hidesPhoneNumbers else {
            return false
        }
        return self.hasStandInPrefix(phone, prefixes: self.standInPrefixes(appConfiguration: appConfiguration))
    }
}
