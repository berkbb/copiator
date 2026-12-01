// SPDX-License-Identifier: GPL-3.0-only
import CryptoKit
import Foundation
import Testing
@testable import CopiatorCore

private let repository = "berkbb/copiator-mac-universal"

private func releaseJSON(
    tag: String, draft: Bool = false, prerelease: Bool = false, assets: [String], page: String? = nil, download: String? = nil
) -> Data {
    let assetObjects = assets.map {
        ["name": $0, "browser_download_url": download ?? "https://github.com/\(repository)/releases/download/\(tag)/\($0)"]
    }
    let object: [String: Any] = [
        "tag_name": tag, "html_url": page ?? "https://github.com/\(repository)/releases/tag/\(tag)",
        "draft": draft, "prerelease": prerelease, "assets": assetObjects,
    ]
    return try! JSONSerialization.data(withJSONObject: object)
}

@Test func parsesLatestRelease() throws {
    let release = try AppUpdateChecker.parse(releaseJSON(tag: "v1.2.0", assets: ["Copiator-1.2.0.zip", "Copiator-1.2.0.dmg", "Copiator-1.2.0.sha256"]), repository: repository)
    #expect(release.version == "1.2.0")
    #expect(release.pageURL.absoluteString.hasSuffix("/releases/tag/v1.2.0"))
    // .dmg tercih edilir.
    #expect(release.downloadURL?.lastPathComponent == "Copiator-1.2.0.dmg")

    let zipOnly = try AppUpdateChecker.parse(releaseJSON(tag: "1.3.0", assets: ["Copiator-1.3.0.zip"]), repository: repository)
    #expect(zipOnly.downloadURL?.lastPathComponent == "Copiator-1.3.0.zip")
    #expect(try AppUpdateChecker.parse(releaseJSON(tag: "v2.0.0", assets: []), repository: repository).downloadURL == nil)
}

@Test func ignoresDraftsPrereleasesAndGarbage() {
    #expect(throws: AppUpdateChecker.CheckError.invalidData) {
        try AppUpdateChecker.parse(releaseJSON(tag: "v9.0.0", draft: true, assets: []), repository: repository)
    }
    #expect(throws: AppUpdateChecker.CheckError.invalidData) {
        try AppUpdateChecker.parse(releaseJSON(tag: "v9.0.0-beta", prerelease: true, assets: []), repository: repository)
    }
    #expect(throws: AppUpdateChecker.CheckError.invalidData) {
        try AppUpdateChecker.parse(Data("{\"message\":\"Not Found\"}".utf8), repository: repository)
    }
}

/// "İndir" bağlantısı NSWorkspace ile açılır: yanıttaki sayfa ve indirme adresi yalnızca bu deponun GitHub sürümlerini
/// gösterebilir. Başka site, http, file:// ya da özel URL şeması, başka depo, kullanıcı adı hilesi ve ".." kabul edilmez.
@Test func rejectsReleaseAddressesOutsideTheRepository() throws {
    let badPages = [
        "https://evil.example/berkbb/copiator-mac-universal/releases/tag/v9.0.0",
        "http://github.com/berkbb/copiator-mac-universal/releases/tag/v9.0.0",
        "file:///Applications/Calculator.app",
        "x-apple.systempreferences:com.apple.preference.security",
        "https://github.com.evil.example/berkbb/copiator-mac-universal/releases/tag/v9.0.0",
        "https://github.com@evil.example/berkbb/copiator-mac-universal/releases/tag/v9.0.0",
        "https://github.com:8443/berkbb/copiator-mac-universal/releases/tag/v9.0.0",
        "https://github.com/attacker/copiator-mac-universal/releases/tag/v9.0.0",
        "https://github.com/berkbb/copiator-mac-universal/releases/../../../attacker/repo/releases/tag/v9.0.0",
    ]
    for page in badPages {
        #expect(throws: AppUpdateChecker.CheckError.invalidData, "\(page)") {
            try AppUpdateChecker.parse(releaseJSON(tag: "v9.0.0", assets: ["Copiator-9.0.0.dmg"], page: page), repository: repository)
        }
    }
    let badDownloads = [
        "https://evil.example/Copiator-9.0.0.dmg",
        "file:///Applications/Calculator.app",
        "https://github.com/attacker/repo/releases/download/v9.0.0/Copiator-9.0.0.dmg",
        "https://github.com/berkbb/copiator-mac-universal/releases/tag/v9.0.0",
        "https://github.com/berkbb/copiator-mac-universal/releases/download/../../../../attacker/x.dmg",
    ]
    for download in badDownloads {
        let release = try AppUpdateChecker.parse(releaseJSON(tag: "v9.0.0", assets: ["Copiator-9.0.0.dmg"], download: download), repository: repository)
        #expect(release.downloadURL == nil, "\(download)")
        #expect(release.pageURL.absoluteString == "https://github.com/berkbb/copiator-mac-universal/releases/tag/v9.0.0")
    }
    // GitHub depo adlarında büyük/küçük harf ayırmaz.
    let mixedCase = try AppUpdateChecker.parse(releaseJSON(
        tag: "v9.0.0", assets: ["Copiator-9.0.0.dmg"],
        page: "https://github.com/BerkBB/Copiator-Mac-Universal/releases/tag/v9.0.0",
        download: "https://GitHub.com/BerkBB/Copiator-Mac-Universal/releases/download/v9.0.0/Copiator-9.0.0.dmg"
    ), repository: repository)
    #expect(mixedCase.downloadURL?.lastPathComponent == "Copiator-9.0.0.dmg")
}

