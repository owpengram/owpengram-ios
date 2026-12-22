import Foundation
import Postbox

// OwpenGram: per-account server selection ("multiserver"), the iOS counterpart of
// desktop `owpengram/owpengram_servers.cpp` and Android `owpengram/OwpengramServers.java`.
//
// Model:
// - Built-in servers: official Telegram (stock multi-DC network) and OwpenGram (our server).
// - Custom servers the user added, kept in `<rootPath>/owpengram_servers.json` (shared by all accounts).
// - Each account folder `<rootPath>/account-<id>/` holds `owpengram_server.json`, a full copy of the server
//   it was created for. No file (old installs, accounts made before this existed) = official Telegram.
//   Keeping a full copy per account means the network never needs the shared list, works the same in app
//   extensions, and disappears together with the account folder on logout.
//
// A self-hosted ("single-server") backend is one machine that still hands out dc_id 1..5, so every DC id is
// aliased to its host:port and locked against help.getConfig (`MTApiEnvironment.datacenterAddressOverrides`),
// its own RSA key replaces Telegram's (`MTContext.customServerPublicKeys`), and OwpenGram's real Telegram
// api_id/api_hash are never sent to it (placeholder credentials instead).

public struct OwpengramServer: Codable, Equatable {
    public var id: String
    public var name: String
    public var host: String
    public var port: Int32
    public var serverDescription: String
    public var rsaPublicKey: String
    public var isTelegram: Bool
    public var mainDcId: Int32

    public init(id: String, name: String, host: String, port: Int32, serverDescription: String = "", rsaPublicKey: String = "", isTelegram: Bool = false, mainDcId: Int32 = 0) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.serverDescription = serverDescription
        self.rsaPublicKey = rsaPublicKey
        self.isTelegram = isTelegram
        self.mainDcId = mainDcId
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case host
        case port
        case serverDescription = "description"
        case rsaPublicKey
        case isTelegram
        case mainDcId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        self.port = try container.decodeIfPresent(Int32.self, forKey: .port) ?? 0
        self.serverDescription = try container.decodeIfPresent(String.self, forKey: .serverDescription) ?? ""
        self.rsaPublicKey = try container.decodeIfPresent(String.self, forKey: .rsaPublicKey) ?? ""
        self.isTelegram = try container.decodeIfPresent(Bool.self, forKey: .isTelegram) ?? false
        self.mainDcId = try container.decodeIfPresent(Int32.self, forKey: .mainDcId) ?? 0
    }

    public var isBuiltIn: Bool {
        return self.id == OwpengramServers.telegramServerId || self.id == OwpengramServers.owpengramServerId
    }

    /// Home DC for a new account on this server.
    public var effectiveMainDcId: Int32 {
        if self.mainDcId > 0 {
            return self.mainDcId
        }
        return self.isTelegram ? 2 : 1
    }

    /// The RSA key used for the handshake: the server's own, or the shared OwpenGram key.
    public var effectiveRsaPublicKey: String {
        if self.isTelegram {
            return ""
        }
        let trimmed = self.rsaPublicKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? OwpengramServers.owpengramRsaPublicKey : trimmed
    }

    /// Identity of the backend for per-server data: "" for Telegram, else the lower-cased host.
    /// Host, not id: the same backend added twice under two ids is still one backend.
    public var scopeKey: String {
        return self.isTelegram ? "" : self.host.lowercased()
    }
}

public enum OwpengramServers {
    /// OwpenGram release this build belongs to, shown next to the app version
    /// in Settings ("13.5_O11", like Android). Bump on every O-release.
    public static let release = "O11"

    public static let telegramServerId = "telegram"
    public static let owpengramServerId = "official"

    static let defaultHost = "57.128.193.50"
    static let defaultPort: Int32 = 2398

    /// Placeholder client credentials for self-hosted servers. Our server does not validate api_hash and
    /// takes api_id only as weak evidence of the client type (8 = Telegram iOS).
    public static let selfHostedApiId: Int32 = 8
    public static let selfHostedApiHash = "00000000000000000000000000000000"

