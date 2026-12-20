import Foundation
import SwiftSignalKit

/// A published OwpenGram for iPhone release, as GitHub's `releases/latest` reports it.
public struct OwpengramAppRelease: Codable, Equatable {
    /// Release tag, `O12` or `O11.1`, the same format as `OwpengramServers.release`.
    public let tag: String
    /// The release page on GitHub, where the IPA is downloaded.
    public let url: String
    /// Release notes as plain text (markdown markers removed).
    public let notes: String

    public init(tag: String, url: String, notes: String) {
        self.tag = tag
        self.url = url
        self.notes = notes
    }
}

/// OwpenGram: "a newer client is out", the iOS counterpart of Android's `OwpengramUpdater`.
///
/// The app is sideloaded (no App Store listing), so it cannot update itself: it only finds out that GitHub has a
/// newer release than the one this build belongs to (`OwpengramServers.release`) and the UI points the person at the
/// release page. It asks GitHub rather than `help.getAppUpdate` on purpose: that request goes to the active account's
/// server, which for a Telegram account is Telegram itself.
///
/// - Checked at most every `checkInterval`, by the app process (not per account); the last answer is kept, so the
///   notice shows at once on the next launch, offline too. Failures are silent and retried on a later tick.
/// - Tags are `O<major>` or `O<major>.<minor>`; anything else on either side turns the check off.
/// - Debug builds never ask, unless launched with `OWPG_UPDATE_TEST_RELEASE=<tag>`, which pretends this build is that
///   release (e.g. `O10` to see the notice while GitHub's latest is `O10.1`).
public enum OwpengramUpdates {
    public static let releasesPageUrl = "https://github.com/owpengram/owpengram-ios/releases/latest"

    /// Whether this build checks for updates at all.
    public static var isEnabled: Bool {
        return currentRelease.flatMap(releaseCode) != nil
    }

    /// The newest release when it is newer than this build, else nil. Starts the periodic check.
    public static func availableUpdate() -> Signal<OwpengramAppRelease?, NoError> {
        guard isEnabled else {
            return .single(nil)
        }
        let context = self.context
        return Signal<OwpengramAppRelease?, NoError> { subscriber in
            context.start()
            return context.latest.get().start(next: { release in
                subscriber.putNext(OwpengramUpdates.newerThanCurrent(release))
            })
        }
        |> distinctUntilChanged
    }

    /// `availableUpdate()`, but nil while the person has hidden the chat list notice for that release.
    public static func chatListNoticeUpdate() -> Signal<OwpengramAppRelease?, NoError> {
        guard isEnabled else {
            return .single(nil)
        }
        return combineLatest(availableUpdate(), self.context.noticeRevision.get())
        |> map { release, _ -> OwpengramAppRelease? in
            guard let release else {
                return nil
            }
            return OwpengramUpdates.isNoticeHidden(tag: release.tag) ? nil : release
        }
        |> distinctUntilChanged
    }

    /// Hides the chat list notice for `tag` for a few days; a newer release shows at once.
    public static func hideNotice(tag: String) {
        let defaults = UserDefaults.standard
        defaults.set(tag, forKey: noticeHiddenTagKey)
        defaults.set(Date().timeIntervalSince1970 + noticeSnoozeInterval, forKey: noticeHiddenUntilKey)
        self.context.bumpNoticeRevision()
    }

