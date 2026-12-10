import AppKit
import Foundation
import Observation

#if canImport(Sparkle)
import Sparkle
#endif

struct AppUpdateInfo: Equatable, Sendable {
    let version: String
    let build: String?
    let downloadURL: URL
    let releaseNotesURL: URL?
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case available(AppUpdateInfo)
    case failed(String)
}

/// Parses a standard Sparkle `appcast.xml` RSS feed and extracts the latest item.
final class SparkleAppcastParser: NSObject, XMLParserDelegate {
    private var inItem = false
    private var currentElement = ""
    private var currentText = ""

    private var itemVersion: String?
    private var itemBuild: String?
    private var itemDownloadURL: URL?
    private var itemReleaseNotesURL: URL?
    private(set) var items: [AppUpdateInfo] = []

    static func parse(_ data: Data) -> [AppUpdateInfo] {
        let delegate = SparkleAppcastParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return [] }
        return delegate.items
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        currentText = ""
        if elementName == "item" {
            inItem = true
            itemVersion = nil
            itemBuild = nil
            itemDownloadURL = nil
            itemReleaseNotesURL = nil
        } else if inItem, elementName == "enclosure" {
            if let urlString = attributeDict["url"], let url = URL(string: urlString) {
                itemDownloadURL = url
            }
            if let shortVersion = attributeDict["sparkle:shortVersionString"], !shortVersion.isEmpty {
                itemVersion = shortVersion
            }
            if let build = attributeDict["sparkle:version"], !build.isEmpty {
                itemBuild = build
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard inItem else { return }
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "sparkle:shortVersionString":
            if !trimmed.isEmpty { itemVersion = trimmed }
        case "sparkle:version":
            if !trimmed.isEmpty { itemBuild = trimmed }
        case "sparkle:releaseNotesLink", "link":
            if itemReleaseNotesURL == nil, let url = URL(string: trimmed) {
                itemReleaseNotesURL = url
            }
        case "item":
            if let version = itemVersion ?? itemBuild, let downloadURL = itemDownloadURL {
                items.append(
                    AppUpdateInfo(
                        version: version,
                        build: itemBuild,
                        downloadURL: downloadURL,
                        releaseNotesURL: itemReleaseNotesURL
                    )
                )
            }
            inItem = false
        default:
            break
        }
    }
}

enum VersionComparator {
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let left = components(of: candidate)
        let right = components(of: current)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l > r }
        }
        return false
    }

    private static func components(of version: String) -> [Int] {
        version
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            .split(separator: ".")
            .map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }
}

@MainActor
@Observable
final class UpdateService {
    static let defaultFeedURL = URL(string: "https://elyager.github.io/app-switchy/appcast.xml")!

    private(set) var state: UpdateCheckState = .idle
    private(set) var lastCheckedAt: Date?

    @ObservationIgnored private let feedURL: URL
    @ObservationIgnored private let currentVersion: String
    @ObservationIgnored private let fetchData: @Sendable (URL) async throws -> Data
    @ObservationIgnored private let openURL: @MainActor (URL) -> Void

    #if canImport(Sparkle)
    @ObservationIgnored private lazy var sparkleController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    #endif

    init(
        feedURL: URL = (Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String).flatMap(URL.init(string:))
            ?? UpdateService.defaultFeedURL,
        currentVersion: String = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            ?? "1.0.0",
        fetchData: @escaping @Sendable (URL) async throws -> Data = { url in
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("AppSwitchy", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            return data
        },
        openURL: @escaping @MainActor (URL) -> Void = { url in
            NSWorkspace.shared.open(url)
        }
    ) {
        self.feedURL = feedURL
        self.currentVersion = currentVersion
        self.fetchData = fetchData
        self.openURL = openURL
    }

    var currentVersionString: String { currentVersion }

    func checkForUpdates(userInitiated: Bool) async {
        #if canImport(Sparkle)
        if userInitiated {
            sparkleController.checkForUpdates(nil)
            lastCheckedAt = Date()
            return
        }
        #endif

        state = .checking
        do {
            let data = try await fetchData(feedURL)
            let items = SparkleAppcastParser.parse(data)
            lastCheckedAt = Date()

            if let newest = items.first(where: { VersionComparator.isNewer($0.version, than: currentVersion) }) {
                state = .available(newest)
            } else {
                state = .upToDate(currentVersion: currentVersion)
            }
        } catch {
            lastCheckedAt = Date()
            if userInitiated {
                state = .failed("Could not reach the update feed. Check your connection or try again later.")
            } else {
                state = .idle
            }
        }
    }

    func openDownload(for update: AppUpdateInfo) {
        openURL(update.downloadURL)
    }

    func openReleaseNotes(for update: AppUpdateInfo) {
        openURL(update.releaseNotesURL ?? update.downloadURL)
    }
}
