// SPDX-License-Identifier: GPL-3.0-only
import CryptoKit
import Foundation
import Testing
@testable import CopiatorCore

private let repository = "berkbb/copiator"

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
        "https://evil.example/berkbb/copiator/releases/tag/v9.0.0",
        "http://github.com/berkbb/copiator/releases/tag/v9.0.0",
        "file:///Applications/Calculator.app",
        "x-apple.systempreferences:com.apple.preference.security",
        "https://github.com.evil.example/berkbb/copiator/releases/tag/v9.0.0",
        "https://github.com@evil.example/berkbb/copiator/releases/tag/v9.0.0",
        "https://github.com:8443/berkbb/copiator/releases/tag/v9.0.0",
        "https://github.com/attacker/copiator/releases/tag/v9.0.0",
        "https://github.com/berkbb/copiator/releases/../../../attacker/repo/releases/tag/v9.0.0",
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
        "https://github.com/berkbb/copiator/releases/tag/v9.0.0",
        "https://github.com/berkbb/copiator/releases/download/../../../../attacker/x.dmg",
    ]
    for download in badDownloads {
        let release = try AppUpdateChecker.parse(releaseJSON(tag: "v9.0.0", assets: ["Copiator-9.0.0.dmg"], download: download), repository: repository)
        #expect(release.downloadURL == nil, "\(download)")
        #expect(release.pageURL.absoluteString == "https://github.com/berkbb/copiator/releases/tag/v9.0.0")
    }
    // GitHub depo adlarında büyük/küçük harf ayırmaz.
    let mixedCase = try AppUpdateChecker.parse(releaseJSON(
        tag: "v9.0.0", assets: ["Copiator-9.0.0.dmg"],
        page: "https://github.com/BerkBB/Copiator/releases/tag/v9.0.0",
        download: "https://GitHub.com/BerkBB/Copiator/releases/download/v9.0.0/Copiator-9.0.0.dmg"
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
    #expect(AppUpdateChecker.latestReleaseURL(repository: "berkbb/copiator")?.absoluteString
        == "https://api.github.com/repos/berkbb/copiator/releases/latest")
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

/// Her sürüm iki imza taşır: `.dmg.sig` (1.2.7 ve öncesi bunu ister) ve sürüme bağlı `.dmg.relsig`. Paketleme ikisini de
/// üretip doğrular, yayım ikisini de yükler; imzalanan ileti uygulamadakiyle aynıdır. Uzun sürüm notu etiketlemeden önce
/// CHANGELOG.md bağlantısına indirilir.
@Test func releaseScriptsProduceAndUploadBothSignatures() throws {
    let scripts = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts")
    func text(_ name: String) throws -> String {
        try String(contentsOf: scripts.appendingPathComponent(name), encoding: .utf8)
    }
    func offset(of needle: String, in text: String) throws -> String.Index {
        try #require(text.range(of: needle), "\(needle)").lowerBound
    }
    let package = try text("package.sh")
    let legacySign = try offset(of: #"sign "$DMG_PATH" > "$DMG_PATH.sig" || {"#, in: package)
    let legacyVerify = try offset(of: #"verify "$DMG_PATH" "$(cat "$DMG_PATH.sig")" "$APP_PUBLIC_KEY" || {"#, in: package)
    let releaseSign = try offset(of: #"sign-release "$VERSION" "$DMG_PATH" > "$DMG_PATH.relsig" || {"#, in: package)
    let releaseVerify = try offset(of: #"verify-release "$VERSION" "$DMG_PATH" "$(cat "$DMG_PATH.relsig")" "$APP_PUBLIC_KEY" || {"#, in: package)
    #expect(legacySign < legacyVerify && legacyVerify < releaseSign && releaseSign < releaseVerify)
    for line in package.split(whereSeparator: \.isNewline) where line.contains("SIGNING_TOOL[@]}\" sign") || line.contains("SIGNING_TOOL[@]}\" verify") {
        #expect(line.hasSuffix("exit 1; }"), "\(line)")
    }
    #expect(package.contains(#"rm -f "$DIST/$NAME.zip" "$DIST/$NAME.dmg" "$DIST/$NAME.dmg.sig" "$DIST/$NAME.dmg.relsig""#))

    let release = try text("release.sh")
    #expect(release.contains(#"ASSETS=("dist/$NAME.dmg" "dist/$NAME.dmg.sig" "dist/$NAME.dmg.relsig" "dist/SHA256SUMS.txt")"#))
    #expect(release.contains(#"for asset in "${ASSETS[@]}"; do [ -f "$asset" ] || fail "$asset oluşmadı"; done"#))
    let lengthCheck = try offset(of: #"if [ "$(wc -c < "$NOTES")" -gt 120000 ]; then"#, in: release)
    #expect(release.contains(#"[CHANGELOG.md](https://github.com/%s/blob/%s/CHANGELOG.md)"#))
    #expect(release.contains(#""$VERSION" "$VERSION" "$REPO" "$TAG" > "$NOTES""#))
    #expect(try lengthCheck < offset(of: "cat >> \"$NOTES\" <<'EOF'", in: release))
    #expect(try lengthCheck < offset(of: "run git tag", in: release))

    let signing = try text("update_signing.swift")
    #expect(signing.contains(#"Data("\#(UpdateSignature.messagePrefix)\n\(version)\n\(digest)\n".utf8)"#))
    #expect(String(decoding: UpdateSignature.message(version: "1.2.3", sha256: "ABCDEF"), as: UTF8.self) == "copiator-update-v1\n1.2.3\nabcdef\n")
    for command in [#"case ("sign-release", let args) where args.count == 2:"#, #"case ("verify-release", let args) where args.count == 4:"#,
                    #"case ("sign", let args) where args.count == 1:"#, #"case ("verify", let args) where args.count == 3:"#] {
        #expect(signing.contains(command), "\(command)")
    }
}

@Test func parseFindsTheSignatureAndChecksumAssets() throws {
    let release = try AppUpdateChecker.parse(
        releaseJSON(tag: "v9.9.0", assets: ["Copiator-9.9.0.dmg", "Copiator-9.9.0.dmg.sig", "Copiator-9.9.0.dmg.relsig", "SHA256SUMS.txt"]),
        repository: repository
    )
    #expect(release.downloadURL?.lastPathComponent == "Copiator-9.9.0.dmg")
    // Sürüme bağlı imza `.dmg.relsig` dosyasındadır; `.dmg.sig` yalnızca eski sürümler içindir.
    #expect(release.signatureURL?.lastPathComponent == "Copiator-9.9.0.dmg.relsig")
    #expect(release.checksumsURL?.lastPathComponent == "SHA256SUMS.txt")
    #expect(release.canDownloadAndVerify)

    // Yalnızca eski tür imzayı (`.dmg.sig`) taşıyan sürüm uygulama içinde indirilmez: o imza sürüm numarasını kapsamaz.
    let legacy = try AppUpdateChecker.parse(
        releaseJSON(tag: "v9.9.0", assets: ["Copiator-9.9.0.dmg", "Copiator-9.9.0.dmg.sig", "SHA256SUMS.txt"]), repository: repository
    )
    #expect(legacy.signatureURL == nil && !legacy.canDownloadAndVerify)
    // Etiket düz bir sürüm numarası değilse yanıt reddedilir (sürüm imzalanan iletinin bir satırıdır).
    for tag in ["v9.9.0\n1.0.0", "release", "", "v" + String(repeating: "9", count: 41)] {
        #expect(throws: AppUpdateChecker.CheckError.invalidData, "\(tag)") {
            try AppUpdateChecker.parse(releaseJSON(tag: tag, assets: ["Copiator-9.9.0.dmg"], page: "https://github.com/\(repository)/releases/tag/v9.9.0"), repository: repository)
        }
    }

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
    nonisolated(unsafe) static var requested: [URL] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        Self.requested.append(url)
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
    let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    // İmzalanan ileti: önek, sürüm ve arşivin SHA-256 özeti (Scripts/update_signing.swift `sign-release` ile aynı).
    func releaseSignature(version: String) throws -> Data {
        Data(try key.signature(for: Data("copiator-update-v1\n\(version)\n\(digest)\n".utf8)).base64EncodedString().utf8)
    }
    let signature = try releaseSignature(version: "9.9.0")
    let checksums = Data("\(digest)  Copiator-9.9.0.dmg\n".utf8)

    let base = "https://github.com/\(repository)/releases/download/v9.9.0/"
    let dmgURL = URL(string: base + "Copiator-9.9.0.dmg")!
    let sigURL = URL(string: base + "Copiator-9.9.0.dmg.relsig")!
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

    // Başka bir sürüm için atılmış imza: eski, geçerli imzalı bir arşiv yeni sürüm diye sunulamaz.
    MockUpdateURLProtocol.responses[sigURL] = (200, try releaseSignature(version: "1.0.0"))
    await expectRejected(.signatureInvalid, full)
    // Eski tür imza (yalnızca arşivin baytları) sürüme bağlı imzanın yerini tutmaz.
    MockUpdateURLProtocol.responses[sigURL] = (200, Data(try key.signature(for: payload).base64EncodedString().utf8))
    await expectRejected(.signatureInvalid, full)
    MockUpdateURLProtocol.responses[sigURL] = (200, signature)
    // Sürüm düz bir sürüm numarası değilse hiçbir şey indirilmeden reddedilir.
    MockUpdateURLProtocol.requested = []
    await expectRejected(.signatureInvalid, AppRelease(version: "9.9.0\n1.0.0", pageURL: dmgURL, downloadURL: dmgURL, signatureURL: sigURL, checksumsURL: sumURL))
    #expect(MockUpdateURLProtocol.requested.isEmpty)

    // Yalnızca `.dmg.sig` taşıyan (eski tür) sürüm: `.dmg.relsig` olmadığı için hiçbir şey indirilmeden reddedilir.
    let legacyOnly = try AppUpdateChecker.parse(
        releaseJSON(tag: "v9.9.0", assets: ["Copiator-9.9.0.dmg", "Copiator-9.9.0.dmg.sig", "SHA256SUMS.txt"]), repository: repository
    )
    #expect(legacyOnly.downloadURL == dmgURL)
    MockUpdateURLProtocol.responses[URL(string: base + "Copiator-9.9.0.dmg.sig")!] = (200, Data(try key.signature(for: payload).base64EncodedString().utf8))
    await expectRejected(.missingVerificationMetadata, legacyOnly)
    #expect(MockUpdateURLProtocol.requested.isEmpty)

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

/// rsync derleme betiği macOS'un bash 3.2'siyle configure adımına ulaşır ve yarıda kalan bir derleme hata koduyla biter.
/// 1.3.0–1.3.3'te boş bir dizi `set -u` altında betiği durduruyor, EXIT tuzağı da 0 döndürüyordu; uygulama içi rsync
/// güncellemesi bu yüzden "Derlenen rsync bulunamadı" ile bitiyordu. Ağ kullanmaz: configure'u bilerek duran sahte paket.
@Test func rsyncBuildScriptReachesConfigureAndReportsFailures() throws {
    let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Scripts/build-rsync.sh")
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("CopiatorBuildScript-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: work) }
    let source = work.appendingPathComponent("rsync-0.0.0")
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    try "".write(to: source.appendingPathComponent("configure.sh"), atomically: true, encoding: .utf8)
    let configure = source.appendingPathComponent("configure")
    try "#!/bin/sh\necho stub-configure-ran\nexit 7\n".write(to: configure, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: configure.path)

    func run(_ executable: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
    let tarball = work.appendingPathComponent("rsync-0.0.0.tar.gz").path
    try #require(try run("/usr/bin/tar", ["-czf", tarball, "-C", work.path, "rsync-0.0.0"]).status == 0)
    let options = ["--tarball", tarball, "--tag", "v0.0.0", "--dest", work.appendingPathComponent("out").path]

    let stopped = try run("/bin/bash", [script.path] + options)
    #expect(stopped.status != 0)
    #expect(stopped.output.contains("stub-configure-ran"), "\(stopped.output)")
    #expect(!stopped.output.contains("unbound variable"), "\(stopped.output)")

    // Tanımsız değişken hatası da 0 koduyla bitmemeli.
    let text = try String(contentsOf: script, encoding: .utf8)
    let broken = text.replacingOccurrences(of: "\ntrap cleanup EXIT\n", with: "\ntrap cleanup EXIT\necho \"$COPIATOR_UNDEFINED\"\n")
    try #require(broken != text)
    let brokenScript = work.appendingPathComponent("broken.sh")
    try broken.write(to: brokenScript, atomically: true, encoding: .utf8)
    let unbound = try run("/bin/bash", [brokenScript.path] + options)
    #expect(unbound.output.contains("unbound variable"), "\(unbound.output)")
    #expect(unbound.status != 0)
}
