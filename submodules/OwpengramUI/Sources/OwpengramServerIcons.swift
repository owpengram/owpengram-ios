import Foundation
import UIKit
import Display
import AppBundle
import TelegramCore

// OwpenGram: server icons in the server picker, like Android `ServerSelectFragment.serverLogo` and the desktop
// picker. A server's icon is the one its admin set (GET host:port/owpengram/server-icon, kept under
// rootPath/owpengram_server_logos); without one the built-in servers use the bundled logos and the others get a
// coloured initial. Telegram always uses the bundled logo.
public enum OwpengramServerIcons {
    static let size = CGSize(width: 30.0, height: 30.0)
    private static let maxIconBytes = 2 * 1024 * 1024
    private static let storedIconSide: CGFloat = 180.0
    private static let cache = NSCache<NSString, UIImage>()

    private static func iconsDirectory(rootPath: String) -> String {
        return rootPath + "/owpengram_server_logos"
    }

    private static func iconPath(rootPath: String, serverId: String) -> String {
        let safeId = String(serverId.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" }.map(Character.init))
        return iconsDirectory(rootPath: rootPath) + "/" + (safeId.isEmpty ? "server" : safeId) + ".png"
    }

    /// The round icon shown for `server`, `side` points across (`size` by default).
    static func icon(server: OwpengramServer, rootPath: String, side: CGFloat? = nil) -> UIImage? {
        let size = side.map { CGSize(width: $0, height: $0) } ?? OwpengramServerIcons.size
        var bundledName: String?
        if server.id == OwpengramServers.owpengram.id {
            bundledName = "Owpengram/ServerOwpengram"
        } else if server.isTelegram {
            bundledName = "Owpengram/ServerTelegram"
        }

        let path = iconPath(rootPath: rootPath, serverId: server.id)
        var cacheKey = "\(server.id)|\(server.name)|\(size.width)"
        var storedImagePath: String?
        if !server.isTelegram, let attributes = try? FileManager.default.attributesOfItem(atPath: path), let date = attributes[.modificationDate] as? Date {
            storedImagePath = path
            cacheKey += "|\(date.timeIntervalSince1970)"
        }
        if let cached = cache.object(forKey: cacheKey as NSString) {
            return cached
        }

        var result: UIImage?
        if let storedImagePath, let image = UIImage(contentsOfFile: storedImagePath) {
            result = roundImage(image, size: size)
        } else if let bundledName, let image = UIImage(bundleImageName: bundledName) {
            result = roundImage(image, size: size)
        }
        if result == nil {
            result = letterImage(name: server.name, id: server.id, size: size)
        }
        if let result {
            cache.setObject(result, forKey: cacheKey as NSString)
        }
        return result
    }

    /// Refreshes a custom server's stored icon from the server. `completion(changed)` runs on the main queue.
    /// A server that answers with no icon (`has_icon` false) has its stored icon removed, so deleting the icon on the
    /// server removes it here; an unreachable server keeps the stored one.
    /// An icon the user picked by hand is kept: the server's icon never replaces or removes it.
    static func refreshIcon(server: OwpengramServer, rootPath: String, hasIcon: Bool, completion: @escaping (Bool) -> Void) {
        let path = iconPath(rootPath: rootPath, serverId: server.id)
        if FileManager.default.fileExists(atPath: manualMarkerPath(rootPath: rootPath, serverId: server.id)) {
            DispatchQueue.main.async {
                completion(false)
            }
            return
        }
        if !hasIcon {
            let existed = FileManager.default.fileExists(atPath: path)
            if existed {
                try? FileManager.default.removeItem(atPath: path)
            }
            DispatchQueue.main.async {
                completion(existed)
            }
            return
        }
        guard !server.host.isEmpty, server.port > 0, let url = URL(string: "http://\(server.host):\(server.port)/owpengram/server-icon") else {
            DispatchQueue.main.async {
                completion(false)
            }
            return
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8.0)
        let task = URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
            var changed = false
            if let data, data.count <= maxIconBytes, (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data), image.size.width > 0.0, image.size.height > 0.0 {
                // Never stored as the server sent it: decoded, downscaled and re-encoded as PNG.
                if let png = scaledImage(image, side: storedIconSide).pngData() {
                    let previous = try? Data(contentsOf: URL(fileURLWithPath: path))
                    if previous != png {
                        try? FileManager.default.createDirectory(atPath: iconsDirectory(rootPath: rootPath), withIntermediateDirectories: true, attributes: nil)
                        if (try? png.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil {
                            changed = true
                        }
                    }
                }
            }
            DispatchQueue.main.async {
                completion(changed)
            }
        })
        task.resume()
    }

    // MARK: - Built-in server identity

    // The name and description the built-in OwpenGram server's admin set, applied over the compiled-in ones
    // (Android `writeBuiltinIdentity`). Custom servers keep theirs in the custom server list.
    private static func builtInIdentityPath(rootPath: String) -> String {
        return rootPath + "/owpengram_builtin_identity.json"
    }