@Test func comparesAppVersions() {
    #expect(AppUpdateChecker.isNewer("1.0.1", than: "1.0.0"))
    #expect(AppUpdateChecker.isNewer("v1.0.10", than: "1.0.9"))
    #expect(AppUpdateChecker.isNewer("2.0", than: "1.9.9"))
    #expect(!AppUpdateChecker.isNewer("1.1", than: "1.1.0"))
    #expect(!AppUpdateChecker.isNewer("1.0.0", than: "1.0.1"))
    #expect(AppUpdateChecker.normalizedVersion("v1.2.3") == "1.2.3")
    #expect(AppUpdateChecker.latestReleaseURL(repository: "berkbb/copiator-mac-universal")?.absoluteString
        == "https://api.github.com/repos/berkbb/copiator-mac-universal/releases/latest")
}

@Test func updateChecksumsParsingAndCalculation() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("copiator-test-\(UUID().uuidString).txt")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try "hello copiator".data(using: .utf8)!.write(to: tmp)

    let hex = try UpdateChecksums.sha256(of: tmp)
    #expect(!hex.isEmpty)
    #expect(hex.count == 64)

    let checksumsText = """
    \(hex)  Copiator-1.2.0.dmg
    e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 *Copiator-1.2.0.zip
    """
    let map = UpdateChecksums.parse(checksumsText)
    #expect(map["Copiator-1.2.0.dmg"] == hex)
    #expect(map["Copiator-1.2.0.zip"] == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
}

@Test func updateSignatureVerification() throws {
    let key = Curve25519.Signing.PrivateKey()
    let pubKey = key.publicKey.rawRepresentation.base64EncodedString()

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("copiator-test-dmg-\(UUID().uuidString).bin")
    defer { try? FileManager.default.removeItem(at: tmp) }
    let data = Data(repeating: 0x42, count: 1024)
    try data.write(to: tmp)

    let sig = try key.signature(for: data).base64EncodedString()
    #expect(try UpdateSignature.isValid(fileURL: tmp, signatureBase64: sig, publicKeyBase64: pubKey))

    // Corrupted signature or payload
    let badSig = sig.reversed().map(String.init).joined()
    #expect(try !UpdateSignature.isValid(fileURL: tmp, signatureBase64: badSig, publicKeyBase64: pubKey))

    let otherKey = Curve25519.Signing.PrivateKey()
    let otherPub = otherKey.publicKey.rawRepresentation.base64EncodedString()
    #expect(try !UpdateSignature.isValid(fileURL: tmp, signatureBase64: sig, publicKeyBase64: otherPub))
}

@Test func embeddedUpdatePublicKeyIsValid() throws {
    let infoPlistURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Support/Info.plist")
    let data = try Data(contentsOf: infoPlistURL)
    let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
    let base64Key = plist?["CopiatorUpdatePublicEDKey"] as? String
    let unwrappedKey = try #require(base64Key)
    let keyData = try #require(Data(base64Encoded: unwrappedKey))
    #expect(keyData.count == 32)
    _ = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
}

