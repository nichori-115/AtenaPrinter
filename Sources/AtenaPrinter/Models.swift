import Foundation
import SwiftUI
import AppKit
import Combine
import CoreText

struct Sender: Identifiable, Codable, Hashable {
    var id = UUID()
    /// パターン名 (例: 家族, 個人, 仕事)
    var label = "家族"
    var enabled = true
    var postalCode = ""
    var address1 = ""
    var address2 = ""
    var lastName = ""
    var givenNames = [GivenName()]
}

extension Sender {
    // Tolerant decoding (older versions had no id/label).
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? "家族"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        postalCode = try c.decodeIfPresent(String.self, forKey: .postalCode) ?? ""
        address1 = try c.decodeIfPresent(String.self, forKey: .address1) ?? ""
        address2 = try c.decodeIfPresent(String.self, forKey: .address2) ?? ""
        lastName = try c.decodeIfPresent(String.self, forKey: .lastName) ?? ""
        givenNames = try c.decodeIfPresent([GivenName].self, forKey: .givenNames) ?? [GivenName()]
        if givenNames.isEmpty { givenNames = [GivenName()] }
    }
}

/// 住所の数字の印刷方法
enum AddressDigitStyle: String, Codable, CaseIterable {
    case kanji
    case tatechuyoko
}

struct PostcardFont: Identifiable, Hashable {
    let id: String
    let label: String
}

struct PrintSettings: Codable, Hashable {
    private static let installedNames: Set<String> = {
        let postScriptNames = CTFontManagerCopyAvailablePostScriptNames() as? [String] ?? []
        let families = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
        return Set(postScriptNames).union(families)
    }()

    static func installedFontNames() -> Set<String> { installedNames }

    static func isFontInstalled(_ name: String) -> Bool {
        installedNames.contains(name)
    }

    static func preferredFontName(_ name: String, installed: Set<String>) -> String {
        name == "Hiragino Sans" && installed.contains("HiraginoSans-W3") ? "HiraginoSans-W3" : name
    }

    static func availableFonts() -> [PostcardFont] {
        let installed = installedNames
        let candidates = [
            ("ヒラギノ明朝", ["Hiragino Mincho ProN", "HiraMinProN-W3"]),
            ("游明朝", ["YuMin-Medium", "YuMincho"]),
            ("游教科書体", ["YuKyokasho-Medium", "YuKyokasho", "YuKyokasho Yoko"]),
            ("ヒラギノ角ゴ", ["HiraginoSans-W3", "Hiragino Sans"]),
            ("ヒラギノ丸ゴ", ["HiraMaruProN-W4", "Hiragino Maru Gothic ProN"])
        ]
        var fonts: [PostcardFont] = []
        for (label, names) in candidates {
            if let name = names.first(where: { installed.contains($0) }) {
                fonts.append(PostcardFont(id: name, label: label))
            }
        }
        return fonts.isEmpty ? [PostcardFont(id: "Hiragino Mincho ProN", label: "ヒラギノ明朝")] : fonts
    }

    /// Printer offset in millimetres (positive = right / down).
    var offsetX: Double = 0
    var offsetY: Double = 0
    var fontName = "Hiragino Mincho ProN"
    var addressDigits: AddressDigitStyle = .kanji
    var showGuides = true
    var nameAlign: NameAlign = .justify
    var singleCharPosition: SingleCharPosition = .center
    /// 4人以上の連名を「筆頭者 様／ご家族様」の2列にまとめる
    var familyAbbreviation = false
    /// 差出人が4人以上なら「筆頭者／家族一同」にまとめる
    var senderFamilyAbbreviation = false

    init() {}
    // Tolerant decoding so settings saved by older versions still load.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        offsetX = try c.decodeIfPresent(Double.self, forKey: .offsetX) ?? 0
        offsetY = try c.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0
        let savedName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? "Hiragino Mincho ProN"
        fontName = Self.preferredFontName(savedName, installed: Self.installedFontNames())
        addressDigits = try c.decodeIfPresent(AddressDigitStyle.self, forKey: .addressDigits) ?? .kanji
        showGuides = try c.decodeIfPresent(Bool.self, forKey: .showGuides) ?? true
        nameAlign = try c.decodeIfPresent(NameAlign.self, forKey: .nameAlign) ?? .justify
        singleCharPosition = try c.decodeIfPresent(SingleCharPosition.self, forKey: .singleCharPosition) ?? .center
        familyAbbreviation = try c.decodeIfPresent(Bool.self, forKey: .familyAbbreviation) ?? false
        senderFamilyAbbreviation = try c.decodeIfPresent(Bool.self, forKey: .senderFamilyAbbreviation) ?? false
    }
}

