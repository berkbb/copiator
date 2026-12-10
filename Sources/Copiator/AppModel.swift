// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import CopiatorCore
import Foundation
import Observation
import ServiceManagement
@preconcurrency import UserNotifications

enum EngineStatus: Equatable {
    case checking
    /// `limited`: openrsync ya da eski bir rsync; ilerleme ayrıntısız gösterilir.
    case ready(version: String, limited: Bool)
    case missing
    case blocked
}

enum UpdateState: Equatable {
    case idle
    case checking
    case available(latest: String, installed: String?)
    case upToDate(version: String)
    case installing(version: String)
    case installed(version: String)
    case failed(message: String)
}

/// Uygulama içi indirme ve SHA-256 + Ed25519 doğrulamasının durumu.
enum UpdateDownloadState: Equatable {
    case idle
    case downloading
    case verified(VerifiedUpdateResult)
    case failed(String)
}

enum AppUpdateState: Equatable {
    case idle
    case checking
    case available(AppRelease)
    case upToDate
    case failed(message: String)
}

/// Kuyruğun dışında, pencereyi kapatan tek seferlik işlem (doğrulama, rsync güncellemesi).
struct OperationState: Identifiable {
    let id = UUID()
    let titleKey: LKey
    var progress: Double?
    /// Vazgeç'e basıldı; rsync duruyor.
    var isCancelling = false
}

/// Biten işlemin sonucu: ilerleme penceresi başarıda tamamlanmış görünüp kısa bir an bekler, iptal ve hatada hemen kapanır.
enum OperationOutcome: Equatable {
    case succeeded
    case cancelled
    case failed
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let systemImage: String
    let revealURL: URL?
}

/// Son çalıştırmanın nasıl geri alınacağı.
enum UndoPlan: Equatable {
    /// Anlık görüntülü iş: bu anlık görüntü Çöp Sepeti'ne taşınır.
    case snapshot(String)
    /// Anlık görüntüsüz iş: eklenen `count` öğe Çöp Sepeti'ne taşınır; üzerine yazılan ya da silinen `otherChanges` öğe geri gelmez.
    case created(count: Int, otherChanges: Int)
    /// "Taşı" seçili iş: Çöp'e giden `sources` kaynak dosya önce yerine konur, sonra eklenen `count` öğe Çöp'e taşınır.
    case moved(count: Int, sources: Int, otherChanges: Int)
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var isDestructive = false
    /// Vazgeç düğmesinin başlığı ve eylemi (varsayılan: "Vazgeç", eylemsiz).
    var cancelTitle: String?
    var cancelAction: (() -> Void)?
}

/// Yeni İş sayfası (Finder servisi ya da sürükle-bırak kaynağı önceden doldurabilir). Var olan bir işi düzenlerken
/// `editing` o işin kimliğidir; çoğaltırken sayfa işin ayarlarıyla dolu, yeni bir iş olarak açılır.
struct NewJobRequest: Identifiable {
    let id = UUID()
    var source: URL?
    var destination: URL?
    var options: CopyOptions?
    var editing: TransferJob.ID?
}

/// Rutin düzenleme sayfası (yeni, düzenleme ya da çoğaltma).
struct RoutineEditorRequest: Identifiable {
    let id = UUID()
    var routine: Routine
    /// Kayıtlı bir rutin düzenleniyor (yoksa yeni rutin).
    var isExisting: Bool
}

/// Çakışma kararı sayfası (hedefte aynı adlı dosyalar).
struct ConflictPrompt: Identifiable, Equatable {
    let id: TransferJob.ID
}

/// Finder'da seçilip bir rutine gönderilen öğeler (rutin seçme sayfası).
struct RoutinePickerRequest: Identifiable {
    let id = UUID()
    var items: [URL]
}

/// Bir işin anlık görüntülerine göz atma ve geri yükleme sayfası.
struct SnapshotBrowserRequest: Identifiable {
    let id = UUID()
    var jobID: TransferJob.ID
}

/// Bir hedefin arşiv bütünlüğü sayfası.
struct IntegrityRequest: Identifiable {
    let id = UUID()
    var destination: URL
}

/// İçe aktarılacak rutinler (dosyalardan okunmuş, yeni kimlikli).
struct RoutineImportRequest: Identifiable {
    let id = UUID()
    var routines: [Routine]
    /// Seçilen dosyalardan okunamayanların adları (ötekiler yine içe aktarılabilir).
    var unreadable: [String] = []
}

/// Bir hedefte yinelenen dosyalar sayfası.
struct DuplicatesRequest: Identifiable {
    let id = UUID()
    var destination: URL
}

/// Süren bir bütünlük denetiminin ilerlemesi ve son sonucu.
struct IntegrityProgress: Equatable {
    var files = 0
    var bytes: Int64 = 0
}

enum IntegrityOutcome: Equatable {
    case report(ArchiveIntegrity.Report)
    case failed(String)
}

/// Arka plandaki bir işin iptal bayrağı (ayrı görevden okunur).
nonisolated final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

/// Bir hedef klasörün özeti (doluluk, klasörlere ve uzantılara göre boyut).
struct DestinationSummaryRequest: Identifiable {
    let id = UUID()
    var destination: URL
}

/// Arşivde arama sayfası (bkz. ArchiveSearchViews.swift).
struct ArchiveSearchRequest: Identifiable {
    let id = UUID()
    var destination: URL
}

/// Temizleme aracı: kaynakta olup hedefte aynı içerikte kopyası bulunan dosyaları Çöp Sepeti'ne taşır.
struct CleanupRequest: Identifiable {
    let id = UUID()
    var source: URL?
    var destination: URL?
}

/// Kenar çubuğunun seçimi: ana ekran, bir iş süzgeci ya da bir rutin.
enum SidebarItem: Hashable {
    case home
    case filter(JobFilter)
    case routine(Routine.ID)
}

/// Doğrulama sonucunun gösterimi.
struct VerifyPresentation: Identifiable {
    let id = UUID()
    let jobID: TransferJob.ID
    let jobName: String
    let report: VerifyReport
}

enum JobFilter: String, CaseIterable, Identifiable, Hashable {
    case all, active, paused, finished, failed

    var id: String { rawValue }

    var titleKey: LKey {
        switch self {
        case .all: .filterAll
        case .active: .filterActive
        case .paused: .filterPaused
        case .finished: .filterFinished
        case .failed: .filterFailed
        }
    }

