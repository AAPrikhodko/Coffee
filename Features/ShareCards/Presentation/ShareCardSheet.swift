import SwiftUI

/// The frame both share screens have in common: the card as it will be
/// sent, the switches under it, and the button at the top.
struct ShareCardSheet<Card: View, Overlay: View, Controls: View>: View {

    let kind: AnalyticsShareCardKind
    var isReady = true
    @ViewBuilder let card: () -> Card
    /// Lies over the preview and never gets into the picture.
    @ViewBuilder let overlay: () -> Overlay
    @ViewBuilder let controls: () -> Controls

    @Environment(\.dismiss) private var dismiss
    @Environment(\.analytics) private var analytics
    @State private var exported: ExportedCard?
    @State private var hasFailed = false

    private struct ExportedCard: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        let scale = ShareCardStyle.previewScale
        NavigationStack {
            ScrollView {
                VStack(spacing: AppSpacing.lg) {
                    card()
                        .scaleEffect(scale)
                        .frame(width: ShareCardStyle.size.width * scale, height: ShareCardStyle.size.height * scale)
                        .overlay { overlay() }
                        .clipShape(AppShape.lg)
                        .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
                        .appShadow(.medium)
                    controls()
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.md)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.app.sheetBackgroundSecondary)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: export) {
                        Text("share.card.cta")
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.app.textOnBrand)
                    }
                    .prominentToolbarButton()
                    .tint(Color.app.brandPrimary)
                    .disabled(!isReady)
                    .accessibilityIdentifier("share.card.cta")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $exported) { exported in
            ShareSheet(items: [exported.url]) { completed in
                if completed { analytics.log(.cardShared(kind)) }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("share.card.failed", isPresented: $hasFailed) {
            Button("common.ok", role: .cancel) {}
        }
    }

    private func export() {
        do {
            exported = ExportedCard(url: try ShareCardExporter.jpegFile(of: card()))
        } catch {
            hasFailed = true
        }
    }
}

enum ShareCardExporter {
    struct RenderingFailed: Error {}

    @MainActor
    static func image(of card: some View) -> UIImage? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = ShareCardStyle.exportScale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    /// One file, replaced every time: the name is what "Save to Files"
    /// suggests, and nothing piles up on the phone.
    @MainActor
    static func jpegFile(of card: some View) throws -> URL {
        guard let data = image(of: card)?.jpegData(compressionQuality: 0.93) else { throw RenderingFailed() }
        let url = FileManager.default.temporaryDirectory.appending(path: "GeoLoCoffee.jpg")
        try data.write(to: url, options: .atomic)
        return url
    }
}

private extension View {
    @ViewBuilder
    func prominentToolbarButton() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }
}

struct ShareCardThemePicker: View {
    @Binding var theme: ShareCardTheme

    var body: some View {
        Picker("share.theme", selection: $theme) {
            Text("share.theme.dark").tag(ShareCardTheme.dark)
            Text("share.theme.light").tag(ShareCardTheme.light)
        }
        .pickerStyle(.segmented)
    }
}

/// Rows of switches in one card, like Settings.
struct ShareCardSwitches: View {

    struct Row: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let isOn: Binding<Bool>
        /// Opens a text field under the row while it is on.
        var text: Binding<String>?
        var placeholder: LocalizedStringKey = ""
    }

    let rows: [Row]
    @FocusState private var focusedRow: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { AppDivider() }
                Toggle(isOn: row.isOn) {
                    Text(row.title)
                        .font(.app.body)
                        .foregroundStyle(Color.app.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.app)
                .padding(.vertical, AppSpacing.sm)
                .frame(minHeight: 44)
                .accessibilityIdentifier("share.switch.\(row.id)")
                .onChange(of: row.isOn.wrappedValue) { _, isOn in
                    // Nothing written yet: go straight to writing.
                    guard let text = row.text else { return }
                    focusedRow = isOn && text.wrappedValue.isEmpty ? row.id : nil
                }
                if let text = row.text, row.isOn.wrappedValue {
                    TextField(row.placeholder, text: text, axis: .vertical)
                        .font(.app.body)
                        .lineLimit(1...5)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .focused($focusedRow, equals: row.id)
                        .padding(AppSpacing.sm)
                        .background(Color.app.sheetBackgroundSecondary, in: AppShape.sm)
                        .padding(.bottom, AppSpacing.sm)
                        .accessibilityIdentifier("share.text.\(row.id)")
                        .onChange(of: text.wrappedValue) { _, value in
                            // Return closes the keyboard: a card note is one paragraph.
                            guard value.contains(where: \.isNewline) else { return }
                            text.wrappedValue = value.components(separatedBy: .newlines).joined(separator: " ")
                                .trimmingCharacters(in: .whitespaces)
                            focusedRow = nil
                        }
                }
            }
        }
        .appCard(padding: AppSpacing.md)
        .animation(.snappy(duration: 0.25), value: rows.map(\.isOn.wrappedValue))
    }
}
