import Foundation
import Contacts
import SwiftUI

/// Import from the macOS Contacts app (iCloud etc.).
enum ContactsImporter {
    static let store = CNContactStore()

    static func requestAccess() async -> Bool {
        (try? await store.requestAccess(for: .contacts)) ?? false
    }

    static func groups() -> [CNGroup] {
        (try? store.groups(matching: nil))?.sorted { $0.name < $1.name } ?? []
    }

    static let keys: [CNKeyDescriptor] = [
        CNContactFamilyNameKey, CNContactGivenNameKey, CNContactPostalAddressesKey,
        CNContactRelationsKey, CNContactOrganizationNameKey,
    ].map { $0 as CNKeyDescriptor }

    /// - Parameters:
    ///   - groupID: nil = all contacts
    ///   - includeRelations: add spouse/children from 「関係」 as 連名
    static func fetch(groupID: String?, includeRelations: Bool) -> [Recipient] {
        let req = CNContactFetchRequest(keysToFetch: keys)
        if let groupID { req.predicate = CNContact.predicateForContactsInGroup(withIdentifier: groupID) }
        req.sortOrder = .userDefault
        var out: [Recipient] = []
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
            out.append(r)
        }
        return out
    }

    private static func preferredAddress(_ c: CNContact) -> CNPostalAddress? {
        let home = c.postalAddresses.first { $0.label == CNLabelHome }
        return (home ?? c.postalAddresses.first)?.value
    }

    /// 配偶者・パートナー・子 → given names, in that order (max 5).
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

    /// "山田 花子" / "山田花子" / "花子" → "花子"
    static func givenName(from full: String, familyName: String) -> String {
        var s = full.trimmingCharacters(in: .whitespaces)
        if !familyName.isEmpty, s.hasPrefix(familyName) { s = String(s.dropFirst(familyName.count)) }
        s = s.trimmingCharacters(in: .whitespaces)
        if let last = s.split(whereSeparator: { $0 == " " || $0 == "　" }).last { return String(last) }
        return s
    }
}

/// Sheet: choose a group, preview count, import.
struct ContactsImportSheet: View {
    @EnvironmentObject var store: Store
    @Binding var isPresented: Bool
    let onImport: (Recipient.ID) -> Void
    @StateObject private var vm = ContactsImportModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("連絡先から取り込み").font(.title2).bold()
            switch vm.state {
            case .loading:
                ProgressView("連絡先へのアクセスを確認中…")
            case .denied:
                Text("連絡先へのアクセスが許可されていません。\nシステム設定 › プライバシーとセキュリティ › 連絡先 で「宛名印刷」を許可してください。")
                    .foregroundStyle(.secondary)
            case .ready:
                Picker("グループ", selection: $vm.groupID) {
                    Text("すべての連絡先").tag(String?.none)
                    ForEach(vm.groups, id: \.identifier) { g in Text(g.name).tag(Optional(g.identifier)) }
                }
                Toggle("「関係」(配偶者・子) を連名として取り込む", isOn: $vm.includeRelations)
                Toggle("同じ名前・郵便番号の宛先はスキップ", isOn: $vm.skipDuplicates)
                Text("住所が登録されている連絡先: \(vm.preview.count)件").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("キャンセル") { isPresented = false }.keyboardShortcut(.cancelAction)
                Button("取り込む") {
                    var new = vm.preview
                    if vm.skipDuplicates {
                        let existing = Set(store.recipients.map(\.dedupKey))
                        new.removeAll { existing.contains($0.dedupKey) }
                    }
                    store.recipients.append(contentsOf: new)
                    if let first = new.first { onImport(first.id) }
                    isPresented = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(vm.state != .ready || vm.preview.isEmpty)
            }
        }
        .padding(20).frame(width: 440)
        .task { await vm.load() }
        .onChange(of: vm.groupID) { vm.refresh() }
        .onChange(of: vm.includeRelations) { vm.refresh() }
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
    @Published var preview: [Recipient] = []

    func load() async {
        guard await ContactsImporter.requestAccess() else { state = .denied; return }
        groups = ContactsImporter.groups()
        refresh()
        state = .ready
    }
    func refresh() {
        preview = ContactsImporter.fetch(groupID: groupID, includeRelations: includeRelations)
    }
}

extension Recipient {
    var dedupKey: String { "\(lastName)|\(firstName)|\(postalCode.filter(\.isNumber))" }
}