    static let owpengramRsaPublicKey = "-----BEGIN RSA PUBLIC KEY-----\n" +
        "MIIBCgKCAQEAxUi0fsjiop7kTI+c+ATHwIs+XPcircj9WL/tNASH45/phiIvxhPU\n" +
        "z4T6OgUfDVpQEC8SWCuq77aZAhnpZ0rfQ+h6vEv7X970wIAPT/hbyzekyWEFmH5Q\n" +
        "RxSPrOMKF/V0wuTOVJcoHZW5r5cK7xsVe/otdYdOgt67kITS7pqoO1BlstRuOEHL\n" +
        "jhaJ/40dXocrWpDQlJP2TZFwk5JF1Pbx/2mLr/asQapc/qbQP82b+iDLW8QIBT0f\n" +
        "+xi4Js4k7Qo9kZSuUHUCDzmJt6Z0USBxxp/tSZRVjWRaT9ORDrdyfb/mKFSt9BtC\n" +
        "B5VRJ1e0q7P/9/w21T0p9uV3eNXhnPnLFQIDAQAB\n" +
        "-----END RSA PUBLIC KEY-----"

    public static var telegram: OwpengramServer {
        return OwpengramServer(
            id: telegramServerId,
            name: "Telegram",
            host: "149.154.167.51",
            port: 443,
            serverDescription: "Official Telegram cloud. Sign in with your Telegram account.",
            rsaPublicKey: "",
            isTelegram: true,
            mainDcId: 2
        )
    }

    public static var owpengram: OwpengramServer {
        return OwpengramServer(
            id: owpengramServerId,
            name: "OwpenGram",
            host: defaultHost,
            port: defaultPort,
            serverDescription: "The public OwpenGram server.",
            rsaPublicKey: owpengramRsaPublicKey,
            isTelegram: false,
            mainDcId: 1
        )
    }

    // MARK: - Per-account binding

    private static let accountServerFileName = "owpengram_server.json"
    private static let customServersFileName = "owpengram_servers.json"

    private static func accountFolderPath(rootPath: String, id: AccountRecordId) -> String {
        return "\(rootPath)/\(accountRecordIdPathName(id))"
    }