    private static func builtInIdentities(rootPath: String) -> [String: [String: String]] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: builtInIdentityPath(rootPath: rootPath))) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: [String: String]].self, from: data)) ?? [:]
    }

    /// `server` with the name and description its admin set, for display.
    static func displayServer(_ server: OwpengramServer, rootPath: String) -> OwpengramServer {
        guard server.isBuiltIn, !server.isTelegram, let identity = builtInIdentities(rootPath: rootPath)[server.id] else {
            return server
        }
        var result = server
        if let name = identity["name"], !name.isEmpty {
            result.name = name
        }
        if let serverDescription = identity["description"], !serverDescription.isEmpty {
            result.serverDescription = serverDescription
        }
        return result
    }

    /// Returns whether the stored identity changed.
    static func setBuiltInIdentity(serverId: String, name: String, serverDescription: String, rootPath: String) -> Bool {
        var identities = builtInIdentities(rootPath: rootPath)
        let updated = ["name": name, "description": serverDescription]
        if identities[serverId] == updated {
            return false
        }
        identities[serverId] = updated
        guard let data = try? JSONEncoder().encode(identities) else {
            return false
        }
        return (try? data.write(to: URL(fileURLWithPath: builtInIdentityPath(rootPath: rootPath)), options: .atomic)) != nil
    }

    static func removeIcon(serverId: String, rootPath: String) {
        try? FileManager.default.removeItem(atPath: iconPath(rootPath: rootPath, serverId: serverId))
        try? FileManager.default.removeItem(atPath: manualMarkerPath(rootPath: rootPath, serverId: serverId))
    }

    // MARK: - Icon picked by hand

    // Like Android `AddServerFragment.pickIcon`: a square crop of the picked picture, stored where the server's icon
    // goes and marked as the user's, so `refreshIcon` leaves it alone.
    private static func manualMarkerPath(rootPath: String, serverId: String) -> String {
        return iconPath(rootPath: rootPath, serverId: serverId) + ".manual"
    }

    /// A square crop of `image`, `storedIconSide` pixels at most, as it is stored.
    static func squareIcon(_ image: UIImage) -> UIImage {
        let side = min(image.size.width, image.size.height)
        let targetSide = min(storedIconSide, max(1.0, floor(side * image.scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        return UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: format).image { _ in
            let fillScale = targetSide / side
            let drawSize = CGSize(width: image.size.width * fillScale, height: image.size.height * fillScale)
            image.draw(in: CGRect(x: (targetSide - drawSize.width) / 2.0, y: (targetSide - drawSize.height) / 2.0, width: drawSize.width, height: drawSize.height))
        }
    }

    /// Stores `image` (from `squareIcon`) as `serverId`'s icon, picked by hand. Returns whether it was stored.
    @discardableResult
    static func setManualIcon(_ image: UIImage, serverId: String, rootPath: String) -> Bool {
        guard let png = image.pngData() else {
            return false
        }
        try? FileManager.default.createDirectory(atPath: iconsDirectory(rootPath: rootPath), withIntermediateDirectories: true, attributes: nil)
        guard (try? png.write(to: URL(fileURLWithPath: iconPath(rootPath: rootPath, serverId: serverId)), options: .atomic)) != nil else {
            return false
        }
        FileManager.default.createFile(atPath: manualMarkerPath(rootPath: rootPath, serverId: serverId), contents: Data(), attributes: nil)
        return true
    }

    private static func scaledImage(_ image: UIImage, side: CGFloat) -> UIImage {
        let scale = min(1.0, side / max(image.size.width, image.size.height))
        let targetSize = CGSize(width: max(1.0, floor(image.size.width * scale)), height: max(1.0, floor(image.size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: CGPoint(), size: targetSize))
        }
    }

    static func roundImage(_ image: UIImage, size: CGSize) -> UIImage {
        let bounds = CGRect(origin: CGPoint(), size: size)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            let fillScale = max(size.width / image.size.width, size.height / image.size.height)
            let drawSize = CGSize(width: image.size.width * fillScale, height: image.size.height * fillScale)
            image.draw(in: CGRect(x: (size.width - drawSize.width) / 2.0, y: (size.height - drawSize.height) / 2.0, width: drawSize.width, height: drawSize.height))
        }
    }

    /// The coloured initial a server without an icon gets, for a server not saved yet.
    static func placeholderIcon(name: String) -> UIImage {
        return letterImage(name: name, id: name, size: size)
    }

    private static func letterImage(name: String, id: String, size: CGSize) -> UIImage {
        let colors: [UInt32] = [0xFF845E, 0x9AD164, 0x5CAFFA, 0xB694F9, 0xFF8AAC, 0x5BCBE3, 0xFFB743]
        var hash: UInt32 = 0
        for byte in id.utf8 {
            hash = hash &* 31 &+ UInt32(byte)
        }
        let color = UIColor(rgb: colors[Int(hash % UInt32(colors.count))])
        let letter = name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "?"
        let bounds = CGRect(origin: CGPoint(), size: size)
        return UIGraphicsImageRenderer(size: size).image { _ in
            color.setFill()
            UIBezierPath(ovalIn: bounds).fill()
            let text = NSAttributedString(string: letter, attributes: [
                .font: UIFont.systemFont(ofSize: floor(size.width * 0.47), weight: .semibold),
                .foregroundColor: UIColor.white
            ])
            let textSize = text.size()
            text.draw(at: CGPoint(x: (size.width - textSize.width) / 2.0, y: (size.height - textSize.height) / 2.0))
        }
    }
}
