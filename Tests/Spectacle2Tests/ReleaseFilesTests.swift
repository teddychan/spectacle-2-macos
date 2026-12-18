import Testing
import Foundation
import DragonKit
import SpectacleCore
@testable import Spectacle2

// Checks on the files a release is built from: App/Info.plist, the Sparkle appcast, CHANGELOG.md,
// What's New and the localized strings. They read the checkout, so they need no built app.

private let repo = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func text(_ path: String) throws -> String {
    try String(contentsOf: repo.appending(path: path), encoding: .utf8)
}

private func infoPlist() throws -> [String: Any] {
    let data = try Data(contentsOf: repo.appending(path: "App/Info.plist"))
    return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
}

/// X.Y.Z as three integers, for ordering versions.
private func semver(_ s: String) -> [Int]? {
    let parts = s.split(separator: ".").compactMap { Int($0) }
    return parts.count == 3 && s.split(separator: ".").count == 3 ? parts : nil
}

/// The first released `## [X.Y.Z] - YYYY-MM-DD` heading of CHANGELOG.md (Unreleased is skipped).
private func latestChangelogRelease() throws -> (version: String, date: String) {
    let heading = /^## \[(\d+\.\d+\.\d+)\] - (\d{4}-\d{2}-\d{2})$/.anchorsMatchLineEndings()
    let match = try #require(try text("CHANGELOG.md").firstMatch(of: heading))
    return (String(match.1), String(match.2))
}

// MARK: Info.plist

@Test func infoPlistNamesTheReleaseApp() throws {
    let plist = try infoPlist()
    #expect(plist["CFBundleIdentifier"] as? String == AppIdentity.releaseBundleID)
    #expect(plist["CFBundleIdentifier"] as? String == "com.dragonapp.spectacle-2")
    #expect(plist["CFBundleExecutable"] as? String == "Spectacle2")
    #expect(plist["CFBundleName"] as? String == "Spectacle 2")
    #expect(plist["CFBundleDisplayName"] as? String == "Spectacle 2")
    #expect(plist["CFBundlePackageType"] as? String == "APPL")
    #expect(plist["CFBundleIconFile"] as? String == "AppIcon")
    #expect(FileManager.default.fileExists(atPath: repo.appending(path: "App/AppIcon.icns").path))
}

@Test func infoPlistMakesAMenuBarOnlyApp() throws {
    #expect(try infoPlist()["LSUIElement"] as? Bool == true)   // no Dock icon
}

@Test func infoPlistVersionFieldsAreNumeric() throws {
    let plist = try infoPlist()
    let version = try #require(plist["CFBundleShortVersionString"] as? String)
    #expect(semver(version) != nil, "CFBundleShortVersionString \(version) is not X.Y.Z")
    let build = try #require(plist["CFBundleVersion"] as? String)
    #expect(Int(build) != nil, "CFBundleVersion \(build) is not a number")
}

@Test func infoPlistMinimumSystemMatchesThePackage() throws {
    #expect(try infoPlist()["LSMinimumSystemVersion"] as? String == "26.0")
    #expect(try text("Package.swift").contains(#"platforms: [.macOS("26")]"#))
}

@Test func infoPlistListsExactlyTheShippedLanguages() throws {
    let listed = try #require(try infoPlist()["CFBundleLocalizations"] as? [String])
    let folders = try FileManager.default
        .contentsOfDirectory(atPath: repo.appending(path: "Sources/Spectacle2/Resources").path)
        .filter { $0.hasSuffix(".lproj") }
        .map { String($0.dropLast(".lproj".count)) }
    #expect(listed.sorted() == folders.sorted())
    #expect(try infoPlist()["CFBundleDevelopmentRegion"] as? String == "en")
}

@Test func infoPlistPointsSparkleAtThisReposAppcast() throws {
    let plist = try infoPlist()
    let feed = try #require(plist["SUFeedURL"] as? String)
    let prefix = "https://raw.githubusercontent.com/teddychan/spectacle-2-macos/main/"
    #expect(feed.hasPrefix(prefix))
    let path = String(feed.dropFirst(prefix.count))
    #expect(path == "docs/spectacle-2/appcast.xml")
    #expect(FileManager.default.fileExists(atPath: repo.appending(path: path).path))

    let key = try #require(plist["SUPublicEDKey"] as? String)
    #expect(Data(base64Encoded: key)?.count == 32, "SUPublicEDKey is not an Ed25519 public key")
}

@Test func debugBuildScriptGivesTheDebugCopyItsOwnIdentityAndNoUpdateFeed() throws {
    let script = try text("scripts/run.sh")
    #expect(script.contains(#"Set :CFBundleIdentifier $DEBUG_ID"#))
    #expect(script.contains(#"Set :DragonBuildChannel Debug"#))
    #expect(script.contains(#"Delete :SUFeedURL"#))
}

// MARK: Versions: Info.plist, CHANGELOG, What's New, appcast

@Test func infoPlistVersionIsTheLatestChangelogRelease() throws {
    let version = try #require(try infoPlist()["CFBundleShortVersionString"] as? String)
    #expect(try latestChangelogRelease().version == version)
}

