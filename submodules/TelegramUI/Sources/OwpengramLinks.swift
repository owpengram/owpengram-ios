import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

// OwpenGram: link routing between accounts on different servers, the iOS counterpart of desktop
// `Application::openOwpengramUrl` / `TryConvertUrlToLocal` and Android `LaunchActivity` (case "owpg").
//
// - `owpg://<host>/<rest>` opens `<rest>` on the logged-in account whose server owns `<host>` (its `me_url_prefix` host
//   or its server address), switching to it first. `owpg://t.me/<rest>` means official Telegram.
// - `owpg://addserver?host=&port=` opens Add Server, prefilled with the address only.
// - Any other `owpg://<command>` works like `tg://<command>` on the current account (`appSpecificScheme`).
// - In the app, an https link of a self-hosted server opens on the account that owns it, and a t.me link tapped on a
//   self-hosted account opens on a Telegram account (both handed to AppDelegate as `owpg://`).

/// Which logged-in account owns which link hosts. Kept up to date by AppDelegate; read synchronously by link handling.
final class OwpengramLinkHosts {
    struct Entry {
        let accountId: AccountRecordId
        /// nil = official Telegram.
        let server: OwpengramServer?
        let hosts: Set<String>
    }

    static let shared = OwpengramLinkHosts()

    private let lock = NSLock()
    private var entries: [Entry] = []

    func update(_ entries: [Entry]) {
        self.lock.lock()
        self.entries = entries
        self.lock.unlock()
    }

    private var currentEntries: [Entry] {
        self.lock.lock()
        let result = self.entries
        self.lock.unlock()
        return result
    }

    func entry(accountId: AccountRecordId) -> Entry? {
        return self.currentEntries.first(where: { $0.accountId == accountId })
    }

    /// The self-hosted account owning `host`, the preferred one first.
    func owner(host: String, preferring preferredId: AccountRecordId?) -> AccountRecordId? {
        let host = host.lowercased()
        let matching = self.currentEntries.filter { $0.server != nil && $0.hosts.contains(host) }
        if let preferredId, matching.contains(where: { $0.accountId == preferredId }) {
            return preferredId
        }
        return matching.first?.accountId
    }

    func telegramAccount(preferring preferredId: AccountRecordId?) -> AccountRecordId? {
        let matching = self.currentEntries.filter { $0.server == nil }
        if let preferredId, matching.contains(where: { $0.accountId == preferredId }) {
            return preferredId
        }
        return matching.first?.accountId
    }

    /// Link hosts of an account; falls back to its server binding before its config is known.
    func ownHosts(account: Account) -> Set<String> {
        if let entry = self.entry(accountId: account.id) {
            return entry.hosts
        }
        if let server = OwpengramServers.server(accountBasePath: account.basePath) {
            return OwpengramServers.linkHosts(server: server, meUrlPrefix: nil)
        }
        return Set()
    }

    static func entries(accounts: [(AccountRecordId, AccountContext, Int32)]) -> Signal<[Entry], NoError> {
        let signals: [Signal<Entry, NoError>] = accounts.map { id, context, _ in
            let server = OwpengramServers.server(accountBasePath: context.account.basePath)
            return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Configuration.Links())
            |> map { links -> Entry in
                var hosts = Set<String>()
                if let server {
                    hosts = OwpengramServers.linkHosts(server: server, meUrlPrefix: links.meUrlPrefix)
                }
                return Entry(accountId: id, server: server, hosts: hosts)
            }
        }
        return combineLatest(signals)
    }
}

enum OwpengramLink {
    case addServer(host: String?, port: Int32?)
    /// `host` is a server link host, or a t.me host for official Telegram.
    case serverLink(host: String, url: URL)
}

func parseOwpengramLink(_ url: URL) -> OwpengramLink? {
    guard url.scheme?.lowercased() == "owpg", let host = url.host?.lowercased(), !host.isEmpty else {
        return nil
    }
    if host == "addserver" {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var serverHost: String?
        var serverPort: Int32?
        for item in components?.queryItems ?? [] {
            guard let value = item.value?.replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
                continue
            }
            if item.name == "host" {
                serverHost = value
            } else if item.name == "port" {
                serverPort = Int32(value)
            }
        }
        return .addServer(host: serverHost, port: serverPort)
    }
    if OwpengramServers.isServerLinkHost(host) {
        return .serverLink(host: host, url: url)
    }
    return nil
}

enum OwpengramExternalUrlRoute {
    /// Handle as this URL on the current account.
    case rewritten(URL)
    /// Hand over to AppDelegate (which may switch accounts) as this `owpg://` URL.
    case handOff(URL)
}

/// In-app link routing, before the stock handling of `openExternalUrl`.
func owpengramRouteExternalUrl(context: AccountContext, url: URL) -> OwpengramExternalUrlRoute? {
    guard let scheme = url.scheme?.lowercased() else {
        return nil
    }
    if scheme == "owpg" {
        if parseOwpengramLink(url) != nil {
            return .handOff(url)
        }
        return nil
    }
    guard scheme == "http" || scheme == "https", let host = url.host?.lowercased() else {
        return nil
    }
    let registry = OwpengramLinkHosts.shared
    let ownHosts = registry.ownHosts(account: context.account)
    if OwpengramServers.isServerWebPage(url) && (ownHosts.contains(host) || registry.owner(host: host, preferring: nil) != nil) {
        // The server's own web page (terms, checkout, mini apps): the browser opens it.
        return nil
    }
    if ownHosts.contains(host) {
        if let rewritten = OwpengramServers.telegramMeUrl(fromServerUrl: url) {
            return .rewritten(rewritten)
        }
        return nil
    }
    if registry.owner(host: host, preferring: nil) != nil {
        if let owpgUrl = OwpengramServers.owpgUrl(fromServerUrl: url) {
            return .handOff(owpgUrl)
        }
        return nil
    }
    let isSelfHosted = OwpengramServers.server(accountBasePath: context.account.basePath) != nil
    if isSelfHosted && OwpengramServers.telegramMeHosts.contains(host) {
        if let owpgUrl = OwpengramServers.owpgUrl(fromServerUrl: url) {
            return .handOff(owpgUrl)
        }
    }
    return nil
}
