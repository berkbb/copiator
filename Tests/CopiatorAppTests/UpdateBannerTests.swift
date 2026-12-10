// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
@testable import Copiator
@testable import CopiatorCore

/// Güncelleme uyarıları (ana penceredeki bant): yeni Copiator ve yeni rsync sürümünün kendi satırı vardır; yalnızca yeni
/// sürüm bulunduğunda görünür. "Sonra" o sürümü bu oturum için gizler. Ağa çıkmaz.
@Suite(.enabled(if: rsyncURL != nil, "Vendor/rsync/rsync yok"), .serialized)
@MainActor
struct UpdateBannerTests {
    @Test func theAppAndTheEngineEachHaveTheirOwnBannerAndLaterHidesOnlyThatVersion() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let model = fixture.model
        #expect(model.updateBanners.isEmpty, "denetim yapılmadan uyarı yok")
        let quiet: [UpdateState] = [.checking, .upToDate(version: "3.5.2"), .failed(message: "offline"),
                                    .installing(version: "3.5.3"), .installed(version: "3.5.3")]
        for state in quiet {
            model.updateState = state
            #expect(model.updateBanners.isEmpty, "\(state)")
        }
        for state in [AppUpdateState.checking, .upToDate, .failed(message: "offline")] {
            model.appUpdateState = state
            #expect(model.updateBanners.isEmpty, "\(state)")
        }

        let engine = UpdateBanner.engine(latest: "3.5.3", installed: "3.5.2")
        model.updateState = .available(latest: "3.5.3", installed: "3.5.2")
        #expect(model.updateBanners == [engine])
        let page = try #require(URL(string: "https://github.com/berkbb/copiator/releases/tag/v9.0.0"))
        let release = AppRelease(version: "9.0.0", pageURL: page, downloadURL: page, signatureURL: page)
        model.appUpdateState = .available(release)
        #expect(model.updateBanners == [.app(release), engine], "önce Copiator, sonra rsync")

        // İndirme sürerken satır kalır; doğrulanıp Finder'da gösterilince kalkar.
        model.updateDownloadState = .downloading
        #expect(model.updateBanners == [.app(release), engine])
        model.updateDownloadState = .failed("imza")
        #expect(model.updateBanners == [.app(release), engine], "başarısız indirme yeniden denenebilir")
        model.updateDownloadState = .verified(VerifiedUpdateResult(fileURL: fixture.url("Copiator.dmg"), sha256: "ab",
                                                                 signatureVerified: true, checksumVerified: true))
        #expect(model.updateBanners == [engine])
        model.updateDownloadState = .idle

        // "Sonra" yalnızca o sürümü, bu oturumda gizler; daha yeni bir sürüm yeniden görünür.
        model.dismissUpdateBanner(engine)
        #expect(model.updateBanners == [.app(release)])
        model.dismissUpdateBanner(.app(release))
        #expect(model.updateBanners.isEmpty)
        model.updateState = .available(latest: "3.5.4", installed: "3.5.2")
        #expect(model.updateBanners == [.engine(latest: "3.5.4", installed: "3.5.2")])
        let newer = AppRelease(version: "9.0.1", pageURL: page, downloadURL: nil)
        model.appUpdateState = .available(newer)
        #expect(model.updateBanners == [.app(newer), .engine(latest: "3.5.4", installed: "3.5.2")])
    }
}