@MainActor
@Test func whatsNewIsDatedTheLatestChangelogRelease() throws {
    let content = WhatsNewConfig.content
    #expect(content.date == (try latestChangelogRelease().date))
    #expect(!content.summary.isEmpty)
    #expect(!content.sections.isEmpty)
    #expect(content.sections.allSatisfy { !$0.entries.isEmpty && $0.entries.allSatisfy { !$0.isEmpty } })
}

private struct AppcastItem {
    var title = "", version = "", shortVersion = "", minimumSystem = ""
    var url = "", length = "", signature = ""
}

/// Reads every `<item>` of the appcast, newest first as Sparkle lists them.
private final class AppcastReader: NSObject, XMLParserDelegate {
    var items: [AppcastItem] = []
    private var current: AppcastItem?
    private var characters = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        characters = ""
        if name == "item" { current = AppcastItem() }
        if name == "enclosure" {
            current?.url = attributes["url"] ?? ""
            current?.length = attributes["length"] ?? ""
            current?.signature = attributes["sparkle:edSignature"] ?? ""
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { characters += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = characters.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "title": current?.title = value
        case "sparkle:version": current?.version = value
        case "sparkle:shortVersionString": current?.shortVersion = value
        case "sparkle:minimumSystemVersion": current?.minimumSystem = value
        case "item": current.map { items.append($0) }; current = nil
        default: break
        }
    }
}

private func appcastItems() throws -> [AppcastItem] {
    let parser = try #require(XMLParser(contentsOf: repo.appending(path: "docs/spectacle-2/appcast.xml")))
    let reader = AppcastReader()
    parser.delegate = reader
    #expect(parser.parse(), "appcast.xml is not well-formed XML")
    return reader.items
}

@Test func everyAppcastItemIsASignedDownloadOfItsOwnRelease() throws {
    let items = try appcastItems()
    #expect(!items.isEmpty)
    let minimumSystem = try infoPlist()["LSMinimumSystemVersion"] as? String
    for item in items {
        let v = item.shortVersion
        #expect(semver(v) != nil, "shortVersionString \(v)")
        #expect(item.title == v)
        #expect(Int(item.version) != nil, "\(v): sparkle:version \(item.version) is not a build number")
        #expect(item.minimumSystem == minimumSystem, "\(v): minimumSystemVersion \(item.minimumSystem)")
        #expect(item.url == "https://github.com/teddychan/spectacle-2-macos/releases/download/v\(v)/Spectacle2-v\(v).zip")
        #expect((Int(item.length) ?? 0) > 0, "\(v): enclosure length \(item.length)")
        #expect(Data(base64Encoded: item.signature)?.count == 64, "\(v): no Ed25519 signature")
    }
}

@Test func appcastListsNewestFirstAndNothingNewerThanTheApp() throws {
    let items = try appcastItems()
    let versions = items.compactMap { semver($0.shortVersion) }
    #expect(versions == versions.sorted { $0.lexicographicallyPrecedes($1) }.reversed())
    #expect(items.compactMap { Int($0.version) } == items.compactMap { Int($0.version) }.sorted().reversed())
    let app = try #require(semver(try infoPlist()["CFBundleShortVersionString"] as? String ?? ""))
    if let newest = versions.first {
        #expect(!app.lexicographicallyPrecedes(newest), "the appcast offers \(newest), newer than the app")
    }
}

// MARK: Localized strings

private func strings(_ language: String) throws -> [String: String] {
    let url = repo.appending(path: "Sources/Spectacle2/Resources/\(language).lproj/Localizable.strings")
    return try #require(NSDictionary(contentsOf: url) as? [String: String], "\(language) strings do not parse")
}

private func languages() throws -> [String] {
    try #require(try infoPlist()["CFBundleLocalizations"] as? [String])
}

@Test func everyLanguageHasEveryEnglishStringAndNoOthers() throws {
    let english = try strings("en")
    #expect(!english.isEmpty)
    for language in try languages() where language != "en" {
        let translated = try strings(language)
        #expect(Set(translated.keys) == Set(english.keys), "\(language) keys differ from English")
        #expect(translated.values.allSatisfy { !$0.isEmpty }, "\(language) has an empty string")
    }
}

@Test func everyActionHasAMenuTitleInEveryLanguage() throws {
    for language in try languages() {
        let table = try strings(language)
        for action in WindowAction.allCases {
            #expect(table["app.action.\(action.rawValue)"]?.isEmpty == false, "\(language): no title for \(action)")
        }
    }
}

@Test func everyStringKeyTheAppUsesIsInTheEnglishTable() throws {
    let english = try strings("en")
    let sources = repo.appending(path: "Sources/Spectacle2")
    let files = try #require(FileManager.default.enumerator(atPath: sources.path))
        .compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") }
    let call = /L\("(app\.[A-Za-z0-9_.]+)"\)/
    var used: Set<String> = []
    for file in files {
        let source = try String(contentsOf: sources.appending(path: file), encoding: .utf8)
        used.formUnion(source.matches(of: call).map { String($0.1) })
    }
    #expect(!used.isEmpty)
    used.formUnion(WindowActionGroup.all.map(\.titleKey))   // looked up as L(section.titleKey)
    #expect(used.subtracting(english.keys).isEmpty, "missing from en: \(used.subtracting(english.keys).sorted())")
}