    var systemImage: String {
        switch self {
        case .all: "tray.full"
        case .active: "arrow.triangle.2.circlepath"
        case .paused: "pause.circle"
        case .finished: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    func includes(_ job: TransferJob) -> Bool {
        switch self {
        case .all: true
        case .active: job.status == .waiting || job.status.isActive
        case .paused: job.status == .paused
        case .finished: job.status == .finished
        case .failed: job.status == .failed
        }
    }
}

@Observable
final class AppModel {
    static let shared = AppModel(settings: .shared, processStateFile: AppModel.defaultProcessStateFile)

    /// Çalışan alt süreçlerin kaydı (bkz. `ChildProcessGuard`): çökmeden sonra açılışta yetim rsync durdurulur.
    nonisolated static var defaultProcessStateFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Copiator/running-processes.json")
    }

    let settings: AppSettings

    var engineStatus: EngineStatus = .checking
    private(set) var engineURL: URL?
    private(set) var engineInfo: EngineInfo?
    var updateState: UpdateState = .idle
    var appUpdateState: AppUpdateState = .idle
    var updateDownloadState: UpdateDownloadState = .idle

    private(set) var jobs: [TransferJob] = []
    var selection: Set<TransferJob.ID> = []
    /// Bir süzgeç seçmek iş listesini gösterir.
    var filter: JobFilter = .all { didSet { showsHome = false } }
    /// Kenar çubuğunda Ana Ekran seçili: uygulama onunla açılır ve iş olsa da olmasa da karşılama ekranı gösterilir.
    var showsHome = true
    /// Karşılama ekranı görünüyor (bir rutin seçiliyken onun ayrıntısı görünür).
    var isHomeVisible: Bool { showsHome && selectedRoutineID == nil }
    /// Kopyalama rutinleri (kenar çubuğundaki kütüphane).
    private(set) var routines: [Routine] = []
    /// Kenar çubuğunda seçili rutin (yoksa iş listesi görünür).
    var selectedRoutineID: Routine.ID?
    var routineEditor: RoutineEditorRequest?
    /// Karar bekleyen işin çakışma sayfası.
    var conflictPrompt: ConflictPrompt?
    /// Seçili öğeleri bir rutine gönderme sayfası.
    var routinePicker: RoutinePickerRequest?
    /// Hedef özeti sayfası.
    var summaryRequest: DestinationSummaryRequest?
    var archiveSearch: ArchiveSearchRequest?
    /// Klasör ağacı çıkarılıyor (bkz. `saveFolderTree`).
    private(set) var savingFolderTree = false
    /// Arşivlenmiş kaynakları temizleme sayfası.
    var cleanupRequest: CleanupRequest?
    var snapshotBrowser: SnapshotBrowserRequest?
    var integrityRequest: IntegrityRequest?
    var duplicatesRequest: DuplicatesRequest?
    var routineImport: RoutineImportRequest?
    /// İşleri ve ayarları içe aktarma sayfası (bkz. MoveToMac.swift).
    var setupImport: SetupImportRequest?
    /// Tanılama raporu önizlemesi (bkz. Diagnostics.swift).
    var diagnostics: DiagnosticPresentation?
    /// Dosyayı Çöp Sepeti'ne taşır (testler kendi klasörlerini verir).
    @ObservationIgnored var trashItem: (URL) -> Bool = { SourceTrash.systemTrash($0) }
    /// "Taşı" adımında kaynağı Çöp Sepeti'ne taşır ve Çöp'teki yerini döndürür (testler kendi klasörlerini verir).
    @ObservationIgnored var sourceTrashItem: @Sendable (URL) -> URL? = { SourceTrash.systemTrashLocating($0) }
    /// Öğeyi Çöp'teki yerinden eski yerine taşır (taşıyan çalıştırmayı geri alma; testler kendi işlevlerini verir).
    @ObservationIgnored var putBackItem: (URL, URL) -> Bool = { RunUndo.putBack($0, to: $1) }
    /// Dosyayı varsayılan uygulamasıyla açar ve Finder'da gösterir (arşivde arama; testler kendi işlevlerini verir).
    @ObservationIgnored var openFile: (URL) -> Void = { NSWorkspace.shared.open($0) }
    @ObservationIgnored var revealFile: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    /// "Bitince hedef diski çıkar": hedefin çıkarılabilir birimi ve aynı diskteki birimler (testler sahte bir birim verir).
    @ObservationIgnored var ejectTarget: (URL) -> (volume: URL, disks: [URL])? = { url in
        DiskEject.volume(of: url).map { ($0, DiskEject.siblingVolumes(of: $0)) }
    }
    /// Diski çıkarır; bitince hata iletisiyle (başarıda nil) çağrılır (testler sahte bir çıkarma verir).
    @ObservationIgnored var ejectVolume: (URL, @escaping @Sendable (String?) -> Void) -> Void = DiskEject.eject
    /// Çıkarılmayı bekleyen diskler: birim yolu → isteyen iş ve aynı diskteki birimler.
    @ObservationIgnored private var pendingEjects: [String: (job: TransferJob.ID, disks: [URL])] = [:]
    /// Disk takılınca denetlenecek hedefler: o diske giden işler bitene kadar bekler, böylece denetim yarım ya da geçici
    /// dosyaları değil, yeni kopyaları görür.
    @ObservationIgnored private var pendingIntegrityChecks: [(path: String, volume: URL)] = []
    /// Süren bütünlük denetimleri ve son sonuçlar (hedef yolu → değer).
    var integrityRuns: [String: IntegrityProgress] = [:]
    var integrityResults: [String: IntegrityOutcome] = [:]
    @ObservationIgnored private var integrityFlags: [String: CancelFlag] = [:]
    /// Süren onarımlar ve son onarım sonuçları (hedef yolu → değer).
    var integrityRepairing: Set<String> = []
    var integrityRepairResults: [String: ArchiveIntegrity.RepairReport] = [:]
    @ObservationIgnored private var repairFlags: [String: CancelFlag] = [:]

    /// Kenar çubuğunun seçimi: ana ekran, süzgeç ya da rutin.
    var sidebarSelection: SidebarItem {
        get { selectedRoutineID.map(SidebarItem.routine) ?? (showsHome ? .home : .filter(filter)) }
        set {
            switch newValue {
            case .home:
                showsHome = true
                selectedRoutineID = nil
            case .filter(let filter):
                self.filter = filter
                showsHome = false
                selectedRoutineID = nil
            case .routine(let id):
                selectedRoutineID = id
            }
        }
    }
    private(set) var runningJobID: TransferJob.ID?
    /// Çalışan iş için Duraklat'a basıldı; rsync duruyor.
    private(set) var isPausingRunningJob = false

    var operation: OperationState?
    /// Etkin yedekleme veya işlem sayısı (çıkış onayı ve ⌘Q basılı tutma göstergesi için).
    var activeWorkCount: Int {
        (runningJobID != nil ? 1 : 0) + (operation != nil ? 1 : 0)
    }
    var lastOperationOutcome: OperationOutcome?
    var toast: Toast?
    var alert: AlertItem? { didSet { if alert == nil { schedulePendingConsent() } } }
    var newJobRequest: NewJobRequest? { didSet { if newJobRequest == nil { schedulePendingConsent() } } }
    /// Doğrulama türü seçimi (hızlı / sağlama) bekleyen iş.
    var verifyChoice: TransferJob.ID?
    var verifyPresentation: VerifyPresentation?
    /// Kullanıcının ayrıntılar paneli tercihi (açık/kapalı).
    var showInspector = true

    /// Panel yalnızca iş varken görünür: iş yokken gösterecek bir şeyi yoktur ve karşılama ekranını daraltırdı.
    /// Tercih (`showInspector`) korunur; ilk iş eklenince panel tercihe göre geri gelir.
    var isInspectorVisible: Bool {
        get { showInspector && !jobs.isEmpty }
        set { if !jobs.isEmpty { showInspector = newValue } }
    }

    /// Ayrıntılar panelini açar ya da kapatır (iş yokken bir şey yapmaz).
    func toggleInspector() {
        guard !jobs.isEmpty else { return }
        showInspector.toggle()
    }
    var isDropTargeted = false
    /// Kuyruğa girmeden önce kurallı rotaları taranan rutinler (bkz. `RoutineScan`); kenar çubuğunda "Taranıyor" görünür.
    private(set) var scanningRoutines: Set<Routine.ID> = []

    @ObservationIgnored private let store: JobStore
    /// Kayıt sırası: işler arka planda yazılır (`save`); çıkışta ve `waitUntilIdle` sonunda yazma beklenir.
    @ObservationIgnored private lazy var saveQueue = JobSaveQueue(write: store.save)
    /// Süren rutin taramaları (anahtar her tarama için ayrı); `waitUntilIdle` bunları da bekler.
    @ObservationIgnored private var routineScans: [UUID: (routine: Routine.ID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private let routineStore: RoutineStore
    @ObservationIgnored private var runningTask: Task<Void, Never>?
    @ObservationIgnored private var operationTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var didLaunch = false
    @ObservationIgnored private var consentPending = false
    /// Uyku engeli (`caffeinate -i`, isteğe bağlı `-d` karşılığı); sistemin engel listesinde doğrulanır.
    @ObservationIgnored private let sleepGuard: SleepGuard
    /// Uyku engelinin `pmset -g assertions` çıktısında görünen adı.
    nonisolated static let sleepReason = "Copiator copy job"
    let sleepReason: String
    /// Çalışan işin uyku engeli durumu (iş yokken nil).
    private(set) var sleepStatus: SleepGuard.Status?
    /// Çalışan iş için güç, pil ve ekran önerileri.
    private(set) var powerAdvice: [PowerAdvice] = []
    private(set) var powerSnapshot: PowerSnapshot?
    /// Güç durumu kaynağı; testler sahte bir durum verebilir.
    @ObservationIgnored var powerProvider: () -> PowerSnapshot = PowerSnapshot.current
    /// İş sürerken güç durumunun yeniden denetlenme aralığı.
    @ObservationIgnored var powerCheckInterval: Duration = .seconds(60)
    @ObservationIgnored private var powerMonitor: Task<Void, Never>?
    /// İş bitince gösterilen bildirim (isteğe bağlı bir düğmeyle); testler ve paket dışı çalıştırma için değiştirilebilir.
    @ObservationIgnored var notifier: (_ title: String, _ body: String, _ action: NoticeAction?) -> Void = AppModel.postUserNotification
    /// Motorlar (iş türü → motor); testler sahte bir motor verebilir.
    @ObservationIgnored var engineProvider: (JobKind) -> any TransferEngine = TransferEngines.engine(for:)
    /// Öneriler için cihaz üstü dil modeli (testler sahte bir model verir).
    var suggestionModel: any SuggestionModel = OnDeviceSuggestionModel()
    /// Yerel sunuculardaki modeller (son yoklama; bulut modelleri yok) ve çalışan sunucular.
    var localModels: [LocalModelServer: [String]] = [:]
    var runningServers: Set<LocalModelServer> = []
    /// Testler sahte sunucunun (ya da boş bir portun) numarasını verir; adres her zaman 127.0.0.1'dir.
    @ObservationIgnored var localServerPorts: [LocalModelServer: Int] = [:]

    /// Bildirim izninin son okunan durumu (açılışta sorulur, uygulama öne gelince yeniden okunur).
    var notificationPermission: NotificationPermission = .unknown
    /// Tam Disk Erişimi: true var, false yok, nil bilinmiyor (gerçek uygulama dışında yoklanmaz).
    var fullDiskAccessGranted: Bool? { didSet { refreshFullDiskAccessNeed() } }
    /// Tam Disk Erişimi gerektiren bir iş ya da rutin var mı (izin yokken, kayıtta ve izin yenilenince hesaplanır).
    private(set) var fullDiskAccessNeeded = false
    /// "Sonra" denen izin uyarıları; bu oturum için (sonraki açılışta gerekiyorsa yeniden görünür).
    var dismissedPermissionBanners: Set<PermissionBanner> = []
    /// "Sonra" denen güncelleme uyarıları (`UpdateBanner.id`, sürümle); bu oturum için.
    var dismissedUpdateBanners: Set<String> = []
    /// Uygulama Uygulamalar klasöründen mi açıldı (macOS bildirim iznini yalnızca oradan sunar).
    @ObservationIgnored var isInApplicationsFolder = AppModel.isInApplicationsFolder(Bundle.main.bundleURL)
    /// Ev klasörü (testler sahte bir klasör verir).
    @ObservationIgnored var homeDirectory = FileManager.default.homeDirectoryForCurrentUser
    /// Bir klasörün bulunduğu diskteki boş alan (testler sahte bir değer verir).
    @ObservationIgnored var freeSpace: @Sendable (URL) -> Int64? = { DiskSpace.availableCapacity(at: $0) }
    /// Bir klasörün diski şifreli mi (testler sahte bir yanıt verir).
    @ObservationIgnored var volumeEncryption: (URL) -> Bool? = { DiskSecurity.isEncrypted($0) }
    /// Çalıştırmanın bitiş zamanı ve dolma uyarısı için saat (testler ilerleyen sahte bir saat verir).
    @ObservationIgnored var clock: () -> Date = { Date() }
    /// Ana pencere önde ve görünür mü (izin bandı görünüyor mu; testler sahte bir yanıt verir).
    @ObservationIgnored var isMainWindowVisible: () -> Bool = {
        NSApp?.isActive == true && NSApp.windows.contains { $0.isVisible && $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }
    /// Tam Disk Erişimi gerektiği bu oturumda bildirildi mi (bildirim en çok bir kez gönderilir).
    @ObservationIgnored private var fullDiskAccessAnnounced = false
    /// "Girişte aç" kaydı ve son okunan durumu (bkz. LoginItem.swift).
    @ObservationIgnored var loginItem: any LoginItemService = SMAppService.mainApp
    var loginItemState: LoginItemState = .off

    /// Yapay zekâ önerileri sunulur mu (ayar açık ve bu Mac'te cihaz üstü model var).
    var canSuggestWithAI: Bool { settings.aiSuggestions && suggestionModel.isAvailable }

    /// Eski yedekleri hatırlatır: hedefi verilen diskte (nil: erişilebilen bütün hedefler) olan iş ve rutinlerden son
    /// başarılı yedeği eşikten eski olanlar için tek bir bildirim; aynı öğe için günde en çok bir kez. Hiçbir şeyi
    /// kendiliğinden çalıştırmaz.
    func remindStaleBackups(on volume: URL?, now: Date = Date()) {
        let threshold = settings.backupReminderDays
        guard threshold > 0 else { return }
        let stale = BackupFreshness.stale(jobs: jobs, routines: routines, onDestination: { url in
            if let volume { return TransferJob(source: url, destination: url).usesAsDestination(volume: volume) }
            return FileManager.default.fileExists(atPath: url.path)
        }, now: now, thresholdDays: threshold)
        var reminded = settings.backupRemindedAt
        let due = stale.filter { item in reminded[item.id.uuidString].map { now.timeIntervalSince($0) >= 86_400 } ?? true }
        guard !due.isEmpty else { return }
        for item in due { reminded[item.id.uuidString] = now }
        settings.backupRemindedAt = reminded
        notifier(t(.notifyStaleTitle), staleBody(due), .backUpNow(due.map(\.id)))
    }

    private func staleBody(_ items: [BackupFreshness.Stale]) -> String {
        if items.count == 1, let item = items.first {
            return item.days.map { t(.notifyStaleOne, item.name, $0) } ?? t(.notifyStaleNever, item.name)
        }
        let names = items.prefix(3).map { item in item.days.map { t(.staleDays, item.name, $0) } ?? t(.staleNever, item.name) }
        return t(.notifyStaleMany, items.count, names.joined(separator: ", ") + (items.count > 3 ? "…" : ""))
    }

    /// Ön koşul denetiminin son sonucu (Ayarlar'da gösterilir) ve denetimin sürdüğü.
    var aiChecks: [AIPrerequisites.Check] = []
    var isCheckingAI = false
    /// Apple Intelligence'ın sistem durumu ve deneme modeli (testler kendi değerlerini verir).
    @ObservationIgnored var appleProblem: () -> AIPrerequisites.Problem? = AIPrerequisites.appleProblem
    @ObservationIgnored var appleTestModel: any SuggestionModel = OnDeviceSuggestionModel()

    /// Yapay zekâ önerilerini açar ya da kapatır. Açarken kullanılacak sağlayıcıların (Otomatik'te sıradakilerin) ön
    /// koşulları denetlenir; hiçbiri hazır değilse öneriler kapalı kalır ve sorunlar Ayarlar'da gösterilir.
    @discardableResult
    func setAISuggestions(_ on: Bool) async -> Bool {
        guard on else {
            settings.aiSuggestions = false
            aiChecks = []
            return false
        }
        let ready = await checkAIPrerequisites()
        settings.aiSuggestions = ready
        return ready
    }

    /// Ön koşulları denetler: Apple Intelligence'ın sistem durumu ve yerel sunucuların modelleri, ardından her birine kısa
    /// bir deneme sorusu. En az bir sağlayıcı hazırsa true. Hiçbir sorun hata olarak dışarı taşmaz.
    @discardableResult
    func checkAIPrerequisites() async -> Bool {
        isCheckingAI = true
        defer { isCheckingAI = false }
        var checks: [AIPrerequisites.Check] = []
        for provider in settings.activeProviders {
            if let server = provider.server {
                let check = await AIPrerequisites.checkServer(server, selected: settings.aiModel(for: server), port: localServerPorts[server])
                if let name = check.model, settings.aiModel(for: server).isEmpty { settings.setAIModel(name, for: server) }
                checks.append(check)
            } else {
                checks.append(await AIPrerequisites.checkApple(problem: appleProblem(), model: appleTestModel))
            }
        }
        aiChecks = checks
        await refreshLocalModels()
        updateSuggestionModel()
        return checks.contains(where: \.isReady)
    }

    /// Kullanılacak yerel sunucuların (seçilen ya da Otomatik sıradakiler) modellerini yoklar (yalnızca 127.0.0.1) ve öneri
    /// modelini günceller; seçili model yoksa ilk yerel model seçilir. Yalnızca Apple Intelligence kullanılıyorsa bir şey
    /// yapmaz. Sunucu yanıt vermezse hata gösterilmez: o sağlayıcı kullanılamaz sayılır.
    func refreshLocalModels() async {
        let servers = settings.activeProviders.compactMap(\.server)
        guard !servers.isEmpty else { return }
        for server in servers {
            if let found = await server.models(port: localServerPorts[server]) {
                runningServers.insert(server)
                localModels[server] = found
                if settings.aiModel(for: server).isEmpty, let first = found.first { settings.setAIModel(first, for: server) }
            } else {
                runningServers.remove(server)
                localModels[server] = []
            }
        }
        updateSuggestionModel()
    }

    /// Ayarlardaki sağlayıcıya göre öneri modeli; Otomatik'te sıradaki modellerin zinciri.
    func updateSuggestionModel() {
        if settings.aiProvider == .automatic {
            suggestionModel = FallbackSuggestionModel(settings.automaticProviders.map { (name: sourceName(for: $0), model: model(for: $0)) })
        } else {
            suggestionModel = model(for: settings.aiProvider)
        }
    }

    private func model(for provider: SuggestionProvider) -> any SuggestionModel {
        guard let server = provider.server else { return OnDeviceSuggestionModel() }
        let name = settings.aiModel(for: server)
        return LocalServerSuggestionModel(server: server, model: name, isAvailable: localModels[server]?.contains(name) == true,
                                          port: localServerPorts[server])
    }

    /// Sağlayıcı kullanılabilir mi (Apple Intelligence açık, yerel sunucu çalışıyor ve seçili model yerel)?
    func isReady(_ provider: SuggestionProvider) -> Bool { model(for: provider).isAvailable }

    /// Sağlayıcının adı ("Apple Intelligence", "Ollama · gemma…").
    func sourceName(for provider: SuggestionProvider) -> String {
        guard let server = provider.server, !settings.aiModel(for: server).isEmpty else { return provider.displayName }
        return provider.displayName + " · " + settings.aiModel(for: server)
    }

    /// Önerinin kaynağı: Otomatik'te son yanıtı veren model.
    var suggestionSourceName: String {
        guard settings.aiProvider == .automatic else { return sourceName(for: settings.aiProvider) }
        return (suggestionModel as? FallbackSuggestionModel)?.lastSource ?? t(.settingsAIAutomatic)
    }
    /// Son ilerleme kaydının zamanı: ilerleme diske en çok bu aralıkla yazılır.
    @ObservationIgnored private var lastProgressSave = Date.distantPast
    /// Uygulama kapanıyor: çalışan iş durdurulup "kesildi" olarak kaydedildi, kuyruk ilerlemez.
    @ObservationIgnored private var isTerminating = false
    /// Çalışan işin diski çıkarılıyor: rsync durduruluyor, iş disk takılınca sürecek.
    @ObservationIgnored private var isSuspendingRunningJobForDisk = false
    /// Pil kritik seviyede ve Mac pille çalışıyor: kuyruk bekler (bkz. `holdForBattery`).
    private(set) var batteryHold = false
    /// Pil yüzünden duraklatılan işler; adaptör takılınca sürer.
    @ObservationIgnored private(set) var pausedForBattery: Set<TransferJob.ID> = []
    @ObservationIgnored private var isSuspendingRunningJobForBattery = false
    @ObservationIgnored private var batteryWatch: Task<Void, Never>?
    /// "Kuyruk bitince Mac'i uyut" (tek seferlik; uyutunca ya da vazgeçilince kapanır, kaydedilmez).
    var sleepWhenQueueFinishes = false { didSet { if !sleepWhenQueueFinishes { cancelSleepCountdown() } } }
    /// Uyutmaya kalan saniye (kuyruk bitince başlayan geri sayım sürerken).
    private(set) var sleepCountdown: Int?
    @ObservationIgnored var sleepCountdownSeconds = 60
    @ObservationIgnored var sleepTick: Duration = .seconds(1)
    /// Mac'i uyutur (testler sahte bir işlev verir: bu Mac uyutulmaz).
    @ObservationIgnored var sleeper: () -> Bool = AppModel.putMacToSleep
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    /// Kaynak ve hedefin erişilebilirliği ("disk takılınca başla" işleri için); testler sahte bir denetim verebilir.
    @ObservationIgnored var pathsAvailable: (TransferJob) -> Bool = { $0.pathsAvailable }
    /// Alt süreç kayıt dosyası (yalnızca uygulamada; testlerde nil).
    @ObservationIgnored private let processStateFile: URL?
    /// Dock simgesi ve menü çubuğu için ilerleme bildirimi (uygulama kurar; testlerde nil).
    @ObservationIgnored var onActivityChange: (() -> Void)?

    /// - Parameter routineStore: Rutin kaydı; verilmezse iş kaydının yanındaki routines.json (testler kendi klasörlerini kullanır).
    init(
        settings: AppSettings, store: JobStore = JobStore(), routineStore: RoutineStore? = nil,
        sleepReason: String = AppModel.sleepReason, processStateFile: URL? = nil
    ) {
        self.settings = settings
        self.store = store
        self.routineStore = routineStore ?? RoutineStore(url: store.url.deletingLastPathComponent().appendingPathComponent("routines.json"))
        self.sleepReason = sleepReason
        self.processStateFile = processStateFile
        sleepGuard = SleepGuard(reason: sleepReason)
        loadJobs()
        loadRoutines()
        updateSuggestionModel()
    }

    private func t(_ key: LKey) -> String { settings.t(key) }
    private func t(_ key: LKey, _ arguments: any CVarArg...) -> String {
        String(format: settings.t(key), locale: settings.locale, arguments: arguments)
    }

    // MARK: - Pencere

    @ObservationIgnored private var openMainWindowAction: (() -> Void)?

    func registerWindowOpener(_ action: @escaping () -> Void) {
        openMainWindowAction = action
    }

    /// Ana pencereyi açar (kapalıysa ya da hiç açılmadıysa) ve öne getirir.
    /// Finder servisi uygulamayı penceresiz başlatabilir; Yeni İş sayfasının görünmesi için gerekir.
    func presentMainWindow(attempt: Int = 0) {
        NSApp?.activate()
        guard let openMainWindowAction else {
            // Menü komutları henüz kurulmadıysa (çok erken soğuk açılış) kısa bir süre sonra yeniden dene.
            if attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.presentMainWindow(attempt: attempt + 1) }
            }
            return
        }
        openMainWindowAction()
        DispatchQueue.main.async { self.orderMainWindowFront() }
    }

    /// Soğuk açılışta ya da pencere kapalıyken SwiftUI penceresi henüz oluşmamış olabilir; yaklaşık 2 sn boyunca yeniden dener.
    private func orderMainWindowFront(attempt: Int = 0) {
        let windows = (NSApp?.windows ?? []).filter { $0.canBecomeMain && $0.isVisible }
        guard windows.isEmpty else {
            windows.forEach { $0.orderFrontRegardless() }
            return
        }
        guard attempt < 16 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            self.orderMainWindowFront(attempt: attempt + 1)
        }
    }

    // MARK: - Açılış ve motor

    func launch() async {
        guard !didLaunch else { return }
        didLaunch = true
        let os = ProcessInfo.processInfo.operatingSystemVersion
        AppLog.shared.info(.app, "Copiator \(AppInfo.version) (\(AppInfo.build)) started on macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
        settings.applyAppearance()
        reapOrphanedProcesses()
        refreshShortcutParameters()
        await refreshEngine()
        scheduleNext()
        // Yerel model sunucusu (yalnızca 127.0.0.1; internete istek değildir, izin istenmez).
        await refreshLocalModels()
        // Erişilebilen hedeflerdeki eski yedekler hatırlatılır (günde en çok bir kez).
        remindStaleBackups(on: nil)
        if !settings.updateConsentAsked {
            consentPending = true
            presentPendingConsentIfIdle()
        } else if settings.checkUpdatesAtLaunch {
            await checkForUpdates(interactive: false)
            await checkForAppUpdate(interactive: false)
        }
    }

    private func presentPendingConsentIfIdle() {
        guard consentPending, operation == nil, alert == nil, newJobRequest == nil else { return }
        consentPending = false
        askUpdateConsent()
    }

    private func schedulePendingConsent() {
        guard consentPending else { return }
        Task { @MainActor in self.presentPendingConsentIfIdle() }
    }

    /// İlk açılışta, GitHub'a bağlanmadan önce bir kez izin ister.
    private func askUpdateConsent() {
        alert = AlertItem(
            title: t(.consentTitle),
            message: t(.consentMessage),
            actionTitle: t(.consentAllow),
            action: { [weak self] in self?.respondToUpdateConsent(true) },
            cancelTitle: t(.consentDeny),
            cancelAction: { [weak self] in self?.respondToUpdateConsent(false) }
        )
    }

    func respondToUpdateConsent(_ allow: Bool) {
        settings.updateConsentAsked = true
        settings.checkUpdatesAtLaunch = allow
        guard allow else { return }
        Task {
            await checkForUpdates(interactive: false)
            await checkForAppUpdate(interactive: false)
        }
    }

    @ObservationIgnored private var engineChecked = false
    @ObservationIgnored private var engineProbe: Task<Void, Never>?

    var engineVersion: String? { engineInfo?.version }

    /// Motor henüz denetlenmediyse denetler; süren bir denetim varsa onu bekler.
    func ensureEngine() async {
        if engineChecked { return }
        if let engineProbe {
            await engineProbe.value
            return
        }
        await refreshEngine()
    }

    func refreshEngine() async {
        if let engineProbe {
            await engineProbe.value
            return
        }
        let probe = Task { await self.probeEngine() }
        engineProbe = probe
        await probe.value
        engineProbe = nil
        engineChecked = true
    }

    /// Adaylar sınanır: kullanıcının seçtiği çalışıyorsa her zaman o; aksi hâlde tam özellikli kopyaların en yenisi,
    /// hiçbiri yoksa sistemin rsync'i (kısıtlı kip).
    private func probeEngine() async {
        engineStatus = .checking
        let candidates = EngineLocator.candidates(customPath: settings.customEnginePath, managedDigest: settings.managedEngineDigest)
            .filter { FileManager.default.isExecutableFile(atPath: $0.path) }
        guard !candidates.isEmpty else {
            engineURL = nil
            engineInfo = nil
            engineStatus = .missing
            AppLog.shared.error(.engine, "No executable rsync found")
            return
        }
        var probed: [(url: URL, info: EngineInfo?)] = []
        for url in candidates {
            probed.append((url, await EngineLocator.probe(url)))
        }
        if let chosen = EngineLocator.choose(probed, customPath: settings.customEnginePath) {
            engineURL = chosen.url
            engineInfo = chosen.info
            engineStatus = .ready(version: chosen.info.version, limited: !chosen.info.supportsProgress2)
            AppLog.shared.info(.engine, "rsync \(chosen.info.version) ready (\(chosen.info.supportsProgress2 ? "full" : "limited") mode, "
                + "\(settings.customEnginePath == nil ? "bundled or system" : "custom")), sandbox \(settings.sandboxEngine ? "on" : "off")")
        } else {
            engineURL = candidates.first
            engineInfo = nil
            engineStatus = .blocked
            AppLog.shared.error(.engine, "rsync did not start or did not answer in time")
        }
    }

    // MARK: - rsync güncellemesi

    private var updater: EngineUpdater? {
        // Kullanılan rsync'in sürümü betiğe verilir: paket yazılamadığında betik henüz boş olan yedek klasöre bakıp
        // "kurulu değil" sanmasın. Kullanıcının seçtiği rsync güncellenmediği için onun sürümü verilmez.
        let current = settings.customEnginePath == nil ? engineVersion : nil
        return Bundle.main.url(forResource: "update-rsync", withExtension: "sh").map { EngineUpdater(scriptURL: $0, currentVersion: current) }
    }

    func checkForUpdates(interactive: Bool) async {
        guard let updater, updateState != .checking else { return }
        updateState = .checking
        do {
            let result = try await updater.check()
            let latest = result.latestVersion ?? t(.unknown)
            if result.status == .updateAvailable {
                updateState = .available(latest: latest, installed: result.currentVersion)
                if interactive {
                    alert = AlertItem(
                        title: t(.menuCheckEngineUpdates),
                        message: t(.updateAvailable, latest, result.currentVersion ?? t(.unknown)) + "\n\n" + t(.updateBuildNote),
                        actionTitle: t(.updateInstall, latest),
                        action: { [weak self] in self?.installUpdate() }
                    )
                }
            } else {
                updateState = .upToDate(version: result.currentVersion ?? engineVersion ?? latest)
                if interactive {
                    alert = AlertItem(title: t(.menuCheckEngineUpdates), message: t(.updateUpToDate, engineVersion ?? latest))
                }
            }
        } catch {
            updateState = .failed(message: message(for: error))
            let described = AppLog.describe(error)
            AppLog.shared.warning(.update, "rsync update check failed: \(described.kind)", detail: described.detail)
            if interactive { alert = AlertItem(title: t(.updateFailed), message: message(for: error)) }
        }
    }

    /// rsync yalnızca kaynak kodu yayımlar: kurulum indirir, doğrular ve bu Mac'te derler (birkaç dakika).
    /// Bir iş çalışırken kurulmaz; ilerleme penceresi açıkken iptal edilebilir.
    func installUpdate() {
        guard let updater, runningJobID == nil else { return }
        if case .installing = updateState { return }
        let target: String
        if case .available(let latest, _) = updateState { target = latest } else { target = "" }
        updateState = .installing(version: target)
        perform(.progressUpdatingEngine) { [weak self] in
            guard let self else { return }
            do {
                let result = try await updater.install()
                // Paket yazılamadığı için yedek klasöre kurulan rsync'in özeti kaydedilir: o klasörden yalnızca bu dosya
                // çalıştırılır.
                let managed = EngineLocator.managedEngineDirectory.appendingPathComponent(EngineLocator.executableName)
                if result.status == .installed,
                   result.installedPath.map({ URL(fileURLWithPath: $0).standardizedFileURL.path }) == managed.standardizedFileURL.path {
                    settings.managedEngineDigest = try? UpdateChecksums.sha256(of: managed)
                }
                await refreshEngine()
                let version = engineVersion ?? result.latestVersion ?? target
                updateState = result.status == .installed ? .installed(version: version) : .upToDate(version: version)
                if result.status == .installed { showToast(t(.toastEngineUpdated, version), systemImage: "arrow.down.circle.fill") }
            } catch {
                updateState = .failed(message: message(for: error))
                throw error
            }
        }
    }

    // MARK: - Copiator güncellemesi

    func checkForAppUpdate(interactive: Bool) async {
        guard appUpdateState != .checking else { return }
        appUpdateState = .checking
        do {
            let release = try await AppUpdateChecker.latest(repository: AppInfo.repository)
            if AppUpdateChecker.isNewer(release.version, than: AppInfo.version) {
                appUpdateState = .available(release)
                if interactive {
                    alert = AlertItem(
                        title: t(.menuCheckAppUpdates),
                        message: t(.appUpdateAvailable, release.version, AppInfo.version),
                        actionTitle: t(release.canDownloadAndVerify ? .appUpdateDownloadAndVerify : .appUpdateDownload),
                        action: { [weak self] in
                            guard let self else { return }
                            if release.canDownloadAndVerify {
                                Task { await self.downloadAndVerifyAppUpdate(release: release) }
                            } else {
                                self.openAppDownload()
                            }
                        }
                    )
                }
            } else {
                appUpdateState = .upToDate
                if interactive { alert = AlertItem(title: t(.menuCheckAppUpdates), message: t(.appUpdateUpToDate, AppInfo.version)) }
            }
        } catch {
            let message = (error as? AppUpdateChecker.CheckError) == .noReleases ? t(.appUpdateNoReleases) : error.localizedDescription
            appUpdateState = .failed(message: message)
            let described = AppLog.describe(error)
            // Gizli depo ya da henüz yayımlanmamış sürüm bir hata değildir: bilgi olarak yazılır.
            let level: AppLog.Level = (error as? AppUpdateChecker.CheckError) == .noReleases ? .info : .warning
            AppLog.shared.log(level, .update, "Copiator update check: \(described.kind)", detail: described.detail)
            if interactive { alert = AlertItem(title: t(.updateFailed), message: message) }
        }
    }

    /// Ad-hoc imzalı uygulama kendini kurmaz; indirme bağlantısı (yoksa sürüm sayfası) tarayıcıda açılır.
    func openAppDownload() {
        guard case .available(let release) = appUpdateState else {
            NSWorkspace.shared.open(AppLinks.releases)
            return
        }
        NSWorkspace.shared.open(release.downloadURL ?? release.pageURL)
    }

    /// Sürümü uygulamanın kendisi indirir; SHA-256 ve Ed25519 doğrulanmadan dosya İndirilenler'e taşınmaz.
    func downloadAndVerifyAppUpdate(
        release: AppRelease? = nil,
        using download: (AppRelease) async throws -> VerifiedUpdateResult = { try await AppUpdateChecker.downloadAndVerify(release: $0) }
    ) async {
        let target: AppRelease?
        if let release {
            target = release
        } else if case .available(let available) = appUpdateState {
            target = available
        } else {
            target = nil
        }
        guard let target, updateDownloadState != .downloading else { return }
        updateDownloadState = .downloading
        do {
            let result = try await download(target)
            updateDownloadState = .verified(result)
            revealVerifiedUpdate(result.fileURL)
        } catch {
            let detail = error.localizedDescription
            updateDownloadState = .failed(detail)
            AppLog.shared.error(.update, "Update download or cryptographic verification failed", detail: detail)
            alert = AlertItem(title: t(.updateFailed), message: t(.appUpdateVerifyFailed, detail))
        }
    }

    func openVerifiedUpdate(_ fileURL: URL) {
        NSWorkspace.shared.open(fileURL)
    }

    func revealVerifiedUpdate(_ fileURL: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    /// Önceki oturum çöktüyse ya da zorla kapatıldıysa hâlâ çalışan rsync durdurulur (kuyruk başlamadan önce) ve
    /// kesilen işin günlüğüne yazılır. Sonra bu oturumun alt süreçleri aynı dosyaya kaydedilmeye başlar.
    func reapOrphanedProcesses() {
        guard let processStateFile else { return }
        let reaped = ChildProcessGuard.reapOrphans(stateFile: processStateFile)
        ChildProcessGuard.configure(stateFile: processStateFile)
        guard !reaped.isEmpty else { return }
        let description = reaped.map { "\($0.name) \($0.pid)" }.joined(separator: ", ")
        let interrupted = jobs.filter(\.wasInterrupted).map(\.id)
        for id in interrupted.isEmpty ? Array(jobs.suffix(1).map(\.id)) : interrupted {
            update(id) { $0.appendLog(JobLogEntry(level: .warning, key: .logOrphanStopped, arguments: [description])) }
        }
        save()
    }

    // MARK: - Rutinler

    private func loadRoutines() {
        do {
            routines = try routineStore.load()
        } catch {
            routines = []
            if let backup = routineStore.quarantineCorruptFile() {
                alert = AlertItem(title: t(.errorTitle), message: t(.errorStoreCorrupt, backup.path))
            }
        }
    }

    private func saveRoutines() {
        refreshFullDiskAccessNeed()
        do {
            try routineStore.save(routines)
        } catch {
            alert = AlertItem(title: t(.errorTitle), message: t(.errorSaveFailed, error.localizedDescription))
        }
    }

    /// Kenar çubuğunda rutinlerin sırasını değiştirir (sürükle bırak) ve kaydeder.
    func moveRoutines(from source: IndexSet, to destination: Int) {
        routines.move(fromOffsets: source, toOffset: destination)
        saveRoutines()
    }

    func routine(_ id: Routine.ID) -> Routine? { routines.first { $0.id == id } }

    /// Bir rutinin kuyruktaki işleri (rota sırasıyla).
    func jobs(for routineID: Routine.ID) -> [TransferJob] {
        let order = routine(routineID)?.routes.map(\.id) ?? []
        return jobs.filter { $0.routineID == routineID }
            .sorted { (order.firstIndex(of: $0.routeID ?? UUID()) ?? .max) < (order.firstIndex(of: $1.routeID ?? UUID()) ?? .max) }
    }

    func beginNewRoutine(source: URL? = nil) {
        var routine = Routine(routes: [RoutineRoute(source: source)], options: settings.defaultOptions)
        routine.options.copyMode = .contents
        routine.options.deleteExtraneous = false
        routineEditor = RoutineEditorRequest(routine: routine, isExisting: false)
    }

    func beginEditRoutine(_ id: Routine.ID) {
        guard let routine = routine(id) else { return }
        routineEditor = RoutineEditorRequest(routine: routine, isExisting: true)
    }

    /// Rutinin bir kopyasını düzenleme sayfasında açar (yeni kimlikler, "… kopya" adı).
    func beginDuplicateRoutine(_ id: Routine.ID) {
        guard let original = routine(id) else { return }
        var copy = Routine(name: t(.routineCopyName, original.name), routes: original.routes.map {
            RoutineRoute(source: $0.source, destination: $0.destination, rules: $0.rules)
        }, options: original.options)
        copy.options.rules = nil
        routineEditor = RoutineEditorRequest(routine: copy, isExisting: false)
    }

    /// Rutini denetleyip kaydeder; kuyruktaki çalışmayan işlerini yeni ayarlarla günceller. Silinen rotaların işleri
    /// sıradan iş olarak kalır. - Returns: Sorun varsa açıklaması (sayfa kapanmaz).
    @discardableResult
    func saveRoutine(_ routine: Routine) -> String? {
        var routine = routine
        routine.name = routine.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Diski takılı olmayan rotalar kaydedilir (disk takılınca çalışır); "disk takılınca başla" seçili rutinde yollar
        // hiç denetlenmez.
        if let problem = routine.problems(checkPaths: !routine.options.runWhenConnected, allowUnmounted: true).first {
            return settings.routineProblem(problem)
        }
        routine.updatedAt = Date()
        if let index = routines.firstIndex(where: { $0.id == routine.id }) {
            routine.lastRunAt = routines[index].lastRunAt
            routines[index] = routine
        } else {
            routines.append(routine)
        }
        let routeIDs = Set(routine.routes.map(\.id))
        for index in jobs.indices where jobs[index].routineID == routine.id && !jobs[index].status.isActive {
            if let routeID = jobs[index].routeID, routeIDs.contains(routeID), let route = routine.routes.first(where: { $0.id == routeID }) {
                apply(route, of: routine, to: &jobs[index])
            } else {
                jobs[index].routineID = nil
                jobs[index].routeID = nil
            }
        }
        saveRoutines()
        save()
        selectedRoutineID = routine.id
        showToast(t(.toastRoutineSaved), systemImage: "wand.and.stars")
        refreshShortcutParameters()
        return nil
    }

    func requestDeleteRoutine(_ id: Routine.ID) {
        guard let routine = routine(id) else { return }
        alert = AlertItem(
            title: t(.routineDeleteConfirmTitle),
            message: t(.routineDeleteConfirmMessage, routine.name),
            actionTitle: t(.routineDeleteButton),
            action: { [weak self] in self?.deleteRoutine(id) },
            isDestructive: true
        )
    }

    /// Rutini siler; işleri kuyrukta sıradan iş olarak kalır, kopyalanmış dosyalara dokunulmaz.
    func deleteRoutine(_ id: Routine.ID) {
        routines.removeAll { $0.id == id }
        for index in jobs.indices where jobs[index].routineID == id {
            jobs[index].routineID = nil
            jobs[index].routeID = nil
        }
        if selectedRoutineID == id { selectedRoutineID = nil }
        saveRoutines()
        save()
        refreshShortcutParameters()
    }

    /// Rutini çalıştırır: işi olan her rota kuyruğa bir iş olarak girer (rota başına tek iş; bitmiş iş yeniden sıraya
    /// alınır, bekleyen ya da çalışan iş olduğu gibi kalır). Kopyalama rutininin kurallı rotaları (en az iki tane varsa)
    /// önce birlikte taranır (bkz. `RoutineScan`): hiçbir öğe bulamayan rota kuyruğa girmez. - Returns: Sorun varsa açıklaması.
    @discardableResult
    func runRoutine(_ id: Routine.ID) -> String? {
        guard let routine = routine(id) else { return t(.intentRoutineNotFound) }
        // Diski takılı olmayan rota hata vermez: işi kuyrukta diskini bekler.
        if let problem = routine.problems(checkPaths: !routine.options.runWhenConnected, allowUnmounted: true).first {
            let message = settings.routineProblem(problem)
            alert = AlertItem(title: t(.errorTitle), message: message)
            return message
        }
        // Aynı rutin zaten taranıyorsa ikinci çalıştırma yok sayılır: tarama bitince işi olan rotalar sıraya girecek.
        guard !scanningRoutines.contains(id) else { return nil }
        // Bekleyen ya da çalışan rota işi olduğu gibi kalır (taranmaz) ve bu çalıştırmaya sayılır.
        let busy = Set(jobs.filter { $0.routineID == id && ($0.status.isActive || $0.status == .waiting) }.compactMap(\.routeID))
        let candidates: [(route: RoutineRoute.ID, candidate: RoutineScan.Candidate)] = routine.kind == .copy
            ? routine.routes.compactMap { route in
                guard !busy.contains(route.id), let source = route.source, let destination = route.destination else { return nil }
                return (route.id, RoutineScan.Candidate(source: source, destination: destination, options: routine.jobOptions(for: route)))
            }
            : []
        let all = Set(routine.routes.map(\.id))
        // Tek taranabilen rota önceden taranmaz: boş bir iş, aynı kaynağı iki kez taramaktan ucuzdur.
        guard candidates.filter({ RoutineScan.canScan($0.candidate) }).count > 1 else {
            queueRoutineRun(id, routes: all)
            return nil
        }
        showToast(t(.toastRoutineScanning, routine.name), systemImage: "magnifyingglass")
        scanRoutine(id, candidates.map(\.candidate)) { [weak self] work, alreadyInDestination in
            let idle = Set(candidates.indices.filter { !work.contains($0) }.map { candidates[$0].route })
            self?.queueRoutineRun(id, routes: all.subtracting(idle), alreadyInDestination: alreadyInDestination)
        }
        return nil
    }

    /// Kurallı adayları arka planda tarar; bitince `finish` işi olan adayların indeksleriyle ana iş parçacığında çağrılır.
    /// Hiçbir adayın işi yoksa nedeni de bildirir: öğeler kurallara uyuyor ama kopyaları zaten hedefte mi
    /// (bkz. `RoutineScan.matchesAlreadyInDestination`).
    private func scanRoutine(
        _ id: Routine.ID, _ candidates: [RoutineScan.Candidate],
        finish: @escaping (_ work: Set<Int>, _ alreadyInDestination: Bool) -> Void
    ) {
        let token = UUID()
        let sandboxHome = settings.sandboxEngine ? FileManager.default.homeDirectoryForCurrentUser : nil
        scanningRoutines.insert(id)
        let task = Task { [weak self] in
            let result = try? await Task.detached(priority: .userInitiated) { () -> (work: Set<Int>, alreadyInDestination: Bool) in
                let work = try await RoutineScan.candidatesWithWork(candidates, sandboxHome: sandboxHome)
                guard work.isEmpty else { return (work, false) }
                return (work, try await RoutineScan.matchesAlreadyInDestination(candidates, sandboxHome: sandboxHome))
            }.value
            guard let self else { return }
            routineScans[token] = nil
            if !routineScans.values.contains(where: { $0.routine == id }) { scanningRoutines.remove(id) }
            AppLog.shared.info(.job, "Routine \(AppLog.short(id)) scanned: \(result?.work.count ?? 0) of \(candidates.count) candidates have work")
            if let result { finish(result.work, result.alreadyInDestination) }
        }
        routineScans[token] = (id, task)
    }

    /// Rutinin verilen rotalarını kuyruğa alır; hiçbiri yoksa (taramada hiçbir rota öğe bulamadı) yalnızca bildirir:
    /// kurallara uyan öğelerin kopyası zaten hedefteyse bunu, değilse hiçbir rotaya uyan dosya olmadığını söyler.
    private func queueRoutineRun(_ id: Routine.ID, routes selected: Set<RoutineRoute.ID>, alreadyInDestination: Bool = false) {
        guard var routine = routine(id) else { return }
        let routes = routine.routes.filter { selected.contains($0.id) }
        for route in routes {
            if let index = jobs.firstIndex(where: { $0.routeID == route.id }) {
                guard !jobs[index].status.isActive, jobs[index].status != .waiting else { continue }
                apply(route, of: routine, to: &jobs[index])
                JobQueue.requeue(&jobs[index])
                jobs[index].appendLog(JobLogEntry(level: .info, key: .logRoutineRun, arguments: [routine.name]))
            } else {
                var job = TransferJob(kind: routine.jobKind, source: route.source ?? URL(fileURLWithPath: "/"),
                                      destination: route.destination ?? URL(fileURLWithPath: "/"), options: routine.jobOptions(for: route))
                job.routineID = routine.id
                job.routeID = route.id
                job.routineName = routine.name
                job.appendLog(JobLogEntry(level: .info, key: .logRoutineRun, arguments: [routine.name]))
                jobs.append(job)
            }
        }
        // Çok rotalı rutinde "Taşı": bu çalıştırmanın bütün rota işleri (bekleyen ya da çalışan eski iş dahil) aynı gruba girer;
        // kaynaklar ancak grubun bütün işleri kopyalayınca taşınır (bkz. `completeRoutineMove`). İşi olmayan rota gruba girmez.
        let group: UUID? = routes.count > 1 ? UUID() : nil
        for route in routes {
            if let index = jobs.firstIndex(where: { $0.routeID == route.id }) { jobs[index].moveGroup = group }
        }
        routine.lastRunAt = Date()
        if let index = routines.firstIndex(where: { $0.id == id }) { routines[index] = routine }
        saveRoutines()
        save()
        if routes.isEmpty {
            showNothingToDo(routine.name, alreadyInDestination: alreadyInDestination)
        } else {
            showToast(t(.toastRoutineQueued), systemImage: "play.circle.fill")
        }
        scheduleNext()
    }

    /// Finder'da seçilen öğeleri bir rutine göndermek için rutin seçme sayfasını açar.
    func beginSendToRoutine(_ items: [URL]) {
        guard !items.isEmpty else { return }
        routinePicker = RoutinePickerRequest(items: items)
    }

    func beginCleanup(source: URL? = nil, destination: URL? = nil) {
        cleanupRequest = CleanupRequest(source: source, destination: destination)
    }

    func showDestinationSummary(_ destination: URL) {
        summaryRequest = DestinationSummaryRequest(destination: destination)
    }

    /// Hedefin klasör ağacını Markdown olarak yazar (bkz. `FolderTree`); hedef yalnızca okunur.
    func saveFolderTree(of root: URL, to url: URL) async {
        savingFolderTree = true
        defer { savingFolderTree = false }
        let strings = settings.strings, language = settings.languageCode, locale = settings.locale
        let output = await Task.detached(priority: .userInitiated) {
            FolderTree.markdown(of: root, text: { key, arguments in
                String(format: strings.string(key, language: language), locale: locale, arguments: arguments.map { $0 as CVarArg })
            })
        }.value
        do {
            try Data(output.text.utf8).write(to: url, options: .atomic)
            showToast(t(.toastFolderTreeSaved), systemImage: "list.bullet.indent")
        } catch {
            alert = AlertItem(title: t(.errorTitle), message: t(.folderTreeFailed, error.localizedDescription))
        }
    }

    // MARK: - Arşivde arama (bkz. ArchiveSearch)

    func showArchiveSearch(_ destination: URL) {
        archiveSearch = ArchiveSearchRequest(destination: destination)
    }

    /// Arşivdeki öğeyi Finder'da gösterir.
    func revealArchived(_ url: URL) {
        revealFile(url)
    }

    /// Arşivdeki dosyayı varsayılan uygulamasıyla açar. Açılınca kod çalıştırabilen türler açılmaz: Finder'da gösterilir
    /// ve nedeni söylenir.
    func openArchived(_ url: URL) {
        if let kind = OpenSafety.executableKind(of: url) {
            alert = AlertItem(title: t(.warningTitle), message: t(.archiveSearchOpenRefused, OpenSafety.visibleName(url.lastPathComponent), kind))
            revealArchived(url)
            return
        }
        openFile(url)
    }

    /// Arşivdeki öğenin bir kopyasını seçilen yere yazar (arşiv yalnızca okunur).
    @discardableResult
    func copyArchived(_ url: URL, to target: URL) -> Bool {
        do {
            try FileManager.default.copyItem(at: url, to: target)
            showToast(t(.toastArchiveCopied), systemImage: "square.and.arrow.down")
            return true
        } catch {
            alert = AlertItem(title: t(.errorTitle), message: t(.archiveSearchActionFailed, error.localizedDescription))
            return false
        }
    }

    /// Onaydan sonra arşivdeki öğeyi Çöp Sepeti'ne taşır (kalıcı silme yok); bitince `done` çağrılır.
    func requestTrashArchived(_ url: URL, done: @escaping () -> Void = {}) {
        alert = AlertItem(title: t(.archiveSearchTrashTitle), message: t(.archiveSearchTrashMessage, OpenSafety.visibleName(url.lastPathComponent)),
                          actionTitle: t(.archiveSearchTrashButton), action: { [weak self] in
            guard let self else { return }
            if trashItem(url) {
                showToast(t(.toastArchiveTrashed), systemImage: "trash")
            } else {
                alert = AlertItem(title: t(.errorTitle), message: t(.archiveSearchActionFailed, OpenSafety.visibleName(url.path)))
            }
            done()
        }, isDestructive: true)
    }

    /// Rutinleri (`ids` nil ise hepsini) dışa aktarma verisi.
    func exportRoutines(_ ids: Set<Routine.ID>? = nil, to url: URL) {
        do {
            try RoutineTransfer.export(ids.map { ids in routines.filter { ids.contains($0.id) } } ?? routines).write(to: url, options: .atomic)
            showToast(t(.toastRoutinesExported), systemImage: "square.and.arrow.up")
        } catch {
            alert = AlertItem(title: t(.exportRoutinesFailed), message: error.localizedDescription)
        }
    }

    /// Bir rutin dosyasını okur ve içe aktarma sayfasını açar; okunamazsa nedenini bildirir.
    func beginRoutineImport(from url: URL) { beginRoutineImport(from: [url]) }

    /// Seçilen rutin dosyalarını okur ve hepsinin rutinlerini tek içe aktarma sayfasında açar. Aynı ad iki dosyada geçse
    /// de sıra numarası alır. Okunamayan dosyalar sayfada adlarıyla bildirilir; hiçbiri okunamazsa ilkinin nedeni bildirilir.
    func beginRoutineImport(from urls: [URL]) {
        var read: [Routine] = []
        var names = Set(routines.map(\.name))
        var unreadable: [String] = []
        var firstFailure: LKey?
        for url in urls {
            do {
                let found = try RoutineTransfer.read(try Data(contentsOf: url), existingNames: names)
                guard !found.isEmpty else { throw RoutineTransfer.Failure.notRoutines }
                read += found
                names.formUnion(found.map(\.name))
            } catch {
                unreadable.append(url.lastPathComponent)
                guard firstFailure == nil else { continue }
                firstFailure = switch error as? RoutineTransfer.Failure {
                case .newerVersion: .importNewer
                case .tooLarge: .importTooLarge
                default: .importInvalid
                }
            }
        }
        guard !read.isEmpty else {
            alert = AlertItem(title: t(.importFailedTitle), message: t(firstFailure ?? .importInvalid))
            return
        }
        routineImport = RoutineImportRequest(routines: read, unreadable: unreadable)
    }

    /// Rutinleri kaydeder; kaydedilemeyenlerin nedeni (rutin kimliğine göre) döner.
    func importRoutines(_ imported: [Routine]) -> [Routine.ID: String] {
        var failures: [Routine.ID: String] = [:]
        for var routine in imported {
            // Onay isteyen seçimler dosyadan gelmez ve içe aktarılan rutin disk takılınca kendiliğinden başlamaz.
            routine.options = routine.options.sanitizedForImport()
            routine.options.runWhenConnected = false
            if let problem = saveRoutine(routine) { failures[routine.id] = problem }
        }
        let count = imported.count - failures.count
        if count > 0 { showToast(t(.importDone, count), systemImage: "square.and.arrow.down") }
        return failures
    }

    func showDuplicates(_ destination: URL) {
        duplicatesRequest = DuplicatesRequest(destination: destination)
    }

    /// Yinelenen dosyaların fazlalarını Çöp'e taşır (her grupta seçilen dosya kalır; değişmiş dosyalara dokunulmaz).
    func trashDuplicates(_ groups: [(group: DuplicateFinder.Group, keep: String)], in destination: URL) -> (moved: Int, skipped: [String]) {
        let result = DuplicateFinder.trashExtras(groups, in: destination, trash: trashItem)
        showToast(t(.duplicatesDone, result.moved, result.skipped.count), systemImage: "trash")
        return result
    }

    func showIntegrity(_ destination: URL) {
        integrityRequest = IntegrityRequest(destination: destination)
    }

    /// Hedefin arşiv bütünlüğünü arka planda denetler (aynı hedef için bir denetim sürüyorsa yenisi başlamaz); bitince
    /// sonuç saklanır ve "iş bitince bildirim" açıksa bildirilir. Hiçbir dosya değiştirilmez, yalnızca liste yazılır.
    func startIntegrityCheck(_ destination: URL) {
        let key = destination.path
        guard integrityFlags[key] == nil, repairFlags[key] == nil else { return }
        let flag = CancelFlag()
        integrityFlags[key] = flag
        integrityRuns[key] = IntegrityProgress()
        integrityResults[key] = nil
        integrityRepairResults[key] = nil
        Task { [weak self] in
            let outcome: IntegrityOutcome?
            do {
                let report = try await Task.detached(priority: .utility) {
                    try ArchiveIntegrity.check(destination, progress: { files, bytes in
                        Task { @MainActor [weak self] in
                            if self?.integrityRuns[key] != nil { self?.integrityRuns[key] = IntegrityProgress(files: files, bytes: bytes) }
                        }
                    }, isCancelled: { flag.isCancelled })
                }.value
                outcome = .report(report)
            } catch is CancellationError {
                outcome = nil
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            self?.finishIntegrityCheck(key, outcome: outcome)
        }
    }

    func cancelIntegrityCheck(_ destination: URL) {
        integrityFlags[destination.path]?.cancel()
    }

    /// Son denetimin bozuk bulduğu dosyaları arka planda sağlam kopyalarından onarır (bkz. `ArchiveIntegrity.repair`);
    /// bitince onarılan ve denetimden sonra değişen dosyalar denetim sonucundan çıkar. Denetim ya da onarım sürerken
    /// başlamaz.
    func repairCorrupted(_ destination: URL) {
        let key = destination.path
        guard integrityFlags[key] == nil, repairFlags[key] == nil, case .report(let report)? = integrityResults[key],
              !report.corrupted.isEmpty else { return }
        let flag = CancelFlag()
        repairFlags[key] = flag
        integrityRepairing.insert(key)
        integrityRepairResults[key] = nil
        let corrupted = report.corrupted
        let sources = ArchiveIntegrity.repairSources(for: destination, jobs: jobs, routines: routines)
        Task { [weak self] in
            let result = try? await Task.detached(priority: .utility) {
                try ArchiveIntegrity.repair(corrupted, in: destination, searching: sources, isCancelled: { flag.isCancelled })
            }.value
            self?.finishRepair(key, result: result)
        }
    }

    func cancelRepair(_ destination: URL) {
        repairFlags[destination.path]?.cancel()
    }

    private func finishRepair(_ key: String, result: ArchiveIntegrity.RepairReport?) {
        repairFlags[key] = nil
        integrityRepairing.remove(key)
        ejectIdleDisks()
        considerSleepAfterQueue()
        guard let result else { return }
        integrityRepairResults[key] = result
        if case .report(var report)? = integrityResults[key] {
            report.corrupted.removeAll { result.repaired[$0] != nil || result.changed.contains($0) }
            integrityResults[key] = .report(report)
        }
        showToast(t(.integrityRepaired, result.repaired.count), systemImage: "wrench.and.screwdriver")
    }

    private func finishIntegrityCheck(_ key: String, outcome: IntegrityOutcome?) {
        switch outcome {
        case .report(let report)?:
            AppLog.shared.log(report.hasProblems ? .warning : .info, .integrity, "Integrity check finished: \(report.corrupted.count) damaged, "
                              + "\(report.missing.count) missing, \(report.unreadable.count) unreadable")
        case .failed(let message)?:
            AppLog.shared.error(.integrity, "Integrity check failed", detail: message)
        case nil:
            AppLog.shared.info(.integrity, "Integrity check stopped")
        }
        integrityFlags[key] = nil
        integrityRuns[key] = nil
        integrityResults[key] = outcome
        ejectIdleDisks()
        considerSleepAfterQueue()
        guard settings.notifyOnFinish, let outcome else { return }
        let name = OpenSafety.visibleName((key as NSString).lastPathComponent)
        switch outcome {
        case .report(let report) where report.hasProblems:
            notifier(t(.notifyIntegrityTitle), t(.notifyIntegrityProblems, name, report.corrupted.count, report.missing.count, report.unreadable.count),
                     .showIntegrity(key))
        case .report(let report):
            notifier(t(.notifyIntegrityTitle), t(.notifyIntegrityIntact, name, report.intact + report.added + report.updated), nil)
        case .failed(let message):
            notifier(t(.notifyIntegrityTitle), t(.notifyIntegrityFailed, name, message), .showIntegrity(key))
        }
    }

    func showSnapshots(_ id: TransferJob.ID) {
        snapshotBrowser = SnapshotBrowserRequest(jobID: id)
    }

    /// Anlık görüntüdeki bir öğeyi asıl yerine (`folder` nil) ya da seçilen klasöre geri yükler: kuyruğa sıradan bir
    /// kopyalama işi eklenir (aynı adlı dosya sorulur, hiçbir şey silinmez). Asıl yerin klasörü silinmişse yeniden kurulur.
    /// - Returns: İş eklenemediyse nedeni.
    @discardableResult
    func restore(_ relativePath: String, from snapshot: SnapshotRestore.Snapshot, of jobID: TransferJob.ID, to folder: URL? = nil) -> String? {
        guard let job = job(jobID) else { return nil }
        let target = folder ?? SnapshotRestore.originalFolder(of: relativePath, job: job)
        if folder == nil { try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true) }
        let restore = SnapshotRestore.restoreJob(relativePath, from: snapshot, of: job, to: target)
        if let message = addJob(source: restore.source, destination: restore.destination, options: restore.options) { return message }
        if let id = jobs.last?.id {
            let item = relativePath.isEmpty ? job.source.lastPathComponent : relativePath
            update(id) { $0.appendLog(JobLogEntry(level: .info, key: .logRestoreFrom, arguments: [snapshot.name, item])) }
            save()
        }
        showToast(t(.toastRestoreQueued), systemImage: "clock.arrow.circlepath")
        return nil
    }

    /// Rutini seçilen öğelerle çalıştırır: her rota, rotanın kaynak klasörü yerine öğelerin bulunduğu klasörde yalnızca bu
    /// öğelere kurallarını ve yerleşimini uygular. Her (klasör, rota) için kuyruğa tek seferlik bir iş girer; rutinin
    /// kendi işleri değişmez. Hedefi takılı olmayan bir diskte olan rotanın işi de "Çalıştır"daki gibi kuyruğa girer ve diskini
    /// bekler; öteki rotalar çalışır. Kurallı işler önce birlikte taranır: seçilen öğelerden hiçbirini almayan rota kuyruğa
    /// girmez (bkz. `RoutineScan`). - Returns: Sorun varsa açıklaması.
    @discardableResult
    func runRoutine(_ id: Routine.ID, on items: [URL]) -> String? {
        guard let routine = routine(id) else { return t(.intentRoutineNotFound) }
        let items = items.map(\.standardizedFileURL).filter { FileManager.default.fileExists(atPath: $0.path) }
        func fail(_ message: String) -> String {
            alert = AlertItem(title: t(.errorTitle), message: message)
            return message
        }
        guard !items.isEmpty else { return fail(t(.sendToRoutineNoItems)) }
        guard routine.kind == .copy else { return fail(t(.sendToRoutineSync)) }
        let problems = routine.problems(checkPaths: false).filter {
            if case .missingSource = $0 { return false }
            return true
        }
        if let problem = problems.first { return fail(settings.routineProblem(problem)) }
        let groups = Dictionary(grouping: items) { $0.deletingLastPathComponent() }.sorted { $0.key.path < $1.key.path }
        var added: [TransferJob] = []
        for route in routine.routes {
            guard let destination = route.destination else { continue }
            for (folder, members) in groups {
                // Takılı olmayan diskteki hedef hata değildir (iş diskini bekler); Mac'te ya da takılı diskte olmayan klasör sorundur.
                if let problem = JobValidation.check(source: folder, destination: destination, copyMode: .contents, allowUnmounted: true) {
                    return fail(settings.result(JobResult(kind: RsyncEngine.resultKind(for: problem))))
                }
                var options = routine.jobOptions(for: route)
                options.selectedItems = members.map(\.lastPathComponent).sorted()
                options.runWhenConnected = false
                var job = TransferJob(source: folder, destination: destination, options: options)
                job.routineID = routine.id
                job.routineName = routine.name
                job.appendLog(JobLogEntry(level: .info, key: .logRoutineOnItems, arguments: [routine.name, String(members.count)]))
                added.append(job)
            }
        }
        let candidates = added.map { RoutineScan.Candidate(source: $0.source, destination: $0.destination, options: $0.options) }
        guard candidates.filter(RoutineScan.canScan).count > 1 else {
            queueSentItems(added, routineID: routine.id, routineName: routine.name)
            return nil
        }
        showToast(t(.toastRoutineScanning, routine.name), systemImage: "magnifyingglass")
        let sent = added, routineID = routine.id, routineName = routine.name
        scanRoutine(routineID, candidates) { [weak self] work, alreadyInDestination in
            self?.queueSentItems(sent.indices.filter(work.contains).map { sent[$0] }, routineID: routineID, routineName: routineName,
                                 alreadyInDestination: alreadyInDestination)
        }
        return nil
    }

    /// Rutine gönderilen öğelerin işlerini kuyruğa alır; iş yoksa (seçilenlerden hiçbiri bir rotaya uymadı) yalnızca bildirir.
    private func queueSentItems(_ added: [TransferJob], routineID: Routine.ID, routineName: String, alreadyInDestination: Bool = false) {
        guard routine(routineID) != nil else { return }
        var added = added
        // Birden çok iş (rota ya da klasör) varsa "Taşı" hepsi bitince taşır.
        if added.count > 1 {
            let group = UUID()
            for index in added.indices { added[index].moveGroup = group }
        }
        jobs += added
        save()
        if added.isEmpty {
            showNothingToDo(routineName, alreadyInDestination: alreadyInDestination)
        } else {
            showToast(t(.toastRoutineQueued), systemImage: "play.circle.fill")
        }
        scheduleNext()
    }

    /// İş açmayan rutin çalıştırmasının bildirimi: kopyaları zaten hedefte olan öğeler "uymuyor" diye bildirilmez.
    private func showNothingToDo(_ routineName: String, alreadyInDestination: Bool) {
        if alreadyInDestination {
            showToast(t(.toastRoutineAlreadyInDestination, routineName), systemImage: "checkmark.circle")
        } else {
            showToast(t(.toastRoutineNothingMatched, routineName), systemImage: "tray")
        }
    }

    /// Çakışma kararlarını kaydeder ve işi yeniden sıraya alır. `remember` verilirse karar işin (rutin işinde rutinin)
    /// ayarı olur; sonraki çalıştırmalarda sorulmaz.
    func resolveConflicts(_ id: TransferJob.ID, resolution: ConflictResolution, remember: ConflictPolicy?) {
        guard let job = job(id) else { return }
        update(id) {
            // Önceki çalıştırmalarda verilmiş kararlar saklı kalır; sayfada yalnızca kararı verilmemiş olanlar vardı.
            var merged = $0.conflictResolution ?? ConflictResolution()
            merged.decisions.merge(resolution.decisions) { _, new in new }
            merged.others = resolution.others ?? merged.others
            $0.conflictResolution = merged
            $0.pendingConflicts = nil
            $0.options.suggestsRememberingConflictChoice = false
            if let remember { $0.options.conflictPolicy = remember }
            JobQueue.requeue(&$0)
            $0.appendLog(JobLogEntry(level: .info, key: .logConflictsDecided))
        }
        if let routineID = job.routineID, let index = routines.firstIndex(where: { $0.id == routineID }) {
            if let remember { routines[index].options.conflictPolicy = remember }
            routines[index].options.suggestsRememberingConflictChoice = false
            saveRoutines()
        }
        if conflictPrompt?.id == id { conflictPrompt = nil }
        save()
        scheduleNext()
    }

    /// Klasör çakışması kararlarını kaydeder ve işi yeniden sıraya alır. `remember` verilirse karar işin klasör ayarı olur.
    func resolveFolderConflicts(_ id: TransferJob.ID, resolution: FolderConflictResolution, remember: FolderConflictPolicy?) {
        guard let job = job(id) else { return }
        update(id) {
            var merged = $0.folderConflictResolution ?? FolderConflictResolution()
            merged.decisions.merge(resolution.decisions) { _, new in new }
            merged.others = resolution.others ?? merged.others
            $0.folderConflictResolution = merged
            $0.pendingFolderConflicts = nil
            if let remember { $0.options.folderConflictPolicy = remember }
            JobQueue.requeue(&$0)
            $0.appendLog(JobLogEntry(level: .info, key: .logConflictsDecided))
        }
        // Rutin işinin seçenekleri her çalıştırmada rutinden gelir: hatırlanan karar rutinin ayarı olur.
        if let remember, let routineID = job.routineID, let index = routines.firstIndex(where: { $0.id == routineID }) {
            routines[index].options.folderConflictPolicy = remember
            saveRoutines()
        }
        if conflictPrompt?.id == id { conflictPrompt = nil }
        save()
        scheduleNext()
    }

    /// "Klasörü sor" kararlarını kaydeder ve işi yeniden sıraya alır. `remember` (yol → klasör) verilen seçimler rotanın
    /// öğrenilmiş klasörleri olur: benzer adlı dosyalar sonraki çalıştırmalarda sorulmaz.
    func resolvePlacements(_ id: TransferJob.ID, resolution: PlacementResolution, remember: [String: String]) {
        guard let job = job(id) else { return }
        var learned: [String: String] = [:]
        for (path, folder) in remember {
            if let key = PlacementMemory.key(for: path) { learned[key] = PlacementResolution.clean(folder) }
        }
        update(id) {
            var merged = $0.placementResolution ?? PlacementResolution()
            merged.folders.merge(resolution.folders.mapValues(PlacementResolution.clean)) { _, new in new }
            merged.skipped.formUnion(resolution.skipped)
            // Yeni adlar yalnızca bu dosyalar için geçerlidir ("Hatırla" adı öğrenmez); güvenli bir ada dönüşmeyen ad atılır.
            merged.names.merge(resolution.names.filter { !RoutePlacement.component($0.value).isEmpty }) { _, new in new }
            // Seçilen tarihler yalnızca bu dosyalar için; okunamayan tarih atılır (dosya yeniden sorulur).
            merged.dates.merge(resolution.dates.filter { PlacementDate.components($0.value) != nil }) { _, new in new }
            $0.placementResolution = merged
            $0.pendingPlacements = nil
            $0.options.placement?.learnedFolders.merge(learned) { _, new in new }
            JobQueue.requeue(&$0)
            $0.appendLog(JobLogEntry(level: .info, key: .logPlacementsDecided))
        }
        if !learned.isEmpty, let routineID = job.routineID, let index = routines.firstIndex(where: { $0.id == routineID }),
           let route = routines[index].routes.firstIndex(where: { $0.id == job.routeID }) {
            routines[index].routes[route].placement.learnedFolders.merge(learned) { _, new in new }
            saveRoutines()
        }
        if conflictPrompt?.id == id { conflictPrompt = nil }
        save()
        scheduleNext()
    }

    /// Karar bekleyen işler.
    var jobsAwaitingDecision: [TransferJob] { jobs.filter(\.isAwaitingDecision) }

    /// Rotanın güncel ayarlarını işe yazar (kaynak, hedef, seçenekler, rutin adı).
    private func apply(_ route: RoutineRoute, of routine: Routine, to job: inout TransferJob) {
        if let source = route.source { job.source = source }
        if let destination = route.destination { job.destination = destination }
        job.kind = routine.jobKind
        job.options = routine.jobOptions(for: route)
        job.routineName = routine.name
    }

    /// Bir rotanın kuru çalıştırması: hangi dosyaların kopyalanacağı.
    func previewRoute(_ route: RoutineRoute, of routine: Routine) async -> VerifyReport? {
        guard let source = route.source, let destination = route.destination else { return nil }
        return await preview(source: source, destination: destination, options: routine.jobOptions(for: route), kind: routine.jobKind)
    }

    // MARK: - İş kuyruğu: kayıt

    private func loadJobs() {
        do {
            var restored = JobQueue.restoredAfterLaunch(try store.load())
            for index in restored.indices where restored[index].wasInterrupted && restored[index].status == .paused {
                restored[index].appendLog(JobLogEntry(level: .warning, key: .logInterrupted))
                if settings.resumeInterruptedAtLaunch { JobQueue.requeue(&restored[index]) }
            }
            jobs = restored
        } catch {
            jobs = []
            if let backup = store.quarantineCorruptFile() {
                alert = AlertItem(title: t(.errorTitle), message: t(.errorStoreCorrupt, backup.path))
            }
        }
    }

    /// İşleri kaydeder. Yazma arka planda yapılır (bütün işler tek dosyaya yazıldığı için uzun listede ana iş parçacığını
    /// bekletirdi) ve art arda gelen kayıtlardan yalnızca en yenisi diske gider. Uygulama kapanırken ve `waitUntilIdle`
    /// sonunda `flushSaves()` yazmanın bitmesini bekler.
    func save() {
        refreshFullDiskAccessNeed()
        saveQueue.saveSoon(jobs) { [weak self] error in
            let message = error.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                self.alert = AlertItem(title: self.t(.errorTitle), message: self.t(.errorSaveFailed, message))
            }
        }
    }

    func job(_ id: TransferJob.ID) -> TransferJob? { jobs.first { $0.id == id } }

    var visibleJobs: [TransferJob] { jobs.filter(filter.includes) }

    func count(for filter: JobFilter) -> Int { jobs.lazy.filter(filter.includes).count }

    var selectedJobs: [TransferJob] { jobs.filter { selection.contains($0.id) } }

    private func update(_ id: TransferJob.ID, _ change: (inout TransferJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    // MARK: - İş kuyruğu: eylemler

    func beginNewJob(source: URL? = nil) {
        newJobRequest = NewJobRequest(source: source)
    }

    /// Çalışmayan bir işi düzenleme sayfasında açar.
    func beginEdit(_ id: TransferJob.ID) {
        guard let job = job(id), JobQueue.canEdit(job) else { return }
        newJobRequest = NewJobRequest(source: job.source, destination: job.destination, options: job.options, editing: id)
    }

    /// İşin ayarlarıyla yeni bir iş sayfası açar (ör. aynı kaynağı başka bir diske yedeklemek için).
    func beginDuplicate(_ id: TransferJob.ID) {
        guard let job = job(id) else { return }
        newJobRequest = NewJobRequest(source: job.source, destination: job.destination, options: job.options)
    }

    /// İş eklenmeden ya da kaydedilmeden önceki denetimler. - Returns: Sorun varsa açıklaması.
    /// İçe aktarılan bir iş kuyruğa eklenebilir mi (yeni bir işle aynı denetim)?
    func importProblem(_ job: TransferJob) -> String? {
        validationMessage(source: job.source, destination: job.destination, options: job.options)
    }

    /// İçe aktarılan işi kuyruğun sonuna ekler; kaydetme ve sıradaki işi başlatma çağıranındır (duraklatılmış iş başlamaz).
    func appendImported(_ job: TransferJob) {
        jobs.append(job)
    }

    private func validationMessage(source: URL, destination: URL, options: CopyOptions) -> String? {
        // Diski takılı olmayan kaynak ya da hedef kayda engel değildir: iş disk takılana kadar bekler.
        if let problem = JobValidation.check(source: source, destination: destination, copyMode: options.copyMode, allowUnmounted: true) {
            return settings.result(JobResult(kind: RsyncEngine.resultKind(for: problem)))
        }
        if let problem = options.problems(source: source).first {
            return settings.problem(problem)
        }
        return nil
    }

    /// Çok rotalı rutinde "Taşı": rutinin BÜTÜN rotaları bu çalıştırmada başarıyla bitince her kaynak, onu seçen her rotanın
    /// hedefindeki karşılığıyla yeniden karşılaştırılır; hepsi birebir aynıysa Çöp'e gider. Bir rota bekliyorsa (ör. diski
    /// takılı değil), karar bekliyorsa ya da başarısızsa hiçbir kaynak taşınmaz; o rota bitince yeniden denenir. Taşınan
    /// kaynaklar her rotanın geri alma kaydına yazılır (geri alma onları yerine koyar).
    private func completeRoutineMove(after id: TransferJob.ID) {
        guard let job = job(id), let group = job.moveGroup, job.options.trashSourceAfterCopy else { return }
        let routeJobs = jobs.filter { $0.moveGroup == group }
        guard routeJobs.allSatisfy({ routeJob in
            routeJob.status == .finished && routeJob.history.last?.result.kind.isSuccess == true && routeJob.history.last?.result.pendingMoves != nil
        }) else { return }
        let routineID = job.routineID ?? group
        let plans = routeJobs.map { ($0.id, $0.history.last?.result.pendingMoves ?? []) }
        // Kayıt tüketilir: aynı çalıştırmada kaynaklar iki kez taşınmaya kalkılmaz.
        for (routeJobID, _) in plans {
            update(routeJobID) { $0.history[$0.history.count - 1].result.pendingMoves = nil }
        }
        save()
        let moves = plans.flatMap(\.1)
        let trash = sourceTrashItem
        AppLog.shared.info(.job, "Routine \(AppLog.short(routineID)) finished all routes; moving \(Set(moves.map(\.source)).count) sources")
        Task {
            let outcome = await Task.detached(priority: .utility) { SourceTrash.moveAcrossRoutes(moves, trash: trash) }.value
            for (routeJobID, own) in plans {
                let targets = Dictionary(own.map { ($0.source, $0.target) }, uniquingKeysWith: { first, _ in first })
                // Her rotanın geri alma kaydı: kendi kopyalarıyla eşleşen taşınan dosyalar ve boşalan klasörler.
                let moved = outcome.located.compactMap { item -> RunUndo.MovedSource? in
                    guard item.target != nil else { return item }
                    return targets[item.original].map { RunUndo.MovedSource(original: item.original, trashed: item.trashed, target: $0) }
                }
                update(routeJobID) { routeJob in
                    let last = routeJob.history.count - 1
                    if last >= 0, routeJob.history[last].result.undo != nil {
                        routeJob.history[last].result.undo?.movedSources = outcome.unlocated == 0 ? moved : []
                        routeJob.history[last].result.undo?.movedSourcesIncomplete = outcome.unlocated > 0
                        routeJob.result = routeJob.history[last].result
                    }
                    routeJob.appendLog(JobLogEntry(level: outcome.failed.isEmpty ? .info : .warning, key: .logRoutineSourcesTrashed,
                                                   arguments: [String(outcome.moved), String(outcome.folders), String(outcome.kept)]))
                }
            }
            save()
        }
    }

    /// Takılı bir diskte (ya da bu Mac'te) olmayan hedef klasörü, kullanıcının isteğiyle oluşturur (ara klasörler dahil).
    /// Diski takılı olmayan yolda klasör oluşturulmaz: /Volumes altında boş bir klasör diski taklit ederdi.
    /// - Returns: Oluşturulamazsa nedeni.
    func createDestinationFolder(_ url: URL) -> String? {
        guard VolumeState.unmountedVolume(of: url) == nil else { return t(.createFolderFailed, OpenSafety.visibleName(url.path)) }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            AppLog.shared.info(.app, "Destination folder created on request")
            return nil
        } catch {
            return t(.createFolderFailed, error.localizedDescription)
        }
    }

    /// Hedefi olmayan (ama diski takılı) yol: "Klasörü Oluştur" sunulur.
    static func isCreatableDestination(_ url: URL?) -> Bool {
        guard let url else { return false }
        return VolumeState.unmountedVolume(of: url) == nil && !FileManager.default.fileExists(atPath: url.path)
    }

    /// Çalışmayan bir işin kaynağını, hedefini ve seçeneklerini değiştirir; geçmişi ve günlüğü korunur.
    /// - Returns: Sorun varsa açıklaması (sayfa kapanmaz).
    @discardableResult
    func updateJob(_ id: TransferJob.ID, source: URL, destination: URL, options: CopyOptions) -> String? {
        guard let job = job(id), JobQueue.canEdit(job) else { return settings.t(.errorCancelled) }
        if let message = validationMessage(source: source, destination: destination, options: options) { return message }
        update(id) { job in
            job.source = source
            job.destination = destination
            job.options = options
            job.appendLog(JobLogEntry(level: .info, key: .logEdited))
        }
        save()
        showToast(t(.toastJobUpdated), systemImage: "pencil.circle.fill")
        refreshShortcutParameters()
        scheduleNext()
        return nil
    }

    /// İşi değişiklik yapmadan çalıştırıp neyin kopyalanacağını, güncelleneceğini ve silineceğini listeler.
    func preview(source: URL, destination: URL, options: CopyOptions, kind: JobKind = .rsync) async -> VerifyReport {
        await ensureEngine()
        guard let engineURL, let engineInfo else {
            return VerifyReport(entries: [], result: JobResult(kind: .engineMissing), checksum: false)
        }
        let context = EngineContext(executable: engineURL, info: engineInfo, sandboxed: settings.sandboxEngine, lowPriority: settings.lowPriorityIO)
        let job = TransferJob(kind: kind, source: source, destination: destination, options: options)
        return await engineProvider(job.kind).verify(job, context: context, checksum: false)
    }

    /// İşi denetler ve kuyruğa ekler. - Returns: Sorun varsa açıklaması (sayfa kapanmaz).
    @discardableResult
    func addJob(source: URL, destination: URL, options: CopyOptions) -> String? {
        if let message = validationMessage(source: source, destination: destination, options: options) { return message }
        let job = TransferJob(source: source, destination: destination, options: options)
        jobs.append(job)
        selection = [job.id]
        // Eklenen iş görünsün: ana ekrandan iş listesine geçilir (Ana Ekran kenar çubuğunda kalır).
        showsHome = false
        save()
        showToast(t(.toastJobAdded), systemImage: "plus.circle.fill")
        refreshShortcutParameters()
        scheduleNext()
        return nil
    }

    func pause(_ ids: Set<TransferJob.ID>) {
        for id in ids {
            guard let job = job(id), JobQueue.canPause(job) else { continue }
            if id == runningJobID {
                isPausingRunningJob = true
                runningTask?.cancel()
            } else {
                update(id) { $0.status = .paused; $0.appendLog(JobLogEntry(level: .info, key: .logPaused)) }
            }
        }
        save()
    }

    func resume(_ ids: Set<TransferJob.ID>) {
        for id in ids {
            guard let job = job(id), JobQueue.canResume(job) || JobQueue.canRunAgain(job) else { continue }
            // Karar bekleyen iş kararsız yeniden çalışmaz: karar sayfası açılır.
            if job.isAwaitingDecision,
               job.pendingPlacements != nil
               || (job.pendingFolderConflicts != nil && job.folderConflictResolution == nil)
               || (job.pendingConflicts != nil && job.conflictResolution == nil) {
                conflictPrompt = ConflictPrompt(id: id)
                continue
            }
            update(id) { JobQueue.requeue(&$0) }
        }
        save()
        scheduleNext()
    }

    func pauseAll() { pause(Set(jobs.filter(JobQueue.canPause).map(\.id))) }

    func resumeAll() { resume(Set(jobs.filter(JobQueue.canResume).map(\.id))) }

    func remove(_ ids: Set<TransferJob.ID>) {
        jobs.removeAll { ids.contains($0.id) && JobQueue.canRemove($0) }
        selection.subtract(ids)
        save()
        refreshShortcutParameters()
        onActivityChange?()
    }

    func removeFinished() {
        let finished = Set(jobs.filter { $0.status == .finished }.map(\.id))
        remove(finished)
    }

    /// Çalışmayan tüm işler (geçmişleriyle). Kopyalanmış dosyalara ve anlık görüntülere dokunulmaz.
    var removableJobs: [TransferJob] { jobs.filter(JobQueue.canRemove) }

    /// Kaldırılabilir iş var mı (menü ve düğme durumları için): listeyi kopyalamadan, ilk uygun işte durur.
    var hasRemovableJobs: Bool { jobs.contains(where: JobQueue.canRemove) }

    /// Tüm işleri kaldırmadan önce onay ister; çalışan iş kuyrukta kalır.
    func requestRemoveAll() {
        let count = removableJobs.count
        guard count > 0 else { return }
        alert = AlertItem(
            title: t(.removeAllConfirmTitle),
            message: t(.removeAllConfirmMessage, count),
            actionTitle: t(.removeAllConfirmButton),
            action: { [weak self] in self?.removeAll() },
            isDestructive: true
        )
    }

    func removeAll() {
        remove(Set(removableJobs.map(\.id)))
    }

    // MARK: - Son çalıştırmayı geri alma (güvenli kısım; bkz. RunUndo)

    /// Geri alınabilecek son çalıştırma: iş çalışmıyor ya da beklemiyor, son çalıştırma başarılı ve geri alınmamış.
    /// Anlık görüntülü işte son anlık görüntü hâlâ en yeniyse; ötekilerde eklenen öğelerin tam listesi varsa.
    func undoPlan(for job: TransferJob) -> UndoPlan? {
        guard job.id != runningJobID, !job.status.isActive, job.status != .waiting, let run = job.history.last,
              run.undoneAt == nil, run.result.kind.isSuccess else { return nil }
        if job.options.snapshots.enabled {
            guard let name = run.result.snapshot, SnapshotStore.completeSnapshots(in: job.destination).last == name else { return nil }
            return .snapshot(name)
        }
        guard let record = run.result.undo, !record.truncated, !record.movedSourcesIncomplete else { return nil }
        // 1.1.0'ın kaydı Çöp'e taşınan kaynakları bilmez: geri alma kopyaları da Çöp'e götürürdü.
        if job.options.trashSourceAfterCopy, !record.knowsMovedSources { return nil }
        let sources = record.movedSources.filter { $0.target != nil }.count
        if sources > 0 { return .moved(count: record.created.count, sources: sources, otherChanges: record.otherChanges) }
        guard !record.created.isEmpty else { return nil }
        return .created(count: record.created.count, otherChanges: record.otherChanges)
    }

    /// Ne olacağını söyleyen bir onaydan sonra son çalıştırmayı geri alır.
    func requestUndoLastRun(_ id: TransferJob.ID) {
        guard let job = job(id), let plan = undoPlan(for: job) else { return }
        let message: String
        switch plan {
        case .snapshot(let name): message = t(.undoSnapshotMessage, name)
        case .created(let count, let otherChanges): message = t(.undoCreatedMessage, count, otherChanges)
        case .moved(let count, let sources, let otherChanges): message = t(.undoMovedMessage, sources, count, otherChanges)
        }
        alert = AlertItem(title: t(.undoConfirmTitle), message: message, actionTitle: t(.undoButton),
                          action: { [weak self] in self?.undoLastRun(id) }, isDestructive: true)
    }

    // MARK: - Çalıştırma raporu (bkz. RunReport)

    /// Son çalıştırmanın raporu var (rapor tutan bir sürümle çalıştı).
    func canSaveRunReport(_ job: TransferJob) -> Bool { job.history.last?.result.report != nil }

    /// Son çalıştırmanın rapor metni: başlık, yollar, tarih ve sonuç, değişen dosyalar, Çöp'e taşınan kaynaklar ve o
    /// çalıştırma sırasında yazılan uyarılar ve hatalar.
    func runReportText(_ id: TransferJob.ID) -> String? {
        guard let job = job(id), let run = job.history.last, run.result.report != nil else { return nil }
        let problems = job.log.filter {
            $0.level != .info && $0.date >= run.startedAt.addingTimeInterval(-1) && $0.date <= run.finishedAt.addingTimeInterval(1)
        }.map(settings.log)
        return RunReport.text(title: runReportTitle(job), job: job, run: run, result: settings.result(run.result), problems: problems,
                              text: { settings.t($0, arguments: $1) }, date: { settings.date($0) })
    }

    /// Raporun başlığı ve önerilen dosya adı için işin adı (rutinin adı ve kaynağın adı).
    func runReportTitle(_ job: TransferJob) -> String {
        let name = job.source.lastPathComponent
        return job.routineName.map { "\($0) · \(name)" } ?? name
    }

    /// Raporu verilen yere yazar; yazılamazsa hata gösterir.
    @discardableResult
    func saveRunReport(_ id: TransferJob.ID, to url: URL) -> Bool {
        guard let text = runReportText(id) else { return false }
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            showToast(t(.toastReportSaved), systemImage: "doc.text")
            return true
        } catch {
            alert = AlertItem(title: t(.errorTitle), message: t(.reportSaveFailed, error.localizedDescription))
            return false
        }
    }

    /// Son çalıştırmayı geri alır: anlık görüntüyü ya da eklenen öğeleri Çöp Sepeti'ne taşır, günlüğe yazar ve
    /// çalıştırmayı geri alındı olarak işaretler (bir daha geri alınamaz). Hiçbir şey kalıcı olarak silinmez.
    func undoLastRun(_ id: TransferJob.ID) {
        guard let job = job(id), let plan = undoPlan(for: job), let run = job.history.last else { return }
        let entry: JobLogEntry
        switch plan {
        case .snapshot(let name):
            guard RunUndo.undoSnapshot(name, root: job.destination, trash: trashItem) else {
                alert = AlertItem(title: t(.errorTitle), message: t(.undoFailed))
                return
            }
            entry = JobLogEntry(level: .info, key: .logUndoneSnapshot, arguments: [name])
        case .created:
            guard let record = run.result.undo else { return }
            let outcome = RunUndo.undoCreated(record, destination: job.destination, startedAt: run.startedAt,
                                              finishedAt: run.finishedAt, trash: trashItem)
            entry = JobLogEntry(level: outcome.failed.isEmpty ? .info : .warning, key: .logUndoneCreated,
                                arguments: [String(outcome.trashed), String(outcome.kept.count + outcome.failed.count)])
        case .moved:
            guard let record = run.result.undo else { return }
            // Önce kaynaklar yerine konur; yeri dolu ya da Çöp'te olmayan kaynağın kopyasına dokunulmaz.
            let restore = RunUndo.restoreSources(record.movedSources, source: job.source, putBack: putBackItem)
            let outcome = RunUndo.undoCreated(record, destination: job.destination, startedAt: run.startedAt,
                                              finishedAt: run.finishedAt, keep: restore.keepTargets, trash: trashItem)
            let clean = outcome.failed.isEmpty && restore.notRestored.isEmpty
            entry = JobLogEntry(level: clean ? .info : .warning, key: .logUndoneMoved,
                                arguments: [String(restore.restored), String(restore.notRestored.count), String(outcome.trashed),
                                            String(outcome.kept.count + outcome.failed.count)])
        }
        let now = clock()
        AppLog.shared.info(.job, "Last run of job \(AppLog.short(id)) undone (\(entry.key ?? ""): \(entry.arguments.joined(separator: ", ")))")
        update(id) { job in
            job.history[job.history.count - 1].undoneAt = now
            job.appendLog(entry)
        }
        save()
        showToast(t(.toastUndone), systemImage: "arrow.uturn.backward")
    }

    func move(from source: IndexSet, to destination: Int) {
        JobQueue.move(&jobs, from: source, to: destination)
        save()
    }

    func toggleQueueHold() {
        settings.queueHeld.toggle()
        scheduleNext()
    }

    // MARK: - İş kuyruğu: çalıştırma

    /// Boştaysa sıradaki bekleyen işi başlatır. İşler birer birer, listedeki sırayla çalışır.
    func scheduleNext() {
        defer { onActivityChange?() }
        guard !isTerminating, runningJobID == nil, operation == nil, !settings.queueHeld, !batteryHold, engineChecked,
              let engineURL, let engineInfo, let next = JobQueue.next(in: jobs, pathsAvailable: pathsAvailable) else { return }
        // Pil kritik seviyedeyken yeni iş başlamaz: Mac kopyalamanın ortasında kapanmasın.
        if batteryIsCritical(powerProvider()) {
            holdForBattery()
            return
        }
        var context = EngineContext(executable: engineURL, info: engineInfo, sandboxed: settings.sandboxEngine, lowPriority: settings.lowPriorityIO)
        context.trashItem = sourceTrashItem
        start(next, context: context)
    }

    /// "Disk takılınca başla" seçili iş, diski takılı olmadığı için bekliyor.
    func isWaitingForDisk(_ job: TransferJob) -> Bool { JobQueue.isWaitingForDisk(job, pathsAvailable: pathsAvailable) }

    // MARK: - Disk takma ve çıkarma

    /// Bir disk çıkarılmak üzere: çalışan iş o diski kullanıyorsa durdurulur (rsync yarım dosyayı saklar, disk
    /// serbest kalır) ve disk takılınca sürmek üzere duraklatılır. Sırada bekleyen ve o diski kullanan işler de
    /// duraklatılır ("disk takılınca başla" seçili olanlar zaten bekler).
    func volumeWillUnmount(_ volume: URL) {
        AppLog.shared.info(.disk, "Volume is unmounting; \(jobs.filter { $0.uses(volume: volume) }.count) jobs use it")
        if let id = runningJobID, let job = job(id), job.uses(volume: volume) {
            isSuspendingRunningJobForDisk = true
            runningTask?.cancel()
        }
        var changed = false
        for job in jobs where job.status == .waiting && !job.options.runWhenConnected && job.uses(volume: volume) {
            update(job.id) {
                $0.status = .paused
                $0.suspendedForDisk = true
                $0.appendLog(JobLogEntry(level: .info, key: .logSuspendedForDisk))
            }
            changed = true
        }
        if changed { save() }
    }

    /// Disk çıkarıldı (ya da kablo çekildi): çalışan iş hâlâ o diski kullanıyorsa durdurulur; az önce G/Ç hatasıyla
    /// biten iş de "disk bekliyor" olarak duraklatılır.
    func volumeDidUnmount(_ volume: URL, now: Date = Date()) {
        volumeWillUnmount(volume)
        pendingEjects[volume.path] = nil
        pendingIntegrityChecks.removeAll { $0.volume.path == volume.path }
        var changed = false
        for job in jobs where job.status == .failed && job.uses(volume: volume) {
            guard let finished = job.finishedAt, now.timeIntervalSince(finished) < 30 else { continue }
            update(job.id) {
                $0.status = .paused
                $0.suspendedForDisk = true
                $0.appendLog(JobLogEntry(level: .info, key: .logSuspendedForDisk))
            }
            changed = true
        }
        if changed { save() }
    }

    /// Bir disk takıldı: o disk yüzünden duraklatılan işler sürer; hedefi bu diskte olan "disk takılınca başla" işleri
    /// (bitmiş ya da hatalı olsalar da) yeniden sıraya girer. Kullanıcının duraklattığı işlere dokunulmaz.
    func volumeDidMount(_ volume: URL) {
        AppLog.shared.info(.disk, "Volume mounted; \(jobs.filter { $0.uses(volume: volume) }.count) jobs use it")
        var changed = false
        for job in jobs where job.uses(volume: volume) && pathsAvailable(job) {
            if job.status == .paused && job.suspendedForDisk {
                update(job.id) {
                    JobQueue.requeue(&$0)
                    $0.appendLog(JobLogEntry(level: .info, key: .logResumedAfterDisk))
                }
                changed = true
            } else if job.options.runWhenConnected, job.routineID == nil, job.usesAsDestination(volume: volume),
                      job.status == .finished || job.status == .failed {
                update(job.id) {
                    JobQueue.requeue(&$0)
                    $0.appendLog(JobLogEntry(level: .info, key: .logStartedOnConnect))
                }
                changed = true
            }
        }
        if changed { save() }
        // Bu diske eski yedeği olan işler ve rutinler hatırlatılır (kendiliğinden başlayanlar hariç).
        remindStaleBackups(on: volume)
        // "Disk takılınca başla" seçili rutinler: hiç çalıştırılmamış olsalar da her rotası kuyruğa girer (bekleyen ya da
        // çalışan rota işi olduğu gibi kalır).
        for routine in routines where routine.options.runWhenConnected {
            let onVolume = routine.routes.contains { route in
                route.destination.map { TransferJob(source: route.source ?? $0, destination: $0).usesAsDestination(volume: volume) } ?? false
            }
            if onVolume { runRoutine(routine.id) }
        }
        // "Disk takılınca denetle" seçili hedefler, bu diske giden işler (az önce sıraya girenler dahil) bitince denetlenir.
        for path in settings.integrityOnConnect where FileManager.default.fileExists(atPath: path) {
            let destination = URL(fileURLWithPath: path, isDirectory: true)
            if TransferJob(source: destination, destination: destination).usesAsDestination(volume: volume) {
                pendingIntegrityChecks.append((path, volume))
            }
        }
        scheduleNext()
        startDueIntegrityChecks()
    }

    private func start(_ id: TransferJob.ID, context: EngineContext) {
        guard let job = job(id) else { return }
        AppLog.shared.info(.job, "Job \(AppLog.short(id)) started (\(job.kind.rawValue), snapshots \(job.options.snapshots.enabled ? "on" : "off"), "
            + "sandbox \(context.sandboxed ? "on" : "off"), low priority \(context.lowPriority ? "on" : "off"))")
        runningJobID = id
        isPausingRunningJob = false
        let resuming = job.progress != nil || job.wasInterrupted || job.result?.kind == .cancelled
        update(id) {
            // Durum, motorun ilk olayını beklemeden hemen "taranıyor" olur: aksi hâlde başlamış bir iş bir an için
            // "bekliyor" görünür ve kaldırılabilirdi.
            $0.status = .scanning
            $0.startedAt = Date()
            $0.finishedAt = nil
            $0.wasInterrupted = false
            $0.appendLog(JobLogEntry(level: .info, key: resuming ? .logResumed : .logStarted, arguments: resuming ? [] : [context.info.version]))
            if context.lowPriority { $0.appendLog(JobLogEntry(level: .info, key: .logLowPriority)) }
        }
        beginSleepGuard(for: id)
        save()
        let engine = engineProvider(job.kind)
        let (events, continuation) = AsyncStream<TransferEvent>.makeStream(bufferingPolicy: .unbounded)
        runningTask = Task { [weak self] in
            // Olaylar sırayla ana iş parçacığında uygulanır; sonuç ancak tüm olaylar işlendikten sonra yazılır.
            let consumer = Task { @MainActor [weak self] in
                for await event in events { self?.apply(event, to: id) }
            }
            let result = await engine.run(job, context: context) { continuation.yield($0) }
            continuation.finish()
            await consumer.value
            // Dolma tahmini için hedefteki boş alan, sonuç işlenmeden hemen önce ve ana iş parçacığını bekletmeden okunur.
            let free = result.kind.isSuccess ? await self?.freeSpaceOffMain(job.destination) : nil
            self?.finishRun(id, result: result, destinationFreeBytes: free ?? nil)
        }
    }

    private func apply(_ event: TransferEvent, to id: TransferJob.ID) {
        update(id) { JobQueue.apply(event, to: &$0) }
        switch event {
        case .phase, .log, .logBatch, .conflicts, .folderConflicts, .conflictsSettled, .placements:
            save()
        case .progress:
            if Date().timeIntervalSince(lastProgressSave) > 5 {
                lastProgressSave = Date()
                save()
            }
        }
        onActivityChange?()
    }

    /// Çalışan işin ilerlemesi (0…1; bilinmiyorsa nil) — Dock simgesi ve menü çubuğu için.
    var runningFraction: Double? {
        guard let id = runningJobID, let job = job(id), job.status == .copying else { return nil }
        return job.progress?.fraction
    }

    /// Çalışan ve sırada bekleyen işlerin sayısı.
    var pendingCount: Int { jobs.lazy.filter { $0.status == .waiting || $0.status.isActive }.count }

    /// Çalışan işin kopyalama hızı, Dock simgesi için biçimlendirilmiş ("→ 25,0 MB/sn"); kopyalamıyorsa nil.
    var runningSpeedText: String? {
        guard let id = runningJobID, let job = job(id), job.status == .copying,
              let rate = job.progress?.bytesPerSecond, rate > 0 else { return nil }
        return "→ " + t(.progressSpeed, settings.bytes(Int64(rate)))
    }

    /// Diskteki boş alanı ana iş parçacığı dışında okur (sorgu on milisaniyeler sürebilir).
    func freeSpaceOffMain(_ url: URL) async -> Int64? {
        let lookup = freeSpace
        return await Task.detached(priority: .userInitiated) { lookup(url) }.value
    }

    /// - Parameter destinationFreeBytes: Başarılı çalıştırmada hedef diskteki boş alan (`start` okur).
    private func finishRun(_ id: TransferJob.ID, result: JobResult, destinationFreeBytes: Int64?) {
        // Çıkışta durdurulan iş "kesildi" olarak kalır (bkz. `prepareForTermination`); sıradaki iş başlatılmaz.
        if isTerminating {
            runningJobID = nil
            runningTask = nil
            isSuspendingRunningJobForDisk = false
            endSleepGuard(for: id, announce: false)
            save()
            return
        }
        let pausedByUser = isPausingRunningJob
        let duration = job(id)?.startedAt.map { Int(clock().timeIntervalSince($0)) } ?? 0
        let level: AppLog.Level = result.kind.isSuccess || result.kind == .cancelled || result.kind == .awaitingDecision || result.kind == .stoppedAtLimit
            ? .info : (result.kind == .partial || result.kind == .verificationFailed ? .warning : .error)
        AppLog.shared.log(level, .job, "Job \(AppLog.short(id)) ended: \(result.kind.rawValue)" + (result.exitCode.map { ", exit \($0)" } ?? "")
                          + ", \(duration) s", detail: result.detail)
        let suspendedForDisk = isSuspendingRunningJobForDisk && result.kind == .cancelled
        let suspendedForBattery = isSuspendingRunningJobForBattery && result.kind == .cancelled
        let finishedAt = clock()
        update(id) { job in
            JobQueue.finish(&job, with: result, at: finishedAt)
            // Dolma tahmini için hedef diskteki boş alan (yalnızca başarılı çalıştırmalarda).
            if result.kind.isSuccess, !job.history.isEmpty { job.history[job.history.count - 1].destinationFreeBytes = destinationFreeBytes }
            switch result.kind {
            case .cancelled where suspendedForDisk:
                job.suspendedForDisk = true
                job.appendLog(JobLogEntry(level: .info, key: .logSuspendedForDisk))
            case .cancelled where suspendedForBattery:
                job.appendLog(JobLogEntry(level: .warning, key: .logPausedForBattery,
                                          arguments: [settings.percent(Double(PowerAdvisor.criticalBatteryPercent) / 100)]))
            case .cancelled, .stoppedAtLimit: job.appendLog(JobLogEntry(level: .info, key: .logPaused))
            case .awaitingDecision: break
            case let kind where kind.isSuccess: job.appendLog(JobLogEntry(level: .info, key: .logFinished))
            default: job.appendLog(JobLogEntry(level: .error, key: .logFailed, arguments: [settings.result(result)]))
            }
        }
        runningJobID = nil
        runningTask = nil
        isPausingRunningJob = false
        isSuspendingRunningJobForDisk = false
        isSuspendingRunningJobForBattery = false
        endSleepGuard(for: id, announce: true)
        save()
        if suspendedForBattery, let job = job(id) {
            showToast(t(.batteryHoldNotice), systemImage: "battery.0percent")
            if settings.notifyOnFinish { notifier(t(.notifyBatteryPausedTitle), t(.notifyBatteryPausedBody, job.source.lastPathComponent), nil) }
        }
        if suspendedForDisk {
            showToast(t(.toastSuspendedForDisk), systemImage: "externaldrive.badge.exclamationmark")
        } else if let job = job(id), result.kind != .cancelled || !pausedByUser {
            notify(job)
        }
        if result.kind.isSuccess { completeRoutineMove(after: id) }
        if result.kind.isSuccess, let job = job(id) { warnIfFillingSoon(job, now: finishedAt) }
        if result.kind.isSuccess, let job = job(id), job.options.excludeFromTimeMachine { keepOutOfTimeMachine(job) }
        // Hedefte aynı adlı dosyalar: karar sayfası açılır (başka bir sayfa açıksa o kapanınca kullanıcı listeden açar);
        // kuyruk beklemeden sıradaki işe geçer.
        if result.kind == .awaitingDecision, conflictPrompt == nil, newJobRequest == nil, routineEditor == nil {
            conflictPrompt = ConflictPrompt(id: id)
        }
        // "Bitince hedef diski çıkar": disk, onu kullanan başka iş ya da denetim kalmayınca çıkarılır.
        if result.kind.isSuccess, let job = job(id), job.options.ejectWhenDone, let target = ejectTarget(job.destination) {
            pendingEjects[target.volume.path] = (id, target.disks)
        }
        // Diskin işleri bittiyse bekleyen bütünlük denetimi şimdi başlar; disk de ondan sonra çıkarılır.
        startDueIntegrityChecks()
        ejectIdleDisks()
        scheduleNext()
        considerSleepAfterQueue()
    }

    // MARK: - Kuyruk bitince Mac'i uyut

    /// Kuyrukta yapılacak iş kalmadı: çalışan, bekleyen, karar ya da disk bekleyen iş, süren bir işlem, bütünlük
    /// denetimi ya da onarım ve pil beklemesi yok.
    var queueIsFinished: Bool {
        runningJobID == nil && operation == nil && integrityFlags.isEmpty && repairFlags.isEmpty && !batteryHold
            && !jobs.contains { $0.status == .waiting || $0.status.isActive || $0.isAwaitingDecision || $0.suspendedForDisk }
    }

    /// Seçim açıksa ve kuyruk bittiyse iptal edilebilir geri sayım başlar; pencere görünmüyorsa bildirilir. Sayım her
    /// adımda kuyruğa bakar: yeni bir iş başladıysa durur, seçim kalır ve kuyruk yeniden bitince baştan başlar.
    func considerSleepAfterQueue() {
        guard sleepWhenQueueFinishes, sleepCountdown == nil, queueIsFinished else { return }
        sleepCountdown = sleepCountdownSeconds
        if !isMainWindowVisible() { notifier(t(.notifySleepTitle), t(.notifySleepBody, sleepCountdownSeconds), nil) }
        let tick = sleepTick
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: tick)
                guard !Task.isCancelled, let self, let left = self.sleepCountdown else { return }
                guard self.queueIsFinished else {
                    self.cancelSleepCountdown()
                    return
                }
                if left <= 1 {
                    self.sleepNow()
                    return
                }
                self.sleepCountdown = left - 1
            }
        }
    }

    private func cancelSleepCountdown() {
        sleepTask?.cancel()
        sleepTask = nil
        if sleepCountdown != nil { sleepCountdown = nil }
    }

    /// Geri sayımı beklemeden uyutur; seçim kapanır (bir sonraki kuyruk için yeniden seçilir).
    func sleepNow() {
        cancelSleepCountdown()
        sleepWhenQueueFinishes = false
        AppLog.shared.info(.app, "Queue finished: putting the Mac to sleep")
        if !sleeper() { AppLog.shared.error(.app, "The Mac could not be put to sleep") }
    }

    /// `pmset sleepnow`: yönetici izni gerektirmez; uyku engeli iş bitince bırakılmıştır.
    nonisolated static func putMacToSleep() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["sleepnow"]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Hedefteki kopyaları Time Machine dışında tutar. İşaret her başarılı çalıştırmadan sonra yeniden yazılır: rsync
    /// öznitelikleri kopyalarken kökteki işareti kaynağınkiyle değiştirir (2026-11-04 testinde görüldü). Günlüğe yalnızca
    /// ilk kez ve hata olursa yazılır.
    private func keepOutOfTimeMachine(_ job: TransferJob) {
        let excluded = TimeMachineExclusion.exclude(job.timeMachineExclusionTarget)
        guard !excluded || !job.log.contains(where: { $0.key == LKey.logTimeMachineExcluded.rawValue }) else { return }
        update(job.id) {
            $0.appendLog(JobLogEntry(level: excluded ? .info : .warning, key: excluded ? .logTimeMachineExcluded : .logTimeMachineExcludeFailed))
        }
        save()
    }

    /// Çıkarılmayı bekleyen disklerden artık kullanılmayanları çıkarır (sırada bekleyen, çalışan ya da karar bekleyen iş
    /// ya da süren bir denetim veya onarım diski tutar).
    private func ejectIdleDisks() {
        let checking = Array(integrityFlags.keys) + Array(repairFlags.keys)
        for (path, pending) in pendingEjects where !DiskEject.isBusy(pending.disks, jobs: jobs, checking: checking) {
            pendingEjects[path] = nil
            let volume = URL(fileURLWithPath: path, isDirectory: true)
            // Bağlama noktasının Finder'daki adı (diskin adı).
            let name = FileManager.default.displayName(atPath: path)
            ejectVolume(volume) { [weak self] error in
                Task { @MainActor in self?.didEject(name, job: pending.job, error: error) }
            }
        }
    }

    /// Bekleyen "takılınca denetle" denetimlerinden, diskinde sırada bekleyen, çalışan ya da karar bekleyen iş kalmayanları
    /// başlatır (hedef artık yoksa denetim düşer).
    private func startDueIntegrityChecks() {
        var waiting: [(path: String, volume: URL)] = []
        for pending in pendingIntegrityChecks {
            if DiskEject.isBusy([pending.volume], jobs: jobs) {
                waiting.append(pending)
            } else if FileManager.default.fileExists(atPath: pending.path) {
                startIntegrityCheck(URL(fileURLWithPath: pending.path, isDirectory: true))
            }
        }
        pendingIntegrityChecks = waiting
    }

    private func didEject(_ name: String, job id: TransferJob.ID, error: String?) {
        let visible = OpenSafety.visibleName(name)
        if let error {
            AppLog.shared.warning(.disk, "Disk of job \(AppLog.short(id)) could not be ejected", detail: error)
            update(id) { $0.appendLog(JobLogEntry(level: .warning, key: .logEjectFailed, arguments: [visible, error])) }
            if settings.notifyOnFinish { notifier(t(.notifyEjectFailedTitle), t(.logEjectFailed, visible, error), nil) }
        } else {
            AppLog.shared.info(.disk, "Disk of job \(AppLog.short(id)) ejected")
            update(id) { $0.appendLog(JobLogEntry(level: .info, key: .logEjected, arguments: [visible])) }
            showToast(t(.notifyEjectedBody, visible), systemImage: "eject")
            if settings.notifyOnFinish { notifier(t(.notifyEjectedTitle), t(.notifyEjectedBody, visible), nil) }
        }
        save()
    }

    // MARK: - Bildirim düğmeleri

    /// Bildirimdeki düğmeye ya da bildirimin kendisine (`button` false) tıklandı. Bildirimin kendisi yalnızca gösterir;
    /// kimlikler ve yollar var olan öğelerle doğrulanır.
    func handleNotice(_ action: NoticeAction, button: Bool) {
        switch action {
        case .backUpNow(let ids):
            if button { backUpNow(ids) } else { presentMainWindow() }
        case .showIntegrity(let path):
            let destination = URL(fileURLWithPath: path, isDirectory: true)
            presentMainWindow()
            guard integrityResults[path] != nil || ArchiveIntegrity.manifest(in: destination) != nil else { return }
            integrityRequest = IntegrityRequest(destination: destination)
        case .decide(let id):
            presentMainWindow()
            guard let job = job(id), job.isAwaitingDecision else { return }
            conflictPrompt = ConflictPrompt(id: id)
        }
    }

    /// Eski yedekleri şimdi yedekler: işler yeniden sıraya girer (karar bekleyen iş için karar sayfası açılır), rutinler
    /// çalıştırılır. Var olmayan kimlikler atlanır.
    func backUpNow(_ ids: [UUID]) {
        let jobIDs = ids.filter { job($0) != nil }
        resume(Set(jobIDs))
        var queued = jobIDs.count
        for id in ids where routine(id) != nil && runRoutine(id) == nil { queued += 1 }
        showToast(t(.toastBackUpNowQueued, queued), systemImage: "arrow.clockwise")
    }

    private func notify(_ job: TransferJob) {
        guard settings.notifyOnFinish, let result = job.result, result.kind != .cancelled else { return }
        let name = job.source.lastPathComponent
        if result.kind == .stoppedAtLimit {
            notifier(t(.notifyStoppedTitle), t(.notifyStoppedBody, name), nil)
        } else if result.kind == .awaitingDecision {
            let key: LKey = switch result.detail {
            case JobResult.placementsDetail: .notifyPlacementBody
            case JobResult.foldersDetail: .notifyFolderDecisionBody
            default: .notifyDecisionBody
            }
            notifier(t(.notifyDecisionTitle), t(key, name, result.noteCount), .decide(job.id))
        } else if result.kind.isSuccess {
            notifier(t(.notifyFinishedTitle), t(.notifyFinishedBody, name), nil)
        } else {
            notifier(t(.notifyFailedTitle), t(.notifyFailedBody, name, settings.result(result)), nil)
        }
    }

    /// Bildirim izni: uyarı, ses ve simge göstergesi (rozet). Bildirimlere kaydolmuş bir uygulamanın Dock simgesine
    /// çizdiği ilerleme çubuğunu macOS 26 yalnızca bildirim ayarlarında "simge göstergesi" açıkken gösterir.
    nonisolated static let notificationOptions: UNAuthorizationOptions = [.alert, .sound, .badge]

    // MARK: - İzinler (bildirimler, Tam Disk Erişimi)

    /// Bildirim izni açılışta sorulur: hiç sorulmadıysa macOS'un izin sorusu çıkar; daha önce rozetsiz verildiyse rozet
    /// de istenir (yeni bir soru çıkmaz, ayarlara "simge göstergesi" eklenir). `ask` kapalıyken yalnızca durum okunur
    /// (uygulama öne gelince: kullanıcı Sistem Ayarları'ndan dönmüş olabilir). Tam Disk Erişimi de yeniden yoklanır.
    /// Yalnızca gerçek uygulama paketinde (testlerde Bundle.main bir xctest paketidir).
    func refreshPermissions(ask: Bool) async {
        guard Bundle.main.bundleIdentifier == AppInfo.bundleIdentifier else { return }
        fullDiskAccessGranted = FullDiskAccess.isGranted(home: homeDirectory)
        refreshLoginItem()
        let center = UNUserNotificationCenter.current()
        var current = await center.notificationSettings()
        // nil: bu çağrıda sorulmadı; önceki sorunun sonucu korunur (açılıştaki soru ile öne gelme yoklaması yarışabilir).
        var requestFailed: Bool?
        if ask, current.authorizationStatus == .notDetermined || (current.authorizationStatus == .authorized && current.badgeSetting == .notSupported) {
            do {
                _ = try await center.requestAuthorization(options: Self.notificationOptions)
                requestFailed = false
            } catch {
                // UNErrorDomain 1: macOS bu konumdan açılan uygulamaya izin sormuyor (bkz. NotificationPermission.unavailable).
                requestFailed = true
            }
            current = await center.notificationSettings()
        }
        notificationPermission = NotificationPermission(status: current.authorizationStatus,
                                                        requestFailed: requestFailed ?? (notificationPermission == .unavailable))
        if ask {
            AppLog.shared.info(.app, "Permissions: notifications \(notificationPermission), full disk access "
                               + "\(fullDiskAccessGranted.map { $0 ? "on" : "off" } ?? "unknown"), open at login \(loginItemState)")
        }
    }

    /// Uygulama paketi Uygulamalar klasöründe (ya da bir alt klasöründe) mi?
    nonisolated static func isInApplicationsFolder(_ bundleURL: URL) -> Bool {
        let folder = SandboxProfile.resolved(bundleURL).deletingLastPathComponent().path
        return folder == "/Applications" || folder.hasPrefix("/Applications/")
    }

    /// Bildirim gönderen ayarlardan biri açık mı (iş bitince, eski yedek hatırlatması, takılınca bütünlük denetimi)?
    var usesNotifications: Bool {
        settings.notifyOnFinish || settings.backupReminderDays > 0 || !settings.integrityOnConnect.isEmpty
    }

    /// İzin yokken iş ve rutin yollarına bakar: korumalı bir yere değen ya da kaynağı okunamamış (EPERM) bir iş varsa
    /// izin gerekir. Kum havuzu açıkken onun zaten atladığı kişisel klasörler sayılmaz.
    func refreshFullDiskAccessNeed() {
        guard fullDiskAccessGranted == false else { return }
        let paths = jobs.flatMap { [$0.source, $0.destination] }
            + routines.flatMap { $0.routes.flatMap { [$0.source, $0.destination].compactMap { $0 } } }
        let skipped = settings.sandboxEngine ? SandboxProfile.personalDataDirectories(home: homeDirectory) : []
        let needed = FullDiskAccess.isNeeded(for: paths, home: homeDirectory, skipped: skipped)
            || jobs.contains { job in job.result.map { FullDiskAccess.blockedRead(in: $0.detail) } ?? false }
        guard needed != fullDiskAccessNeeded else { return }
        fullDiskAccessNeeded = needed
        // Bant yalnızca pencerede görünür: iş arka planda (ör. disk takılınca) izin gerektirdiyse bir kez bildirilir.
        if needed, !fullDiskAccessAnnounced, !isMainWindowVisible() {
            fullDiskAccessAnnounced = true
            notifier(t(.permissionFullDiskTitle), t(.permissionFullDiskNotice), nil)
        }
    }

    /// Pencerenin üstünde gösterilecek izin uyarıları.
    var permissionBanners: [PermissionBanner] {
        var banners: [PermissionBanner] = []
        if notificationPermission.isBlocked, usesNotifications, !dismissedPermissionBanners.contains(.notifications) {
            banners.append(.notifications)
        }
        if fullDiskAccessGranted == false, fullDiskAccessNeeded, !dismissedPermissionBanners.contains(.fullDiskAccess) {
            banners.append(.fullDiskAccess)
        }
        return banners
    }

    /// Uyarının düğmesi: ilgili Sistem Ayarları bölümü; bildirimler Uygulamalar klasörü dışından açıldığı için
    /// sunulmuyorsa uygulama Finder'da gösterilir (taşınsın diye).
    func openPermissionSettings(_ banner: PermissionBanner) {
        switch banner {
        case .notifications where permissionButtonKey(.notifications) == .buttonShowInFinder:
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        case .notifications:
            NSWorkspace.shared.open(AppLinks.notificationSettings)
        case .fullDiskAccess:
            NSWorkspace.shared.open(FullDiskAccess.settingsURL)
        }
    }

    /// macOS bildirimi; yalnızca gerçek uygulama paketinde (testlerde Bundle.main bir xctest paketidir).
    nonisolated static func postUserNotification(title: String, body: String, action: NoticeAction?) {
        guard Bundle.main.bundleIdentifier == AppInfo.bundleIdentifier else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: notificationOptions) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            if let action {
                content.categoryIdentifier = action.category
                content.userInfo = action.userInfo
            }
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    /// Çıkışta çalışan iş durdurulur (rsync yetim kalmasın) ve kesildi olarak kaydedilir; sonra aynı komutla sürer.
    func prepareForTermination() {
        isTerminating = true
        if let runningJobID {
            runningTask?.cancel()
            update(runningJobID) {
                $0.status = .paused
                $0.wasInterrupted = true
            }
        }
        operationTask?.cancel()
        if let runningJobID { endSleepGuard(for: runningJobID, announce: false) }
        save()
        // Uygulama kapanmadan son durum diske yazılmış olmalı.
        flushSaves()
    }

    // MARK: - Uyku engeli ve güç önerileri

    /// İş başında uyku engelini alır, sistemde doğrular, günlüğe yazar ve kullanıcıya bildirir; güç önerilerini
    /// hesaplar ve iş sürerken güç durumunu izlemeye başlar.
    private func beginSleepGuard(for id: TransferJob.ID) {
        let status = sleepGuard.begin(keepDisplayAwake: settings.keepDisplayAwake)
        sleepStatus = status
        update(id) { job in
            job.appendLog(JobLogEntry(level: status.unverified ? .warning : .info,
                                      key: status.systemSleepPrevented ? .sleepPreventedVerified : .sleepPreventedUnverified))
            if status.displaySleepPrevented { job.appendLog(JobLogEntry(level: .info, key: .sleepDisplayKept)) }
        }
        if status.systemSleepPrevented { showToast(t(.toastSleepPrevented), systemImage: "cup.and.saucer.fill") }
        refreshPower(for: id, announceAll: true)
        powerMonitor?.cancel()
        let interval = powerCheckInterval
        powerMonitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self, self.runningJobID == id else { return }
                self.refreshPower(for: id, announceAll: false)
            }
        }
    }

    /// İş bitince, duraklatılınca, hata verince ya da uygulama kapanırken uyku engelini bırakır ve doğrular.
    private func endSleepGuard(for id: TransferJob.ID, announce: Bool) {
        powerMonitor?.cancel()
        powerMonitor = nil
        guard sleepStatus != nil || sleepGuard.isHeld else { return }
        let stillPresent = sleepGuard.end()
        sleepStatus = nil
        powerAdvice = []
        update(id) { $0.appendLog(JobLogEntry(level: stillPresent ? .warning : .info, key: stillPresent ? .sleepRestoreUnverified : .sleepRestored)) }
        if announce { showToast(t(.toastSleepRestored), systemImage: "moon.zzz.fill") }
    }

    /// Güç durumunu okur ve önerileri günceller. İlk denetimde tüm öneriler, sonrakilerde yalnızca yeni uyarılar (pille
    /// çalışmaya geçme, pilin azalması, Düşük Güç Modu) günlüğe yazılır ve bildirilir; adaptör takılınca bu da yazılır.
    func refreshPower(for id: TransferJob.ID, announceAll: Bool) {
        let snapshot = powerProvider()
        let previous = powerAdvice
        let advice = PowerAdvisor.advice(for: snapshot, keepDisplayAwake: settings.keepDisplayAwake)
        let previousSource = powerSnapshot?.source
        powerSnapshot = snapshot
        powerAdvice = advice
        let toLog = announceAll ? advice : PowerAdvisor.newWarnings(previous: previous, current: advice)
        update(id) { job in
            for item in toLog { job.appendLog(JobLogEntry(level: item.isWarning ? .warning : .info, key: item.titleKey, arguments: item.arguments(snapshot, settings))) }
            if !announceAll, previousSource == .battery, snapshot.source == .ac {
                job.appendLog(JobLogEntry(level: .info, key: .adviceOnAC))
            }
        }
        if !announceAll, let warning = toLog.first(where: \.isWarning) {
            showToast(settings.t(warning.titleKey, arguments: warning.arguments(snapshot, settings)), systemImage: warning.systemImage)
        }
        if !toLog.isEmpty { save() }
        if runningJobID == id, batteryIsCritical(snapshot) { suspendRunningJobForBattery(id) }
    }

    // MARK: - Pil kritik seviyede

    /// Pil kritik seviyede mi: ayar açık, Mac pille çalışıyor ve pil `PowerAdvisor.criticalBatteryPercent` altında.
    func batteryIsCritical(_ snapshot: PowerSnapshot) -> Bool {
        settings.pauseOnCriticalBattery && snapshot.source == .battery
            && (snapshot.batteryPercent ?? 100) < PowerAdvisor.criticalBatteryPercent
    }

    /// Çalışan iş durdurulur (rsync yarım dosyaları saklar) ve duraklatılır; adaptör takılınca sürer.
    private func suspendRunningJobForBattery(_ id: TransferJob.ID) {
        guard !isSuspendingRunningJobForBattery else { return }
        isSuspendingRunningJobForBattery = true
        pausedForBattery.insert(id)
        holdForBattery()
        runningTask?.cancel()
    }

    /// Kuyruk bekletilir ve güç durumu izlenir: Mac adaptöre geçince (ya da ayar kapatılınca) bekleme kalkar.
    private func holdForBattery() {
        guard !batteryHold else { return }
        batteryHold = true
        AppLog.shared.warning(.app, "Battery critically low: the queue holds until the adapter is plugged in")
        batteryWatch?.cancel()
        let interval = powerCheckInterval
        batteryWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                let snapshot = self.powerProvider()
                if snapshot.source != .battery || !self.settings.pauseOnCriticalBattery {
                    self.releaseBatteryHold()
                    return
                }
            }
        }
    }

    /// Adaptör takıldı: pil yüzünden duraklatılan ve hâlâ duraklatılmış olan işler sıraya döner, kuyruk sürer.
    private func releaseBatteryHold() {
        batteryHold = false
        AppLog.shared.info(.app, "Adapter plugged in: \(pausedForBattery.count) jobs paused for the battery resume")
        batteryWatch?.cancel()
        batteryWatch = nil
        for id in pausedForBattery {
            guard let job = job(id), job.status == .paused else { continue }
            update(id) {
                JobQueue.requeue(&$0)
                $0.appendLog(JobLogEntry(level: .info, key: .logResumedOnPower))
            }
        }
        pausedForBattery = []
        save()
        scheduleNext()
    }

    // MARK: - Komut önizlemesi

    /// İşin çalıştıracağı rsync komutu (kopyalanabilir, kabuğa uygun tırnaklı). Kum havuzu ve uyku engeli komutun
    /// parçası değildir; uygulama onları ayrıca sağlar.
    func commandPreview(for job: TransferJob) -> String {
        RsyncCommand.displayString(arguments: commandArguments(for: job))
    }

    /// İşin rsync argümanları (komut önizlemesi ve tanılama raporu için).
    func commandArguments(for job: TransferJob) -> [String] {
        // Anlık görüntü işi kökte tarihli bir klasöre, önceki anlık görüntüye bağlanarak yazar (klasör oluşturulmaz).
        let job = job.options.snapshots.enabled ? SnapshotStore.apply(SnapshotStore.plan(in: job.destination), to: job) : job
        let info = engineInfo ?? EngineInfo(version: "3.5.1", isOpenrsync: false, supportsACLs: true, supportsXattrs: true)
        let sourceIsDirectory = RsyncEngine.isDirectory(job.source) || !FileManager.default.fileExists(atPath: job.source.path)
        let protected = settings.sandboxEngine && sourceIsDirectory
            ? SandboxProfile.forTransfer(sources: [job.source], destination: job.destination).protectedPaths(inside: job.source)
            : []
        let environment = RsyncCommand.Environment(
            engine: info, destinationFileSystem: FileSystemKind.of(job.destination), sourceIsDirectory: sourceIsDirectory,
            protectedPaths: protected, enginePath: engineURL.map { SandboxProfile.resolved($0).path }
        )
        return RsyncCommand.transfer(job, environment: environment)
    }

    /// Çalışan işin ya da tek seferlik işlemin bitmesini bekler (testler için).
    func waitUntilIdle() async {
        while true {
            if let scan = routineScans.values.first { await scan.task.value; continue }
            if let runningTask { await runningTask.value; continue }
            if let operationTask { await operationTask.value; continue }
            break
        }
        flushSaves()
    }

    /// Sıradaki kayıt diske yazılana kadar bekler (çıkış, testler).
    func flushSaves() {
        saveQueue.flush()
    }

    // MARK: - Doğrulama

    func requestVerify(_ id: TransferJob.ID) {
        guard let job = job(id), JobQueue.canVerify(job) else { return }
        verifyChoice = id
    }

    func verify(_ id: TransferJob.ID, checksum: Bool) {
        verifyChoice = nil
        guard let job = job(id), JobQueue.canVerify(job) else { return }
        perform(.progressVerifying) { [weak self] in
            guard let self, let engineURL, let engineInfo else { throw EngineError.engineNotFound }
            let context = EngineContext(executable: engineURL, info: engineInfo, sandboxed: settings.sandboxEngine, lowPriority: settings.lowPriorityIO)
            let report = await engineProvider(job.kind).verify(job, context: context, checksum: checksum)
            if report.result.kind == .cancelled { throw EngineError.cancelled }
            let differences = report.entries.filter { $0.kind != .attributes }.count
            update(id) { $0.appendLog(JobLogEntry(level: .info, key: .logVerified, arguments: [String(differences)])) }
            save()
            verifyPresentation = VerifyPresentation(jobID: id, jobName: job.source.lastPathComponent, report: report)
        }
    }

    // MARK: - Tek seferlik işlemler

    func cancelOperation() {
        if operationTask != nil, operation?.isCancelling == false {
            operation?.isCancelling = true
            operation?.progress = nil
        }
        operationTask?.cancel()
    }

    private func perform(_ title: LKey, _ body: @escaping () async throws -> Void) {
        guard operation == nil else { return }
        operation = OperationState(titleKey: title, progress: nil)
        operationTask = Task {
            defer {
                operation = nil
                operationTask = nil
                presentPendingConsentIfIdle()
                scheduleNext()
            }
            do {
                try await body()
                lastOperationOutcome = Task.isCancelled ? .cancelled : .succeeded
            } catch {
                let cancelled = Task.isCancelled || (error as? EngineError) == .cancelled || error is CancellationError
                lastOperationOutcome = cancelled ? .cancelled : .failed
                if !cancelled { alert = AlertItem(title: t(.errorTitle), message: message(for: error)) }
            }
        }
    }

    func message(for error: Error) -> String {
        guard let error = error as? EngineError else { return error.localizedDescription }
        switch error {
        case .engineNotFound: return t(.errorEngineNotFound)
        case .timedOut: return t(.errorEngineTimeout)
        case .cancelled: return t(.errorCancelled)
        case .sandboxUnavailable: return t(.resultSandboxUnavailable)
        case .failed(let code, let detail):
            // update-rsync.sh derleyici yoksa bunu ayrı bir kodla bildirir.
            if detail.contains("command-line-tools-missing") { return t(.errorEngineBuildTools) }
            let summary = t(.errorFailed, Int(code))
            return detail.isEmpty ? summary : summary + "\n\n" + detail
        }
    }

    func showToast(_ message: String, systemImage: String, revealURL: URL? = nil) {
        toast = Toast(message: message, systemImage: systemImage, revealURL: revealURL)
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { toast = nil }
        }
    }

    // MARK: - Sürükle-bırak ve Finder

    /// Pencereye bırakılan ilk öğe, Yeni İş sayfasında kaynak olur.
    func handleDrop(_ urls: [URL]) {
        guard let first = urls.first(where: \.isFileURL) else { return }
        beginNewJob(source: first)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func revealSource(_ id: TransferJob.ID) {
        if let job = job(id) { reveal(job.source) }
    }

    /// Hedefteki kopya varsa o, yoksa hedef klasör gösterilir. Anlık görüntü işinde en yeni anlık görüntüdeki kopya.
    func revealDestination(_ id: TransferJob.ID) {
        guard var job = job(id) else { return }
        if job.options.snapshots.enabled, let latest = SnapshotStore.latest(in: job.destination) { job.destination = latest }
        let target = job.target(sourceIsDirectory: RsyncEngine.isDirectory(job.source))
        reveal(FileManager.default.fileExists(atPath: target.path) ? target : job.destination)
    }
}

enum AppLinks {
    static let engineWebsite = URL(string: "https://rsync.samba.org")!
    static let engineManual = URL(string: "https://download.samba.org/pub/rsync/rsync.1")!
    static let engineLicense = URL(string: "https://github.com/RsyncProject/rsync/blob/master/COPYING")!
    static var repository: URL { URL(string: "https://github.com/\(AppInfo.repository)")! }
    static var releases: URL { URL(string: "https://github.com/\(AppInfo.repository)/releases")! }
    /// Sistem Ayarları › Bildirimler › Copiator.
    static let notificationSettings = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(AppInfo.bundleIdentifier)")!
}

enum AppInfo {
    nonisolated static let bundleIdentifier = "com.babadogantech.copiator"
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1" }
    /// GitHub deposu ("sahip/ad"); tek kaynağı Info.plist'teki CopiatorRepository anahtarıdır.
    static var repository: String {
        Bundle.main.object(forInfoDictionaryKey: "CopiatorRepository") as? String ?? "berkbb/copiator"
    }
    static var currentYear: String { String(Calendar.current.component(.year, from: .now)) }
}

enum WindowID {
    static let main = "main"
    static let about = "about"
    static let console = "console"
}
