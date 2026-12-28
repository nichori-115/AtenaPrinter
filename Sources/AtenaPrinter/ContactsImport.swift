import Foundation
import Contacts
import SwiftUI

/// Import from the macOS Contacts app (iCloud etc.).
enum ContactsImporter {
    struct Candidate: Identifiable {
        let id: String
        var recipient: Recipient
    }

    static let store = CNContactStore()

    static func requestAccess() async -> Bool {
        (try? await store.requestAccess(for: .contacts)) ?? false
    }

    static func groups() -> [CNGroup] {
        (try? store.groups(matching: nil))?.sorted { $0.name < $1.name } ?? []
    }

    static let keys: [CNKeyDescriptor] = [
        CNContactIdentifierKey, CNContactFamilyNameKey, CNContactGivenNameKey,
        CNContactPostalAddressesKey, CNContactRelationsKey, CNContactOrganizationNameKey,
    ].map { $0 as CNKeyDescriptor }

    /// - Parameters:
    ///   - groupID: nil = all contacts
    ///   - includeRelations: add spouse/children from 「関係」 as 連名
    static func fetch(groupID: String?, includeRelations: Bool) -> [Recipient] {
        fetchCandidates(groupID: groupID, includeRelations: includeRelations).map(\.recipient)
    }

    static func fetchCandidates(groupID: String?, includeRelations: Bool) -> [Candidate] {
        let req = CNContactFetchRequest(keysToFetch: keys)
        if let groupID { req.predicate = CNContact.predicateForContactsInGroup(withIdentifier: groupID) }
        req.sortOrder = .userDefault
        var out: [Candidate] = []
        try? store.enumerateContacts(with: req) { c, _ in
            guard let addr = preferredAddress(c) else { return }   // 住所がない人はスキップ
            var r = Recipient()
            r.lastName = c.familyName
            r.firstName = c.givenName
            if r.lastName.isEmpty && r.firstName.isEmpty {
                guard !c.organizationName.isEmpty else { return }
                r.lastName = c.organizationName
                r.honorific = "御中"
            }
            r.postalCode = addr.postalCode.filter(\.isNumber)
            let lines = addr.street.split(whereSeparator: \.isNewline).map(String.init)
            r.address1 = addr.state + addr.city + addr.subLocality + (lines.first ?? "")
            r.address2 = lines.dropFirst().joined(separator: " ")
            if includeRelations { r.renmei = relationNames(c).map(GivenName.init) }
            out.append(Candidate(id: c.identifier, recipient: r))
        }
        return out
    }

    private static func preferredAddress(_ c: CNContact) -> CNPostalAddress? {
        let home = c.postalAddresses.first { $0.label == CNLabelHome }
        return (home ?? c.postalAddresses.first)?.value
    }

    /// 配偶者・パートナー・子 → given names (or "別姓 名" for separate surname), in that order (max 5).
    private static func relationNames(_ c: CNContact) -> [String] {
        let order = [CNLabelContactRelationSpouse, CNLabelContactRelationWife, CNLabelContactRelationHusband,
                     CNLabelContactRelationPartner, CNLabelContactRelationChild,
                     CNLabelContactRelationSon, CNLabelContactRelationDaughter]
        let rels = c.contactRelations
            .filter { order.contains($0.label ?? "") }
            .sorted { order.firstIndex(of: $0.label ?? "")! < order.firstIndex(of: $1.label ?? "")! }
        return rels.prefix(5).map { givenName(from: $0.value.name, familyName: c.familyName) }
            .filter { !$0.isEmpty }
    }

    /// "山田 花子" / "山田花子" / "花子" → "花子"; "佐藤 花子" (different surname from "山田") → "佐藤 花子"
    static func givenName(from full: String, familyName: String) -> String {
        let s = full.trimmingCharacters(in: .whitespaces)
        if !familyName.isEmpty, s.hasPrefix(familyName) {
            let rest = String(s.dropFirst(familyName.count)).trimmingCharacters(in: .whitespaces)
            return rest
        }
        let parts = s.split(whereSeparator: { $0 == " " || $0 == "　" }).map(String.init)
        if parts.count >= 2 {
            return parts.joined(separator: " ")
        }
        return s
    }
}

