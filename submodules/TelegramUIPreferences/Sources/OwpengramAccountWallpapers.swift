import Foundation
import TelegramCore
import SwiftSignalKit

// OwpenGram: the chat wallpaper is kept per account (like Android's OwpengramWallpapers, android 9edc08645).
//
// Upstream keeps it in `PresentationThemeSettings.themeSpecificChatWallpapers`, one app-wide entry. That field stays
// the live value every reader and writer uses, and it always belongs to the account the store names as active
// (`activeAccountId`). When another account becomes active, the live value is saved for the previous account and the
// new account's own wallpapers (none = the theme's default) are put in its place. Theme, accent and night mode stay
// app-wide; only the chat wallpapers (still per theme within an account) switch.
//
// - Migration: the first run (no store yet) gives every signed-in account the current wallpapers, so nothing changes.
// - A new account has no entry and starts from the default (the built-in Daylight / Night grid).
// - Accounts that are gone or logged out lose their entry at the next activation (record ids are never reused).
public struct OwpengramAccountChatWallpapers: Codable, Equatable {
    public var activeAccountId: Int64?
    public var wallpapers: [Int64: [Int64: TelegramWallpaper]]

    public init(activeAccountId: Int64?, wallpapers: [Int64: [Int64: TelegramWallpaper]]) {
        self.activeAccountId = activeAccountId
        self.wallpapers = wallpapers
    }

    private struct Entry: Codable {
        let a: Int64
        let t: Int64
        let w: TelegramWallpaperNativeCodable
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        self.activeAccountId = try container.decodeIfPresent(Int64.self, forKey: "active")
        var wallpapers: [Int64: [Int64: TelegramWallpaper]] = [:]
        for entry in try container.decode([Entry].self, forKey: "entries") {
            wallpapers[entry.a, default: [:]][entry.t] = entry.w.value
        }
        self.wallpapers = wallpapers
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encodeIfPresent(self.activeAccountId, forKey: "active")
        var entries: [Entry] = []
        for (accountId, themeWallpapers) in self.wallpapers {
            for (themeIndex, wallpaper) in themeWallpapers {
                entries.append(Entry(a: accountId, t: themeIndex, w: TelegramWallpaperNativeCodable(wallpaper)))
            }
        }
        try container.encode(entries, forKey: "entries")
    }
}

public enum OwpengramAccountWallpapers {
    private static let key: EngineDataBuffer = EngineDataBuffer("owpengram.accountChatWallpapers")

    /// Call whenever `accountId` becomes the primary (active) account, at launch too.
    public static func accountBecameActive(accountManager: AccountManager<TelegramAccountManagerTypes>, accountId: AccountRecordId) {
        let active = accountId.int64
        let _ = accountManager.transaction { transaction -> Void in
            var signedIn = Set<Int64>()
            for record in transaction.getRecords() {
                var isLoggedOut = false
                for attribute in record.attributes {
                    if case .loggedOut = attribute {
                        isLoggedOut = true
                    }
                }
                if !isLoggedOut {
                    signedIn.insert(record.id.int64)
                }
            }

            let themeSettings = transaction.getSharedData(ApplicationSpecificSharedDataKeys.presentationThemeSettings)?.get(PresentationThemeSettings.self) ?? PresentationThemeSettings.defaultSettings
            let current = themeSettings.themeSpecificChatWallpapers

            var state: OwpengramAccountChatWallpapers
            if let stored = transaction.getSharedData(self.key)?.get(OwpengramAccountChatWallpapers.self) {
                state = stored
                if let previous = state.activeAccountId, previous != active {
                    // The live wallpapers belong to the account that was active until now.
                    state.wallpapers[previous] = current
                } else {
                    // Same account (a relaunch): the live wallpapers are its own.
                    state.wallpapers[active] = current
                }
            } else {
                // Migration: every signed-in account inherits today's app-wide wallpapers.
                state = OwpengramAccountChatWallpapers(activeAccountId: nil, wallpapers: [:])
                for id in signedIn {
                    state.wallpapers[id] = current
                }
                state.wallpapers[active] = current
            }

            state.wallpapers = state.wallpapers.filter { signedIn.contains($0.key) || $0.key == active }
            state.activeAccountId = active
            let updated = state.wallpapers[active] ?? [:]

            transaction.updateSharedData(self.key, { _ in
                return EnginePreferencesEntry(state)
            })
            if updated != current {
                transaction.updateSharedData(ApplicationSpecificSharedDataKeys.presentationThemeSettings, { _ in
                    return EnginePreferencesEntry(themeSettings.withUpdatedThemeSpecificChatWallpapers(updated))
                })
            }
        }.start()
    }
}
