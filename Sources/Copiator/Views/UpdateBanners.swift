// SPDX-License-Identifier: GPL-3.0-only
import CopiatorCore
import SwiftUI

/// Pencerenin üstündeki güncelleme uyarısı: yeni Copiator sürümü ya da yeni rsync sürümü.
enum UpdateBanner: Equatable, Identifiable {
    case app(AppRelease)
    case engine(latest: String, installed: String?)

    /// "Sonra" kaydının anahtarı (sürümle): daha yeni bir sürüm çıkınca uyarı yeniden görünür.
    var id: String {
        switch self {
        case .app(let release): "app \(release.version)"
        case .engine(let latest, _): "rsync \(latest)"
        }
    }
}

extension AppModel {
    /// Pencerenin üstünde gösterilecek güncelleme uyarıları: önce Copiator'ın, sonra rsync'in yeni sürümü, her biri kendi
    /// satırında. Açılıştaki sessiz denetimin sonucu böylece yalnızca Ayarlar'da kalmaz. "Sonra" denenler ve doğrulanıp
    /// Finder'da gösterilmiş Copiator sürümü yer almaz.
    var updateBanners: [UpdateBanner] {
        var banners: [UpdateBanner] = []
        if case .available(let release) = appUpdateState {
            if case .verified = updateDownloadState {} else { banners.append(.app(release)) }
        }
        if case .available(let latest, let installed) = updateState { banners.append(.engine(latest: latest, installed: installed)) }
        return banners.filter { !dismissedUpdateBanners.contains($0.id) }
    }

    /// "Sonra": bu sürüm bu oturumda bir daha gösterilmez (sonraki açılışta denetim yine bulursa yeniden görünür).
    func dismissUpdateBanner(_ banner: UpdateBanner) {
        dismissedUpdateBanners.insert(banner.id)
    }
}

/// Güncelleme uyarıları (Arhivar ve Curatare'deki bant): Copiator'ın ve rsync'in kendi satırı ve kendi düğmesi vardır;
/// "Sonra" o sürümü bu oturum için gizler. Her satır tek satırdır (tam metin ipucunda): bant iş listesinin üstündeyken
/// (`safeAreaInset`) yüksekliği genişliğe bağlı olmaz (bkz. `PermissionBanners`).
struct UpdateBanners: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.updateBanners) { banner in
                row(banner)
                Divider()
            }
        }
    }

    private func row(_ banner: UpdateBanner) -> some View {
        HStack(spacing: 12) {
            switch banner {
            case .app(let release):
                let downloading = model.updateDownloadState == .downloading
                let text = downloading ? settings.t(.appUpdateDownloading) : settings.t(.appUpdateAvailable, release.version, AppInfo.version)
                icon(busy: downloading)
                line(text, help: text)
                // Düğme kısa adla ("İndir"): dar sütunda sürüm metnine yer kalsın. Doğrulanabilen sürüm Ayarlar'daki
                // "İndir ve Doğrula (Ed25519)" ile aynı işi yapar (ipucu ve erişilebilirlik adı bunu söyler).
                let action = settings.t(release.canDownloadAndVerify ? .appUpdateDownloadAndVerify : .appUpdateDownload)
                Button(settings.t(.appUpdateDownload)) {
                    if release.canDownloadAndVerify {
                        Task { await model.downloadAndVerifyAppUpdate(release: release) }
                    } else {
                        model.openAppDownload()
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(downloading)
                .fixedSize()
                .help(action)
                .accessibilityLabel(action)
                .accessibilityIdentifier("copiator.update.app.install")
            case .engine(let latest, let installed):
                let text = settings.t(.updateBannerEngine, latest, installed ?? settings.t(.unknown))
                icon(busy: false)
                line(text, help: text + "\n" + settings.t(.updateBuildNote))
                // Bir iş çalışırken ya da başka bir işlem sürerken rsync kurulmaz (Ayarlar'daki düğmeyle aynı koşul).
                Button(settings.t(.updateBannerInstall)) { model.installUpdate() }
                    .buttonStyle(.glassProminent)
                    .disabled(model.runningJobID != nil || model.operation != nil)
                    .fixedSize()
                    .help(settings.t(.updateInstall, latest))
                    .accessibilityLabel(settings.t(.updateInstall, latest))
                    .accessibilityIdentifier("copiator.update.engine.install")
            }
            Button(settings.t(.permissionLater)) { model.dismissUpdateBanner(banner) }
                .buttonStyle(.glass)
                .fixedSize()
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color.accentColor.opacity(0.12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("copiator.update.\(banner.id)")
    }

    @ViewBuilder
    private func icon(busy: Bool) -> some View {
        if busy {
            ProgressView().controlSize(.small)
        } else {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
        }
    }

    private func line(_ text: String, help: String) -> some View {
        Text(text)
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(help)
    }
}