/// Sheet: choose a group, search & check contacts to import.
struct ContactsImportSheet: View {
    @Environment(\.undoManager) private var undoManager
    @EnvironmentObject var store: Store
    @Binding var isPresented: Bool
    let onImport: (Recipient.ID) -> Void
    @StateObject private var vm = ContactsImportModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("連絡先から取り込み").font(.title2).bold()
            switch vm.state {
            case .loading:
                Spacer()
                HStack {
                    Spacer()
                    ProgressView("連絡先へのアクセスを確認中…")
                    Spacer()
                }
                Spacer()
            case .denied:
                Text("連絡先へのアクセスが許可されていません。\nシステム設定 › プライバシーとセキュリティ › 連絡先 で「宛名印刷」を許可してください。")
                    .foregroundStyle(.secondary)
                Spacer()
            case .ready:
                VStack(alignment: .leading, spacing: 8) {
                    Picker("グループ", selection: $vm.groupID) {
                        Text("すべての連絡先").tag(String?.none)
                        ForEach(vm.groups, id: \.identifier) { g in Text(g.name).tag(Optional(g.identifier)) }
                    }
                    Toggle("「関係」(配偶者・子) を連名として取り込む", isOn: $vm.includeRelations)
                    Toggle("登録済みの宛先を除外", isOn: $vm.skipDuplicates)
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("名前・住所・郵便番号で検索", text: $vm.search)
                        .textFieldStyle(.plain)
                    if !vm.search.isEmpty {
                        Button { vm.search = "" } label: {
                            Label("検索をクリア", systemImage: "xmark.circle.fill")
                                .labelStyle(.iconOnly)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

                HStack {
                    Text(summaryText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button(vm.search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "すべて選択" : "表示中を選択") {
                        vm.selectVisible()
                    }
                    .disabled(vm.visibleCandidates.isEmpty || vm.visibleCandidates.allSatisfy { vm.selectedIDs.contains($0.id) })
                    Button(vm.search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "すべて解除" : "表示中を解除") {
                        vm.deselectVisible()
                    }
                    .disabled(!vm.visibleCandidates.contains { vm.selectedIDs.contains($0.id) })
                }
                .buttonStyle(.borderless)
                .controlSize(.small)

                Group {
                    if vm.visibleCandidates.isEmpty {
                        VStack {
                            Spacer()
                            Text(vm.search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "取り込める連絡先がありません"
                                 : "該当する連絡先がありません")
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(vm.visibleCandidates) { candidate in
                            let isSelected = vm.selectedIDs.contains(candidate.id)
                            let isDuplicate = vm.existingKeys.contains(candidate.recipient.dedupKey)
                            Button {
                                vm.toggle(candidate.id)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 16))
                                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(candidate.recipient.displayName.trimmingCharacters(in: .whitespaces).isEmpty
                                                 ? "名前未入力" : candidate.recipient.displayName)
                                                .fontWeight(.medium)
                                                .foregroundStyle(.primary)
                                            if isDuplicate {
                                                Text("登録済み")
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(.quaternary, in: Capsule())
                                            }
                                        }
                                        Text(formattedAddress(for: candidate.recipient))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .listStyle(.plain)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.separator, lineWidth: 1)
                )
            }
            HStack {
                Spacer()
                Button("キャンセル") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button(vm.importableCandidates.isEmpty ? "取り込む" : "\(vm.importableCandidates.count)件を取り込む") {
                    let new = vm.importableCandidates.map(\.recipient)
                    guard store.appendSafely(new, undo: undoManager) else { return }
                    if let first = new.first { onImport(first.id) }
                    isPresented = false
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(vm.state != .ready || vm.importableCandidates.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 500, height: 520)
        .task {
            await vm.load(existingKeys: Set(store.recipients.map(\.dedupKey)))
        }
        .onChange(of: store.recipients) {
            vm.existingKeys = Set(store.recipients.map(\.dedupKey))
        }
        .onChange(of: vm.groupID) { vm.groupChanged() }
        .onChange(of: vm.includeRelations) { vm.relationsChanged() }
    }

    private var summaryText: String {
        let base = "選択中 \(vm.importableCandidates.count)件 / 候補 \(vm.visibleCandidates.count)件"
        if vm.skipDuplicates && vm.duplicateCount > 0 {
            return "\(base)（登録済み\(vm.duplicateCount)件を除外）"
        }
        return base
    }

    private func formattedAddress(for r: Recipient) -> String {
        let zip = r.postalCode
        let zipPart: String
        if zip.count == 7 {
            zipPart = "〒\(zip.prefix(3))-\(zip.suffix(4)) "
        } else if !zip.isEmpty {
            zipPart = "〒\(zip) "
        } else {
            zipPart = ""
        }
        let addr = r.address1 + r.address2
        return zipPart + (addr.isEmpty ? "住所未入力" : addr)
    }
}

@MainActor
final class ContactsImportModel: ObservableObject {
    enum State { case loading, denied, ready }
    @Published var state = State.loading
    @Published var groups: [CNGroup] = []
    @Published var groupID: String?
    @Published var includeRelations = true
    @Published var skipDuplicates = true
    @Published var candidates: [ContactsImporter.Candidate] = []
    @Published var selectedIDs: Set<String> = []
    @Published var search = ""
    @Published var existingKeys: Set<String> = []

    var duplicateCount: Int {
        candidates.filter { existingKeys.contains($0.recipient.dedupKey) }.count
    }

    var visibleCandidates: [ContactsImporter.Candidate] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return candidates.filter { c in
            if skipDuplicates && existingKeys.contains(c.recipient.dedupKey) { return false }
            if query.isEmpty { return true }
            let r = c.recipient
            return (r.displayName + r.address1 + r.address2 + r.postalCode)
                .localizedStandardContains(query)
        }
    }

    var importableCandidates: [ContactsImporter.Candidate] {
        candidates.filter { c in
            if skipDuplicates && existingKeys.contains(c.recipient.dedupKey) { return false }
            return selectedIDs.contains(c.id)
        }
    }

    func load(existingKeys: Set<String>) async {
        self.existingKeys = existingKeys
        guard await ContactsImporter.requestAccess() else { state = .denied; return }
        groups = ContactsImporter.groups()
        candidates = ContactsImporter.fetchCandidates(groupID: groupID, includeRelations: includeRelations)
        selectedIDs = []
        state = .ready
    }

    func groupChanged() {
        guard state == .ready else { return }
        candidates = ContactsImporter.fetchCandidates(groupID: groupID, includeRelations: includeRelations)
        let validIDs = Set(candidates.map(\.id))
        if groupID != nil {
            selectedIDs = Set(candidates.filter { !existingKeys.contains($0.recipient.dedupKey) }.map(\.id))
        } else {
            selectedIDs = selectedIDs.intersection(validIDs)
        }
    }

    func relationsChanged() {
        guard state == .ready else { return }
        candidates = ContactsImporter.fetchCandidates(groupID: groupID, includeRelations: includeRelations)
        let validIDs = Set(candidates.map(\.id))
        selectedIDs = selectedIDs.intersection(validIDs)
    }

    func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func selectVisible() {
        for c in visibleCandidates {
            selectedIDs.insert(c.id)
        }
    }

    func deselectVisible() {
        for c in visibleCandidates {
            selectedIDs.remove(c.id)
        }
    }

    func clearSelection() {
        selectedIDs.removeAll()
    }
}

extension Recipient {
    var dedupKey: String { "\(lastName)|\(firstName)|\(postalCode.filter(\.isNumber))" }
}