    /// The server an account (its folder `basePath`) was created for. nil = official Telegram.
    public static func server(accountBasePath basePath: String) -> OwpengramServer? {
        let path = basePath + "/" + accountServerFileName
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return nil
        }
        guard let server = try? JSONDecoder().decode(OwpengramServer.self, from: data) else {
            return nil
        }
        if server.isTelegram {
            return nil
        }
        if server.host.isEmpty || server.port <= 0 {
            return nil
        }
        return server
    }

    public static func server(rootPath: String, id: AccountRecordId) -> OwpengramServer? {
        return server(accountBasePath: accountFolderPath(rootPath: rootPath, id: id))
    }

    /// Binds an account record to a server. Must be written before the record's network is created.
    public static func setServer(_ server: OwpengramServer, rootPath: String, id: AccountRecordId) {
        let folder = accountFolderPath(rootPath: rootPath, id: id)
        let _ = try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
        let path = folder + "/" + accountServerFileName
        if let data = try? JSONEncoder().encode(server) {
            let _ = try? data.write(to: URL(fileURLWithPath: path), options: [.atomic])
        }
        invalidateProductBrandCache()
    }

    /// Whether the user already picked a server (Telegram included) for this account folder.
    public static func hasBinding(accountBasePath basePath: String) -> Bool {
        return FileManager.default.fileExists(atPath: basePath + "/" + accountServerFileName)
    }

    /// A login record whose server is not picked yet (fresh install, Add Account, after the last logout) makes no
    /// connection at all: its network would be Telegram's stock one (seed DCs, key prefetch, backup-address DoH,
    /// help.getConfig, langpack). Picking a server creates a new record bound to it, so only that server is contacted
    /// (desktop `HoldNextInstanceNetwork`, Android `setNetworkHeld`). Signed-in accounts are never held.
    public static func holdsNetworkBeforePick(accountBasePath basePath: String) -> Bool {
        return !hasBinding(accountBasePath: basePath)
    }

    /// Forgets the picked server, so the login flow asks again (Back from the first account's phone entry).
    public static func clearBinding(accountBasePath basePath: String) {
        let _ = try? FileManager.default.removeItem(atPath: basePath + "/" + accountServerFileName)
        invalidateProductBrandCache()
    }

    /// "" for Telegram, else the lower-cased server host.
    public static func scopeKey(accountBasePath basePath: String) -> String {
        return server(accountBasePath: basePath)?.scopeKey ?? ""
    }

    // MARK: - Paid product names

    // "Telegram Premium" / "Telegram Stars" are Telegram's products. On any other server the UI names them after
    // that server ("OwpenGram Premium", "OwpenGram Stars"); Telegram accounts keep the stock strings.
    // Screens ask on every layout pass, so the name is cached per account folder; binding changes drop the cache.

    private static let productBrandLock = NSLock()
    private static var productBrandCache: [String: String] = [:]

    private static func invalidateProductBrandCache() {
        productBrandLock.lock()
        productBrandCache.removeAll()
        productBrandLock.unlock()
    }

    /// The name the paid products carry on this account's server: nil on Telegram, else the server's
    /// display name (its host when it has none).
    public static func productBrandName(accountBasePath basePath: String) -> String? {
        productBrandLock.lock()
        let cached = productBrandCache[basePath]
        productBrandLock.unlock()
        let value: String
        if let cached {
            value = cached
        } else {
            if let server = server(accountBasePath: basePath) {
                let name = server.name.trimmingCharacters(in: .whitespacesAndNewlines)
                value = name.isEmpty ? server.host : name
            } else {
                value = ""
            }
            productBrandLock.lock()
            productBrandCache[basePath] = value
            productBrandLock.unlock()
        }
        return value.isEmpty ? nil : value
    }

    /// `text` with "Telegram Premium" / "Telegram Stars" renamed after the account's server; unchanged on Telegram.
    public static func brandProductNames(_ text: String, accountBasePath basePath: String) -> String {
        guard let brand = productBrandName(accountBasePath: basePath) else {
            return text
        }
        return brandProductNames(text, brand: brand)
    }

    /// `text` with "Telegram Premium" / "Telegram Stars" renamed after `brand`.
    public static func brandProductNames(_ text: String, brand: String) -> String {
        if !text.contains("Telegram") {
            return text
        }
        return text
            .replacingOccurrences(of: "Telegram Premium", with: "\(brand) Premium")
            .replacingOccurrences(of: "Telegram Stars", with: "\(brand) Stars")
    }

    // MARK: - Links

    /// Hosts the official Telegram link parser understands.
    public static let telegramMeHosts: Set<String> = ["t.me", "telegram.me", "telegram.dog"]

    /// Hosts whose https links belong to a self-hosted account: its `me_url_prefix` host and its server host.
    public static func linkHosts(server: OwpengramServer, meUrlPrefix: String?) -> Set<String> {
        var result = Set<String>()
        if server.isTelegram {
            return result
        }
        if !server.host.isEmpty {
            result.insert(server.host.lowercased())
        }
        if let meUrlPrefix, let host = URL(string: meUrlPrefix)?.host?.lowercased(), !host.isEmpty {
            result.insert(host)
        }
        return result
    }

    /// Base of an account's public share links, ending in "/": its `me_url_prefix` from help.getConfig
    /// (`EngineConfiguration.Links.meUrlPrefix`), so a self-hosted account shares its own server's links;
    /// "https://t.me/" when the config has none yet.
    public static func meUrlBase(meUrlPrefix: String?) -> String {
        if let prefix = meUrlPrefix?.trimmingCharacters(in: .whitespacesAndNewlines), !prefix.isEmpty, let host = URL(string: prefix)?.host, !host.isEmpty {
            return prefix.hasSuffix("/") ? prefix : prefix + "/"
        }
        return "https://t.me/"
    }

    /// `owpg://<host>/<rest>`: a link to an object on the server with that link host. Not `owpg://<command>`
    /// (`resolve`, `join`, `localpeer`...), which works like `tg://` on the current account, and not `addserver`.
    public static func isServerLinkHost(_ host: String) -> Bool {
        let host = host.lowercased()
        return host.contains(".") || host.contains(":") || host == "localhost"
    }

    /// A page the server itself serves on its link host (terms, crypto checkout, built-in mini apps): not a
    /// username or invite link, so it opens in the browser. None of these can be a username: they are shorter
    /// than the minimum or reserved by the server, which routes them ahead of usernames.
    public static func isServerWebPage(_ url: URL) -> Bool {
        let first = url.path.lowercased().split(separator: "/", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return first == "tos" || first == "pay" || first == "miniapps"
    }

    /// `https://<host>/<rest>` → `https://t.me/<rest>`, so the stock t.me parser handles a self-hosted server's link.
    public static func telegramMeUrl(fromServerUrl url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = "https"
        components.host = "t.me"
        components.port = nil
        components.user = nil
        components.password = nil
        return components.url
    }

    /// `http(s)://<host>/<rest>` → `owpg://<host>/<rest>`.
    public static func owpgUrl(fromServerUrl url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false), components.host != nil else {
            return nil
        }
        components.scheme = "owpg"
        components.port = nil
        components.user = nil
        components.password = nil
        return components.url
    }

    // MARK: - Account limits

    /// Hard cap on logged-in accounts of all servers (desktop `kMaxTotalAccounts`).
    public static let maxTotalAccounts = 50

    private static let limitLock = NSLock()
    private static var telegramLimitReachedValue = false

    /// Set when "Add Account" starts: whether one more Telegram account would exceed Telegram's limit. The server
    /// picker reads it when Telegram is picked; other servers have no limit but `maxTotalAccounts`.
    public static var telegramAccountLimitReached: Bool {
        get {
            limitLock.lock()
            defer { limitLock.unlock() }
            return telegramLimitReachedValue
        }
        set {
            limitLock.lock()
            telegramLimitReachedValue = newValue
            limitLock.unlock()
        }
    }

    /// Telegram's 3 (4 with Premium on any Telegram account) counts only Telegram production accounts.
    public static func isTelegramAccountLimitReached(currentBasePath: String, currentIsPremium: Bool, currentIsTesting: Bool, others: [(basePath: String, isPremium: Bool, isTesting: Bool)]) -> Bool {
        var maximum = 3
        var count = 0
        if !currentIsTesting && server(accountBasePath: currentBasePath) == nil {
            count += 1
            if currentIsPremium {
                maximum = 4
            }
        }
        for other in others where !other.isTesting && server(accountBasePath: other.basePath) == nil {
            count += 1
            if other.isPremium {
                maximum = 4
            }
        }
        return count >= maximum
    }

    // MARK: - Email sign-in

    // An email login on a self-hosted server goes through the normal auth.sendCode/signIn/signUp as a synthetic
    // "888…" phone. Keep in sync with the server (internal/domain/emailphone.go) and desktop
    // (core/email_signup_phone.cpp): letters and digits pass through, a few punctuation characters become
    // 'q' + digit.
    private static let emailPhonePrefix = "888"
    private static let emailEscapes: [Character: Character] = ["@": "0", ".": "1", "-": "2", "_": "3", "+": "4", "q": "5"]

    public static func encodeEmailSignupPhone(_ email: String) -> String? {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.isEmpty || !normalized.contains("@") {
            return nil
        }
        var body = ""
        for ch in normalized {
            if (ch >= "a" && ch <= "z" && ch != "q") || (ch >= "0" && ch <= "9") {
                body.append(ch)
            } else if let digit = emailEscapes[ch] {
                body.append("q")
                body.append(digit)
            } else {
                return nil
            }
        }
        return emailPhonePrefix + body
    }

    public static func decodeEmailSignupPhone(_ phone: String) -> String? {
        let lower = phone.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix(emailPhonePrefix) else {
            return nil
        }
        let body = Array(lower.dropFirst(emailPhonePrefix.count))
        var email = ""
        var index = 0
        while index < body.count {
            let ch = body[index]
            if ch != "q" {
                email.append(ch)
                index += 1
                continue
            }
            index += 1
            guard index < body.count, let decoded = emailEscapes.first(where: { $0.value == body[index] })?.key else {
                return nil
            }
            email.append(decoded)
            index += 1
        }
        return email.contains("@") ? email : nil
    }

    // MARK: - Client credentials

    /// api_id/api_hash to send from an account: the real pair only to official Telegram.
    public static func apiCredentials(accountBasePath basePath: String, apiId: Int32, apiHash: String) -> (apiId: Int32, apiHash: String) {
        if server(accountBasePath: basePath) != nil {
            return (selfHostedApiId, selfHostedApiHash)
        }
        return (apiId, apiHash)
    }

    // MARK: - Server list

    public static func customServers(rootPath: String) -> [OwpengramServer] {
        let path = rootPath + "/" + customServersFileName
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return []
        }
        return (try? JSONDecoder().decode([OwpengramServer].self, from: data)) ?? []
    }

    public static func setCustomServers(_ servers: [OwpengramServer], rootPath: String) {
        let path = rootPath + "/" + customServersFileName
        let _ = try? FileManager.default.createDirectory(atPath: rootPath, withIntermediateDirectories: true, attributes: nil)
        if let data = try? JSONEncoder().encode(servers) {
            let _ = try? data.write(to: URL(fileURLWithPath: path), options: [.atomic])
        }
    }

    /// Built-ins first (OwpenGram, then Telegram), then custom servers.
    public static func allServers(rootPath: String) -> [OwpengramServer] {
        return [owpengram, telegram] + customServers(rootPath: rootPath)
    }

    public static func addOrUpdateCustomServer(_ server: OwpengramServer, rootPath: String) {
        var servers = customServers(rootPath: rootPath)
        if let index = servers.firstIndex(where: { $0.id == server.id }) {
            servers[index] = server
        } else if let index = servers.firstIndex(where: { $0.host.lowercased() == server.host.lowercased() && $0.port == server.port }) {
            var updated = server
            updated.id = servers[index].id
            servers[index] = updated
        } else {
            servers.append(server)
        }
        setCustomServers(servers, rootPath: rootPath)
    }

    public static func removeCustomServer(id: String, rootPath: String) {
        var servers = customServers(rootPath: rootPath)
        servers.removeAll(where: { $0.id == id })
        setCustomServers(servers, rootPath: rootPath)
    }

    public static func makeCustomServerId() -> String {
        return "custom-" + UUID().uuidString.lowercased()
    }

    // MARK: - server-info

    public struct FetchedServerInfo {
        public var rsaPublicKey: String
        public var dcId: Int32
        public var name: String
        public var serverDescription: String
        public var hasIcon: Bool
    }

    /// GET http://host:port/owpengram/server-info (plain HTTP on the MTProto port). Calls back on the main queue.
    public static func fetchServerInfo(host: String, port: Int32, completion: @escaping (FetchedServerInfo?) -> Void) {
        guard !host.isEmpty, port > 0, let url = URL(string: "http://\(host):\(port)/owpengram/server-info") else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8.0)
        request.httpMethod = "GET"
        let task = URLSession.shared.dataTask(with: request, completionHandler: { data, _, _ in
            var result: FetchedServerInfo?
            if let data = data, let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
                let pem = (object["rsa_public_key_pem"] as? String) ?? ""
                if !pem.isEmpty {
                    result = FetchedServerInfo(
                        rsaPublicKey: pem,
                        dcId: Int32((object["dc_id"] as? NSNumber)?.int32Value ?? 0),
                        name: (object["name"] as? String) ?? "",
                        serverDescription: (object["description"] as? String) ?? "",
                        hasIcon: (object["has_icon"] as? Bool) ?? false
                    )
                }
            }
            DispatchQueue.main.async {
                completion(result)
            }
        })
        task.resume()
    }
}

// MARK: - Proxies

extension ProxyServerSettings {
    /// OwpenGram: whether this proxy can only reach Telegram. An MTProto proxy (MTProxy secret, or a WEB proxy carrying
    /// one) is told a dc_id, not an address, and relays to Telegram's own DC with that id, so an account on another
    /// server would hand its auth key to Telegram and never connect. SOCKS5 relays to whatever address it is given.
    public var reachesOnlyTelegram: Bool {
        switch self.connection {
        case .socks5:
            return false
        case .mtp, .web:
            return true
        }
    }
}

public extension OwpengramServers {
    /// The proxy an account's network connects through: the shared active proxy (`ProxySettings.effectiveActiveServer`),
    /// except that an account on a self-hosted server skips an MTProto proxy and connects directly. Telegram accounts
    /// always get `activeServer` unchanged; SOCKS5 proxies apply to every account.
    static func proxy(_ activeServer: ProxyServerSettings?, selfHosted: Bool) -> ProxyServerSettings? {
        guard let activeServer else {
            return nil
        }
        if selfHosted && activeServer.reachesOnlyTelegram {
            return nil
        }
        return activeServer
    }
}