/// 連名で長さの違う名の揃え方
enum NameAlign: String, Codable, CaseIterable {
    case top       // 頭揃え
    case justify   // 均等割付 (上端・下端とも揃える)
}
/// 1文字の名の位置
enum SingleCharPosition: String, Codable, CaseIterable {
    case top, center
}

@MainActor
final class Store: ObservableObject {
    @Published var recipients: [Recipient] = [] { didSet { scheduleSave() } }
    /// 差出人パターン (例: 家族 / 自分だけ / 実家)
    @Published var senders: [Sender] = [Sender()] { didSet { scheduleSave() } }
    @Published var defaultSenderID: UUID? { didSet { scheduleSave() } }

    var defaultSender: Sender { senders.first { $0.id == defaultSenderID } ?? senders.first ?? Sender() }
    /// The sender printed on a recipient's card: its chosen pattern, else the default.
    func sender(for r: Recipient) -> Sender {
        if let id = r.senderID, let s = senders.first(where: { $0.id == id }) { return s }
        return defaultSender
    }
    func senderBinding(_ id: UUID?) -> Binding<Sender> {
        Binding(get: { [unowned self] in self.senders.first { $0.id == id } ?? self.defaultSender },
                set: { [unowned self] v in
                    if let i = self.senders.firstIndex(where: { $0.id == id }) { self.senders[i] = v }
                })
    }
    @Published var settings = PrintSettings() { didSet { scheduleSave() } }

    private struct Snapshot: Codable {
        var recipients: [Recipient]
        var sender: Sender?          // legacy (single sender)
        var senders: [Sender]?
        var defaultSenderID: UUID?
        var settings: PrintSettings
    }

    private let url: URL
    private var pendingSave: Task<Void, Never>?
    private var lifecycle: AnyCancellable?

    private static func defaultURL() -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AtenaPrinter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("data.json")
    }
    private var loading = false

    init(fileURL: URL? = nil) {
        url = fileURL ?? Self.defaultURL()
        // Keep this observer on the store: the last window can close before the app quits.
        let notifications = NotificationCenter.default
        lifecycle = notifications.publisher(for: NSApplication.willTerminateNotification)
            .merge(with: notifications.publisher(for: NSApplication.didResignActiveNotification))
            .sink { [weak self] _ in self?.flushPendingSave() }
        loading = true
        if let data = try? Data(contentsOf: url),
           let s = try? JSONDecoder().decode(Snapshot.self, from: data) {
            recipients = s.recipients; settings = s.settings
            senders = s.senders ?? [s.sender ?? Sender()]
            if senders.isEmpty { senders = [Sender()] }
            defaultSenderID = s.defaultSenderID
        }
        if !senders.contains(where: { $0.id == defaultSenderID }) { defaultSenderID = senders.first?.id }
        loading = false
    }

    /// Cards to print: checked and not 喪中.
    var printTargets: [Recipient] { recipients.filter(\.isSending) }

    func removeRecipients(_ ids: Set<Recipient.ID>) {
        recipients.removeAll { ids.contains($0.id) }
    }

    func clearRecipients() {
        recipients = []
    }

    /// Binding to one field of a recipient by id (for Table cells).
    func binding<T>(_ id: Recipient.ID, _ kp: WritableKeyPath<Recipient, T>) -> Binding<T> {
        Binding(get: { [unowned self] in
            self.recipients.first { $0.id == id }?[keyPath: kp] ?? Recipient()[keyPath: kp]
        }, set: { [unowned self] v in
            if let i = self.recipients.firstIndex(where: { $0.id == id }) { self.recipients[i][keyPath: kp] = v }
        })
    }

    private func scheduleSave() {
        guard !loading else { return }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) }
            catch { return }
            guard !Task.isCancelled else { return }
            self?.flushPendingSave()
        }
    }

    private func flushPendingSave() {
        guard let pendingSave else { return }
        pendingSave.cancel()
        let s = Snapshot(recipients: recipients, sender: nil, senders: senders, defaultSenderID: defaultSenderID, settings: settings)
        do {
            try JSONEncoder().encode(s).write(to: url, options: .atomic)
            self.pendingSave = nil
        } catch {
            // Leave the save pending so a later edit or lifecycle notification retries it.
            NSLog("住所録を保存できませんでした: %@", error.localizedDescription)
        }
    }
}
