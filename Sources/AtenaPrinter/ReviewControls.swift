import SwiftUI
import AppKit

struct PrintGrid: View {
    @EnvironmentObject var store: Store
    let targets: [Recipient]
    @ObservedObject var ui: UIState

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], spacing: 16) {
                ForEach(Array(targets.enumerated()), id: \.element.id) { index, person in
                    Button {
                        ui.currentID = person.id
                        ui.grid = false
                    } label: {
                        VStack {
                            PostcardView(recipient: person, sender: store.sender(for: person), settings: store.settings)
                                .shadow(radius: 2)
                            Text("\(index + 1) · \(person.displayName)").lineLimit(1)
                        }
                    }.buttonStyle(.plain)
                }
            }.padding(8)
        }
    }
}

struct PrinterCorrections: View {
    @Binding var settings: PrintSettings

    var body: some View {
        let printers = NSPrinter.printerNames
        if !printers.isEmpty {
            Menu("プリンタ別の補正", systemImage: "printer") {
                ForEach(printers, id: \.self) { name in
                    let key = "printer.offset." + name
                    Menu(name) {
                        if let pair = UserDefaults.standard.array(forKey: key) as? [Double], pair.count == 2 {
                            Button("適用（\(pair[0], specifier: "%.1f"), \(pair[1], specifier: "%.1f") mm）") {
                                settings.offsetX = pair[0]
                                settings.offsetY = pair[1]
                            }
                        }
                        Button("現在の補正を保存") {
                            UserDefaults.standard.set([settings.offsetX, settings.offsetY], forKey: key)
                        }
                    }
                }
            }
        }
    }
}

struct YearHistory: View {
    @Binding var recipient: Recipient
    private var season: Int {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.component(.year, from: Date()) + (calendar.component(.month, from: Date()) >= 10 ? 1 : 0)
    }

    private func flag(_ key: WritableKeyPath<Recipient, Set<Int>?>, _ year: Int) -> Binding<Bool> {
        Binding(get: { recipient[keyPath: key]?.contains(year) == true }, set: { enabled in
            var values = recipient[keyPath: key] ?? []
            if enabled { values.insert(year) } else { values.remove(year) }
            recipient[keyPath: key] = values
        })
    }

    var body: some View {
        DisclosureGroup("年賀状の記録") {
            ForEach((season-2...season).reversed(), id: \.self) { year in
                HStack {
                    Text("\(String(year))年")
                    Spacer()
                    Toggle("送った", isOn: flag(\.sentYears, year))
                    Toggle("届いた", isOn: flag(\.receivedYears, year))
                }.toggleStyle(.checkbox)
            }
        }
    }
}
