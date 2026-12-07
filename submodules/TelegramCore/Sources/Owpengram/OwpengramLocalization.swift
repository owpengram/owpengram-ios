import Foundation
import Postbox
import SwiftSignalKit

/// Per-server cloud langpack, as on desktop and Android.
///
/// A self-hosted server's langpack rebrands "Telegram" (OwpenGram's says
/// "OwpenGram Premium"), but the localization is one value shared by every
/// account. So only the active account may update it, and becoming active on
/// another server than the one the stored pack came from reloads the whole
/// pack from the new server (version 0 → a full langpack.getDifference).
public enum OwpengramLocalization {
    private static let activePostbox = Atomic<ObjectIdentifier?>(value: nil)
    private static let appliedScopeDefaultsKey = "owpengram.localization.serverScope"

    /// Whether this account may write the shared localization. Before the app
    /// picks an active account (and in extensions) every account may.
    static func mayUpdate(postbox: Postbox) -> Bool {
        guard let active = self.activePostbox.with({ $0 }) else {
            return true
        }
        return active == ObjectIdentifier(postbox)
    }

    public static func accountBecameActive(_ account: Account, accountManager: AccountManager<TelegramAccountManagerTypes>) {
        let _ = self.activePostbox.swap(ObjectIdentifier(account.postbox))

        let scope = OwpengramServers.scopeKey(accountBasePath: account.basePath)
        let defaults = UserDefaults.standard
        if defaults.string(forKey: self.appliedScopeDefaultsKey) == scope {
            return
        }
        // Recorded before the reload finishes: a failed sync stays queued in the
        // account's operation log and retries by itself.
        defaults.set(scope, forKey: self.appliedScopeDefaultsKey)

        let postbox = account.postbox
        let _ = (accountManager.transaction { transaction -> Void in
            transaction.updateSharedData(SharedDataKeys.localizationSettings, { entry in
                guard let current = entry?.get(LocalizationSettings.self) else {
                    return entry
                }
                func emptied(_ component: LocalizationComponent) -> LocalizationComponent {
                    return LocalizationComponent(languageCode: component.languageCode, localizedName: component.localizedName, localization: Localization(version: 0, entries: []), customPluralizationCode: component.customPluralizationCode)
                }
                return PreferencesEntry(LocalizationSettings(primaryComponent: emptied(current.primaryComponent), secondaryComponent: current.secondaryComponent.map(emptied)))
            })
        }
        |> mapToSignal { _ -> Signal<Void, NoError> in
            return postbox.transaction { transaction -> Void in
                addSynchronizeLocalizationUpdatesOperation(transaction: transaction)
            }
        }).start()
    }
}