/// Paket ve içindeki rsync, ad-hoc imzada da sertleştirilmiş çalışma zamanıyla imzalanır: `DYLD_INSERT_LIBRARIES` ile
/// uygulamaya kitaplık yüklenemez. Zaman damgası yalnızca gerçek bir kimlikle istenir.
@Test func bundleSigningAlwaysEnablesTheHardenedRuntime() throws {
    let scripts = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts")
    func lines(_ name: String) throws -> [Substring] {
        try String(contentsOf: scripts.appendingPathComponent(name), encoding: .utf8).split(whereSeparator: \.isNewline)
    }
    let build = try lines("build_app.sh")
    let arguments = try #require(build.first { $0.hasPrefix("SIGN_ARGS=(") })
    #expect(arguments.contains("--options runtime") && !arguments.contains("--timestamp"))
    for name in ["update-rsync.sh", "build-rsync.sh"] {
        let signing = try lines(name).filter { $0.contains("codesign") && $0.contains("--sign ") }
        #expect(!signing.isEmpty, "\(name)")
        for line in signing { #expect(line.contains("--options runtime"), "\(name): \(line)") }
    }
    #expect(try lines("verify_bundle.sh").contains { $0.contains("codesign -d") && $0.contains("runtime") })
}

@Test func parseFindsTheSignatureAndChecksumAssets() throws {
    let release = try AppUpdateChecker.parse(
        releaseJSON(tag: "v9.9.0", assets: ["Copiator-9.9.0.dmg", "Copiator-9.9.0.dmg.sig", "SHA256SUMS.txt"]),
        repository: repository
    )
    #expect(release.downloadURL?.lastPathComponent == "Copiator-9.9.0.dmg")
    #expect(release.signatureURL?.lastPathComponent == "Copiator-9.9.0.dmg.sig")
    #expect(release.checksumsURL?.lastPathComponent == "SHA256SUMS.txt")
    #expect(release.canDownloadAndVerify)

    let bare = try AppUpdateChecker.parse(releaseJSON(tag: "v9.9.0", assets: ["Copiator-9.9.0.dmg"]), repository: repository)
    #expect(bare.signatureURL == nil && bare.checksumsURL == nil)
    #expect(!bare.canDownloadAndVerify)

    // Yalnızca SHA256SUMS.txt taşıyan sürüm uygulama içinde indirilmez: özet dosyası arşivle aynı yerden gelir, imzanın
    // yerini tutmaz.
    let unsigned = try AppUpdateChecker.parse(releaseJSON(tag: "v9.9.0", assets: ["Copiator-9.9.0.dmg", "SHA256SUMS.txt"]), repository: repository)
    #expect(unsigned.signatureURL == nil && unsigned.checksumsURL != nil)
    #expect(!unsigned.canDownloadAndVerify)
}

/// Ağ yerine sabit yanıtlar döndürür; yalnızca `updateDownloadIsVerifiedBeforeItReachesTheDestination` kullanır.
private final class MockUpdateURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responses: [URL: (status: Int, body: Data)] = [:]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let entry = Self.responses[url] ?? (404, Data())
        let response = HTTPURLResponse(url: url, statusCode: entry.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: entry.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test func updateDownloadIsVerifiedBeforeItReachesTheDestination() async throws {
    let key = Curve25519.Signing.PrivateKey()
    let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
    let payload = Data("copiator-verified-dmg-payload".utf8)
    let signature = Data(try key.signature(for: payload).base64EncodedString().utf8)
    let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    let checksums = Data("\(digest)  Copiator-9.9.0.dmg\n".utf8)

    let base = "https://github.com/\(repository)/releases/download/v9.9.0/"
    let dmgURL = URL(string: base + "Copiator-9.9.0.dmg")!
    let sigURL = URL(string: base + "Copiator-9.9.0.dmg.sig")!
    let sumURL = URL(string: base + "SHA256SUMS.txt")!
    let full = AppRelease(version: "9.9.0", pageURL: dmgURL, downloadURL: dmgURL, signatureURL: sigURL, checksumsURL: sumURL)

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockUpdateURLProtocol.self]
    let session = URLSession(configuration: configuration)
    let destination = FileManager.default.temporaryDirectory.appendingPathComponent("copiator-update-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: destination) }
    let finalPath = destination.appendingPathComponent("Copiator-9.9.0.dmg").path

    func verify(_ release: AppRelease, key: String? = publicKey) async throws -> VerifiedUpdateResult {
        try await AppUpdateChecker.downloadAndVerify(
            release: release, destinationDirectory: destination, publicKeyOverride: key, session: session
        )
    }
    func expectRejected(_ expected: AppUpdateChecker.VerifiedDownloadError?, _ release: AppRelease, key: String? = publicKey) async {
        try? FileManager.default.removeItem(at: destination)
        do {
            _ = try await verify(release, key: key)
            Issue.record("the download was accepted")
        } catch let error as AppUpdateChecker.VerifiedDownloadError {
            if let expected { #expect(error == expected) }
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        // Doğrulanmayan dosya hedef klasöre hiç ulaşmamalı.
        #expect(!FileManager.default.fileExists(atPath: finalPath))
    }

    // Geçerli SHA-256 + Ed25519
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), sigURL: (200, signature), sumURL: (200, checksums)]
    let verified = try await verify(full)
    #expect(verified.signatureVerified && verified.checksumVerified)
    #expect(verified.sha256 == digest)
    #expect(try Data(contentsOf: verified.fileURL) == payload)

    // İmzasız sürüm: özet tutsa da reddedilir (özet dosyası arşivle aynı sürümden gelir, kimliği kanıtlamaz).
    await expectRejected(.missingVerificationMetadata, AppRelease(version: "9.9.0", pageURL: dmgURL, downloadURL: dmgURL, checksumsURL: sumURL))
    // Dosya adı indirme adresinden gelir: "..", "." ya da "/" içeren bir ad hedef klasörün dışına çıkamaz.
    let stray = destination.deletingLastPathComponent().appendingPathComponent("copiator-update-stray-\(UUID().uuidString)")
    try Data("kalmalı".utf8).write(to: stray)
    defer { try? FileManager.default.removeItem(at: stray) }
    for name in ["sub/..", "sub/.", "sub%2FCopiator-9.9.0.dmg"] {
        let odd = URL(string: base + name)!
        MockUpdateURLProtocol.responses[odd] = (200, payload)
        await expectRejected(.noDownloadURL, AppRelease(version: "9.9.0", pageURL: dmgURL, downloadURL: odd, signatureURL: sigURL, checksumsURL: sumURL))
    }
    #expect(FileManager.default.fileExists(atPath: stray.path))

    // Değiştirilmiş arşiv: özet tutmaz.
    MockUpdateURLProtocol.responses[dmgURL] = (200, Data("tampered".utf8))
    await expectRejected(nil, full)
    // Özet dosyası da saldırganın elindeyse imza yine reddeder.
    let tamperedDigest = SHA256.hash(data: Data("tampered".utf8)).map { String(format: "%02x", $0) }.joined()
    MockUpdateURLProtocol.responses[sumURL] = (200, Data("\(tamperedDigest)  Copiator-9.9.0.dmg\n".utf8))
    await expectRejected(.signatureInvalid, full)

    // Başka bir anahtarla atılmış imza ve gömülü anahtarın eksikliği.
    MockUpdateURLProtocol.responses = [dmgURL: (200, payload), sigURL: (200, signature), sumURL: (200, checksums)]
    await expectRejected(.signatureInvalid, full, key: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString())
    await expectRejected(.missingPublicKey, full, key: "")

    // Özet tablosunda dosya yoksa, HTTP hatasında ve doğrulama dosyası hiç yoksa indirme reddedilir.
    MockUpdateURLProtocol.responses[sumURL] = (200, Data("\(digest)  Other.dmg\n".utf8))
    await expectRejected(.checksumMismatch(expected: "missing", actual: digest), full)
    MockUpdateURLProtocol.responses[sumURL] = (200, checksums)
    MockUpdateURLProtocol.responses[sigURL] = (500, Data())
    await expectRejected(.downloadFailed(500), full)
    MockUpdateURLProtocol.responses[dmgURL] = (404, Data())
    await expectRejected(.downloadFailed(404), full)
    await expectRejected(.missingVerificationMetadata, AppRelease(version: "9.9.0", pageURL: dmgURL, downloadURL: dmgURL))
    await expectRejected(.noDownloadURL, AppRelease(version: "9.9.0", pageURL: dmgURL, downloadURL: nil, signatureURL: sigURL))
}
