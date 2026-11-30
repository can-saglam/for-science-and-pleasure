import SwiftData
import SwiftUI

/// What the export is before it happens: the three files and where each
/// one goes, then one button that hands them to the share sheet.
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [Item]
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var files: [URL]?
    @State private var detent: PresentationDetent = .medium

    private var count: Int {
        items.filter { !$0.isTrashed && $0.deletedAt == nil }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Everything you\u{2019}ve saved, as files any app can open. Yours to keep.")
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 16) {
                        fileRow("tablecells", "Spreadsheet",
                                "Every detail, for Numbers, Excel or Google Sheets. Google My Maps can pin your places from it.")
                        fileRow("calendar", "Calendar",
                                "Your dated events. Save to Files, tap it, then Add All.")
                        fileRow("doc.plaintext", "Readable list",
                                "A tidy list for Notes or any text app.")
                    }
                }
                .padding(20)
            }
            // Pinned, so the button is on screen at half height and at big
            // text sizes alike.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Group {
                    if count == 0 {
                        Text("Nothing to export yet.")
                            .font(.subheadline)
                            .foregroundStyle(AppBackground.secondaryInk)
                            .frame(maxWidth: .infinity)
                    } else {
                        Button {
                            Haptics.tap()
                            files = LibraryExport.write(items)
                        } label: {
                            Label(count == 1 ? "Export 1 save" : "Export \(count) saves", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .prominentGlass()
                        .controlSize(.large)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 8)
                .background {
                    LinearGradient(
                        stops: [.init(color: AppBackground.sheet.opacity(0), location: 0),
                                .init(color: AppBackground.sheet, location: 0.35)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .ignoresSafeArea()
                }
            }
            .appBackground(AppBackground.sheet)
            .sheetTitle("Export your list") {
                dismiss()
            }
        }
        .foregroundStyle(AppBackground.ink)
        .appColorScheme()
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onAppear { if typeSize.isAccessibilitySize { detent = .large } }
        // Once the files have gone wherever they're going, so has this.
        .sheet(isPresented: Binding(
            get: { files != nil },
            set: { if !$0 { files = nil } }
        ), onDismiss: { dismiss() }) {
            ActivitySheet(
                items: LibraryExport.shareItems(files ?? []),
                excluded: LibraryExport.excludedTargets
            )
            .presentationDetents([.medium, .large])
        }
        // CWG_SETTINGS=export-share is only set by automated test runs.
        .task {
            if ProcessInfo.processInfo.environment["CWG_SETTINGS"] == "export-share" {
                try? await Task.sleep(for: .seconds(1))
                files = LibraryExport.write(items)
            }
        }
    }

    /// A light badge with a dark glyph on every theme: the accent on the
    /// dark ones, white on the papers.
    private var badgeFill: Color { AppBackground.theme.isLight ? .white : AppBackground.accent }
    private var badgeGlyph: Color { AppBackground.theme.isLight ? AppBackground.ink : AppBackground.base }

    private func fileRow(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(badgeGlyph)
                .frame(width: 28, height: 28)
                .background(badgeFill.gradient, in: .rect(cornerRadius: Radius.small, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(AppBackground.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
