import SwiftUI

struct PreviewPaperBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        scheme == .dark ? Color(white: 0.14) : Color(red: 0.94, green: 0.93, blue: 0.91)
    }
}

struct RecipientPreview: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: UIState
    let recipient: Recipient
    let ids: [Recipient.ID]
    let index: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(recipient.displayName).font(.headline).lineLimit(1)
                Spacer()
                if let problem = recipient.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize()
                } else if let warning = Postcard.addressWarning(recipient, settings: store.settings) {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).fixedSize()
                        .help("年賀はがきの印刷部分に重ならないよう、住所の文字を小さくしています。住所を短くできないか確認してください。")
                }
                if !recipient.isSending {
                    Text(recipient.isMourning ? "喪中・印刷対象外" : "印刷対象外")
                        .foregroundStyle(.secondary).fixedSize()
                }
            }
            .padding(.horizontal, 20).frame(height: 42)
            GeometryReader { geometry in
                let aspect = Postcard.widthMM / Postcard.heightMM
                let fit = min(geometry.size.width - 48, (geometry.size.height - 36) * aspect)
                let width = max(1, fit) * ui.zoom
                ScrollView([.horizontal, .vertical]) {
                    PostcardView(recipient: recipient, sender: store.sender(for: recipient), settings: store.settings)
                        .frame(width: width, height: width / aspect)
                        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                        .padding(.vertical, 18).padding(.horizontal, 24)
                        .frame(minWidth: geometry.size.width, minHeight: geometry.size.height)
                }
                .defaultScrollAnchor(.center)
            }
            HStack(spacing: 12) {
                if ui.selection.count == 1 {
                    Button { ui.selection = [ids[index - 1]] } label: {
                        Label("前の宛先", systemImage: "chevron.left")
                    }.disabled(index == 0)
                    Text("\(index + 1) / \(ids.count)").monospacedDigit()
                    Button { ui.selection = [ids[index + 1]] } label: {
                        Label("次の宛先", systemImage: "chevron.right")
                    }.disabled(index + 1 == ids.count)
                } else {
                    Text("\(ui.selection.count)件を選択中")
                }
                Spacer()
                Button { ui.zoom -= 0.25 } label: {
                    Label("縮小", systemImage: "minus.magnifyingglass")
                }.disabled(ui.zoom <= 0.5)
                Button("全体表示", systemImage: "arrow.up.left.and.arrow.down.right") { ui.zoom = 1 }
                    .labelStyle(.titleAndIcon).help("画面に合わせる")
                Button { ui.zoom += 0.25 } label: {
                    Label("拡大", systemImage: "plus.magnifyingglass")
                }.disabled(ui.zoom >= 3)
            }
            .labelStyle(.iconOnly).buttonStyle(.plain)
            .padding(.horizontal, 20).frame(height: 46)
        }
    }
}