    /// True once per release: whether the full-screen update sheet should still be shown for `tag`. Marks it shown.
    public static func takePrompt(tag: String) -> Bool {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: promptedTagKey) == tag {
            return false
        }
        defaults.set(tag, forKey: promptedTagKey)
        return true
    }

    /// `O10` -> 10000, `O10.1` -> 10001 (the same numbering as Android's `OWPENGRAM_BUILD`); nil when not a release tag.
    public static func releaseCode(_ tag: String) -> Int? {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, first == "O" || first == "o" else {
            return nil
        }
        let parts = trimmed.dropFirst().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else {
            return nil
        }
        func number(_ part: Substring, maxDigits: Int) -> Int? {
            guard !part.isEmpty, part.count <= maxDigits, part.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
                return nil
            }
            return Int(part)
        }
        guard let major = number(parts[0], maxDigits: 6) else {
            return nil
        }
        var minor = 0
        if parts.count == 2 {
            guard let value = number(parts[1], maxDigits: 3) else {
                return nil
            }
            minor = value
        }
        return major * 1000 + minor
    }

    // MARK: - Internals

    private static let latestReleaseApiUrl = "https://api.github.com/repos/owpengram/owpengram-ios/releases/latest"
    private static let checkInterval: Double = 6.0 * 60.0 * 60.0
    fileprivate static let tickInterval: Double = 60.0 * 60.0
    private static let noticeSnoozeInterval: Double = 3.0 * 24.0 * 60.0 * 60.0
    private static let maxResponseBytes = 512 * 1024
    private static let maxNotesLength = 4000

    private static let cachedReleaseKey = "owpengram.updates.latestRelease"
    private static let lastCheckKey = "owpengram.updates.lastCheck"
    private static let promptedTagKey = "owpengram.updates.promptedTag"
    private static let noticeHiddenTagKey = "owpengram.updates.noticeHiddenTag"
    private static let noticeHiddenUntilKey = "owpengram.updates.noticeHiddenUntil"

    private static let context = OwpengramUpdatesContext()

    static var currentRelease: String? {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["OWPG_UPDATE_TEST_RELEASE"], !test.isEmpty {
            return test
        }
        return nil
        #else
        return OwpengramServers.release.isEmpty ? nil : OwpengramServers.release
        #endif
    }

    private static func newerThanCurrent(_ release: OwpengramAppRelease?) -> OwpengramAppRelease? {
        guard let release, let current = currentRelease.flatMap(releaseCode), let latest = releaseCode(release.tag) else {
            return nil
        }
        return latest > current ? release : nil
    }

    private static func isNoticeHidden(tag: String) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: noticeHiddenTagKey) == tag else {
            return false
        }
        return Date().timeIntervalSince1970 < defaults.double(forKey: noticeHiddenUntilKey)
    }

    fileprivate static func cachedRelease() -> OwpengramAppRelease? {
        guard let data = UserDefaults.standard.data(forKey: cachedReleaseKey) else {
            return nil
        }
        return try? JSONDecoder().decode(OwpengramAppRelease.self, from: data)
    }

    fileprivate static func isCheckDue() -> Bool {
        let lastCheck = UserDefaults.standard.double(forKey: lastCheckKey)
        let now = Date().timeIntervalSince1970
        // a clock moved backwards counts as due too
        return lastCheck <= 0.0 || now - lastCheck >= checkInterval || now < lastCheck
    }

    /// Stores a successful answer: the latest release, or none when GitHub has no usable one.
    fileprivate static func storeCheckResult(_ release: OwpengramAppRelease?) {
        let defaults = UserDefaults.standard
        defaults.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
        if let release, let data = try? JSONEncoder().encode(release) {
            defaults.set(data, forKey: cachedReleaseKey)
        } else {
            defaults.removeObject(forKey: cachedReleaseKey)
        }
    }

    fileprivate static func fetchLatestRelease(completion: @escaping (_ release: OwpengramAppRelease?, _ succeeded: Bool) -> Void) -> URLSessionDataTask? {
        guard let url = URL(string: latestReleaseApiUrl) else {
            completion(nil, false)
            return nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15.0)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OwpenGram-iOS/\(OwpengramServers.release)", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: request, completionHandler: { data, response, error in
            guard error == nil, let response = response as? HTTPURLResponse, response.statusCode == 200, let data, data.count <= OwpengramUpdates.maxResponseBytes else {
                completion(nil, false)
                return
            }
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                completion(nil, false)
                return
            }
            completion(OwpengramUpdates.parseRelease(json), true)
        })
        task.resume()
        return task
    }

    private static func parseRelease(_ json: [String: Any]) -> OwpengramAppRelease? {
        if (json["draft"] as? Bool) == true || (json["prerelease"] as? Bool) == true {
            return nil
        }
        guard let tag = json["tag_name"] as? String, releaseCode(tag) != nil else {
            return nil
        }
        var url = releasesPageUrl
        if let htmlUrl = json["html_url"] as? String, htmlUrl.hasPrefix("https://github.com/") {
            url = htmlUrl
        }
        return OwpengramAppRelease(tag: tag.trimmingCharacters(in: .whitespacesAndNewlines), url: url, notes: plainNotes(json["body"] as? String ?? ""))
    }

    /// The update sheet shows plain text: drop the markdown markers that would show up as noise.
    private static func plainNotes(_ body: String) -> String {
        var lines: [String] = []
        for line in body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var line = Substring(line)
            let hashes = line.prefix(while: { $0 == "#" })
            if !hashes.isEmpty && hashes.count <= 6 {
                line = line.dropFirst(hashes.count).drop(while: { $0 == " " })
            }
            lines.append(String(line))
        }
        var text = lines.joined(separator: "\n")
        for marker in ["**", "__", "`"] {
            text = text.replacingOccurrences(of: marker, with: "")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > maxNotesLength {
            text = String(text.prefix(maxNotesLength)).trimmingCharacters(in: .whitespacesAndNewlines) + "\u{2026}"
        }
        return text
    }
}

/// Process-wide state of the check: one request at a time, a cheap tick that asks again once the last answer is old.
private final class OwpengramUpdatesContext {
    private let queue = Queue()
    let latest: ValuePromise<OwpengramAppRelease?>
    let noticeRevision = ValuePromise<Int>(0, ignoreRepeated: true)

    private var started = false
    private var timer: SwiftSignalKit.Timer?
    private var task: URLSessionDataTask?
    private var revision = 0

    init() {
        self.latest = ValuePromise(OwpengramUpdates.cachedRelease(), ignoreRepeated: true)
    }

    func start() {
        self.queue.async { [weak self] in
            guard let self else {
                return
            }
            if self.started {
                return
            }
            self.started = true
            self.checkIfDue()
            self.startTimer()
        }
    }

    private func startTimer() {
        let timer = SwiftSignalKit.Timer(timeout: OwpengramUpdates.tickInterval, repeat: true, completion: { [weak self] in
            guard let self else {
                return
            }
            // also lets an expired notice snooze show the notice again
            self.revision += 1
            self.noticeRevision.set(self.revision)
            self.checkIfDue()
        }, queue: self.queue)
        self.timer = timer
        timer.start()
    }

    func bumpNoticeRevision() {
        self.queue.async {
            self.revision += 1
            self.noticeRevision.set(self.revision)
        }
    }

    private func checkIfDue() {
        guard self.task == nil, OwpengramUpdates.isCheckDue() else {
            return
        }
        self.task = OwpengramUpdates.fetchLatestRelease(completion: { [weak self] release, succeeded in
            guard let self else {
                return
            }
            self.queue.async {
                self.task = nil
                if succeeded {
                    OwpengramUpdates.storeCheckResult(release)
                    self.latest.set(release)
                }
            }
        })
    }
}
