import Foundation
import SwiftSignalKit

/// OwpenGram: chat themes and wallpapers are app-wide, as in stock Telegram, but theme lists and wallpaper galleries
/// come from the active account's server.
///
/// - Built-in default: both defaults are bundled. With an official Telegram account active, pickers, galleries,
///   previews and "default" use Telegram's stock wallpaper (green doodles); with a self-hosted account they use the
///   OwpenGram grid (Daylight grid / Night grid). `SharedAccountContext` reports the active account; the
///   presentation data is recomputed when the default changes (`TelegramPresentationData.updatedPresentationData`).
/// - Applied cloud theme: app-wide, but its id belongs to the server it came from. Only accounts on that server
///   install or refresh it (`ThemeUpdateManager`, `managedThemesUpdates`, `synchronizeCloudThemeOnce`); another
///   server does not know the id or would answer with its own theme.
public enum OwpengramThemeDefaults {
    private struct State {
        var grid: Bool
        var activeScope: String?
    }

    private static let gridDefaultsKey = "owpengram.themeDefaults.grid"
    private static let scopeDefaultsKey = "owpengram.themeDefaults.scope"
    private static let ownersDefaultsKey = "owpengram.cloudThemeOwners"
    /// Until the active account is known, the last one's (a fresh install: OwpenGram's, the first server in the picker),
    /// so a launch on a Telegram account does not show the grid first.
    private static let initialGrid: Bool = (UserDefaults.standard.object(forKey: gridDefaultsKey) as? Bool) ?? true
    private static let state = Atomic<State>(value: State(grid: initialGrid, activeScope: UserDefaults.standard.string(forKey: scopeDefaultsKey)))
    private static let gridPromise = ValuePromise<Bool>(initialGrid, ignoreRepeated: true)
    private static let ownersLimit = 16

    /// Whether the built-in default is the OwpenGram grid (self-hosted active account) or Telegram's.
    public static var grid: Bool {
        return self.state.with { $0.grid }
    }

    /// Fires when `grid` changes.
    public static var gridUpdates: Signal<Bool, NoError> {
        return self.gridPromise.get()
    }

    /// The active account changed: the primary account, or the account being signed in when there is none.
    /// An authorized account with no server file predates server selection (= Telegram); a fresh one that has not
    /// picked a server yet gets OwpenGram's default, the first server in the picker.
    public static func setActiveAccount(basePath: String?, authorized: Bool) {
        var grid = true
        var scope: String?
        if let basePath {
            if let server = OwpengramServers.server(accountBasePath: basePath) {
                scope = server.scopeKey
            } else if authorized || OwpengramServers.hasBinding(accountBasePath: basePath) {
                grid = false
                scope = ""
            } else {
                scope = nil
            }
        }
        let _ = self.state.modify { current in
            var current = current
            current.grid = grid
            if let scope {
                current.activeScope = scope
            }
            return current
        }
        UserDefaults.standard.set(grid, forKey: self.gridDefaultsKey)
        if let scope {
            UserDefaults.standard.set(scope, forKey: self.scopeDefaultsKey)
        }
        self.gridPromise.set(grid)
    }

    /// The cloud theme `id` was applied from the account at `basePath` (`applyTheme`).
    public static func setCloudThemeOwner(id: Int64, accountBasePath basePath: String) {
        self.storeOwner(id: id, scope: OwpengramServers.scopeKey(accountBasePath: basePath))
    }

    /// Whether the account at `basePath` may install or refresh the app-wide cloud theme `id`. A theme applied before
    /// owners were recorded belongs to the active (or last active) account's server when first asked.
    public static func ownsCloudTheme(id: Int64, accountBasePath basePath: String) -> Bool {
        if id == 0 {
            return true
        }
        let scope = OwpengramServers.scopeKey(accountBasePath: basePath)
        if let owner = self.owners()["\(id)"] {
            return owner == scope
        }
        guard let activeScope = self.state.with({ $0.activeScope }) else {
            return true
        }
        self.storeOwner(id: id, scope: activeScope)
        return activeScope == scope
    }

    private static func owners() -> [String: String] {
        return (UserDefaults.standard.dictionary(forKey: self.ownersDefaultsKey) as? [String: String]) ?? [:]
    }

    private static func storeOwner(id: Int64, scope: String) {
        var owners = self.owners()
        if owners["\(id)"] == nil && owners.count >= self.ownersLimit {
            owners.removeAll()
        }
        owners["\(id)"] = scope
        UserDefaults.standard.set(owners, forKey: self.ownersDefaultsKey)
    }
}
