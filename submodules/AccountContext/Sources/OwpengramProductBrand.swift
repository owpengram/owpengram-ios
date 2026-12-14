import Foundation
import TelegramCore

// OwpenGram: "Telegram Premium" / "Telegram Stars" are named after the account's server on every server but
// Telegram ("OwpenGram Premium", "OwpenGram Stars"). Telegram accounts keep the stock strings.
public extension AccountContext {
    /// The name the paid products carry on this account's server: nil on Telegram.
    var owpengramProductBrand: String? {
        return OwpengramServers.productBrandName(accountBasePath: self.account.basePath)
    }

    /// `text` with "Telegram Premium" / "Telegram Stars" renamed after this account's server.
    func owpengramBranded(_ text: String) -> String {
        return OwpengramServers.brandProductNames(text, accountBasePath: self.account.basePath)
    }
}
