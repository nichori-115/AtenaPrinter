import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
final class StorageSettingsModel: ObservableObject {
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    func clearMessages() {
        errorMessage = nil
        statusMessage = nil
    }
}

struct StorageSettingsSheet: View {
    @EnvironmentObject var store: Store
    @Binding var isPresented: Bool
    @StateObject private var vm = StorageSettingsModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("住所録の保存場所")
                    .font(.title2.bold())
                Spacer()
                Button("閉じる") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 10)

            Form {
                Section("現在の保存場所") {
                    HStack(spacing: 8) {
                        Image(systemName: store.isCustomLocation ? "externaldrive" : "internaldrive")
                            .foregroundStyle(.secondary)
                        Text(store.isCustomLocation ? "カスタム保存先" : "標準の保存先（iCloud同期対象外）")
                            .font(.callout.bold())
                        Spacer()
                    }
                    Text(store.displayPath)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(3)
                    Text("住所録は外部に送信されず、このファイルに自動保存されます。USBメモリ等に移動すると、抜いている間はこのMac上にデータが残りません。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if store.isHighExposureLocation {
                        Label("デスクトップ・書類・ダウンロード・iCloud Drive 内は、クラウド同期や外部ツール／AIから参照されやすいため、標準の保存場所または外付けドライブの利用をおすすめします。",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    HStack(spacing: 10) {
                        Button("Finderで表示") { store.revealInFinder() }
                        Button("保存先を移動…") { moveLocation() }
                        Button("既存のファイルを開く…") { openFile() }
                        if store.isCustomLocation {
                            Button("標準の場所に戻す…") { returnToStandard() }
                        }
                    }

                    if let error = vm.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let status = vm.statusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 520, height: 320)
    }

    private func moveLocation() {
        vm.clearMessages()
        let panel = NSSavePanel()
        panel.title = "住所録の保存先を選択"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = store.fileURL.lastPathComponent
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        if dest.standardizedFileURL == store.fileURL.standardizedFileURL { return }

        var removeOld = false
        if FileManager.default.fileExists(atPath: store.fileURL.path) {
            let alert = NSAlert()
            alert.messageText = "元の場所にあった古い住所録ファイルを削除しますか？"
            alert.informativeText = "Mac本体にデータを残したくない場合（USBメモリへの移動など）は削除を選んでください。"
            alert.addButton(withTitle: "元のファイルを削除")
            alert.addButton(withTitle: "残す")
            removeOld = alert.runModal() == .alertFirstButtonReturn
        }

        do {
            try store.moveStorageLocation(to: dest, removeOldFile: removeOld)
            vm.statusMessage = "保存先を移動しました。"
        } catch {
            vm.errorMessage = error.localizedDescription
        }
    }

    private func openFile() {
        vm.clearMessages()
        let panel = NSOpenPanel()
        panel.title = "住所録ファイルを選択"
        panel.allowedContentTypes = [.json, .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.openExistingFile(at: url)
            vm.statusMessage = "住所録ファイルを読み込みました。"
        } catch {
            vm.errorMessage = error.localizedDescription
        }
    }

    private func returnToStandard() {
        vm.clearMessages()
        let alert = NSAlert()
        alert.messageText = "標準の保存場所に戻しますか？"
        alert.informativeText = "現在のデータを ~/Library/Application Support/AtenaPrinter/data.json にコピーします。元のカスタムファイルは削除しますか？"
        alert.addButton(withTitle: "残して戻す")
        alert.addButton(withTitle: "削除して戻す")
        alert.addButton(withTitle: "キャンセル")
        let res = alert.runModal()
        guard res != .alertThirdButtonReturn else { return }
        let removeOld = res == .alertSecondButtonReturn
        do {
            try store.switchToStandardLocation(copyCurrentIfUnlocked: true, removeOldCustomFile: removeOld)
            vm.statusMessage = "標準の保存場所に戻しました。"
        } catch {
            vm.errorMessage = error.localizedDescription
        }
    }
}

struct MissingFileView: View {
    @EnvironmentObject var store: Store
    let url: URL

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.badge.questionmark")
                .font(.system(size: 48))
                .foregroundStyle(.orange)
            Text("保存先の住所録が見つかりません")
                .font(.title2.bold())
            Text((url.path as NSString).abbreviatingWithTildeInPath)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            Text("USBメモリや外付けドライブを取り外している場合は、接続してから「再読み込み」を押してください。\n既存データを守るため、自動保存は停止しています。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Button("再読み込み") { store.reloadFromCurrentURL() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Button("別のファイルを開く…") { openOther() }
            }
            HStack(spacing: 16) {
                Button("標準の保存場所を使う") {
                    try? store.switchToStandardLocation(copyCurrentIfUnlocked: false)
                }
                Button("この場所に新しく作成") {
                    do {
                        try store.createNewAtCurrentURL()
                    } catch {
                        NSAlert(error: error).runModal()
                    }
                }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(32)
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openOther() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .data]
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        do {
            try store.openExistingFile(at: picked)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

struct UnreadableFileView: View {
    @EnvironmentObject var store: Store
    let url: URL
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.badge.exclamationmark")
                .font(.system(size: 48))
                .foregroundStyle(.red)
            Text("住所録ファイルを読み込めませんでした")
                .font(.title2.bold())
            Text((url.path as NSString).abbreviatingWithTildeInPath)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            Text("\(message)\n既存データを保護するため、自動上書きは停止しています。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Button("Finderで表示") { store.revealInFinder() }
                Button("別のファイルを開く…") { openOther() }
                Button("標準の保存場所を使う") {
                    try? store.switchToStandardLocation(copyCurrentIfUnlocked: false)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openOther() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .data]
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        do {
            try store.openExistingFile(at: picked)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
