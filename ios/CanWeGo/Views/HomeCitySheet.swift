import MapKit
import SwiftUI

/// Set or change the group's home city from Settings. Same lookup as
/// onboarding, so skipping the city there isn't a dead end.
struct HomeCitySheet: View {
    private enum Field { case city }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var home = HomeStore.shared
    @State private var query = ""
    @State private var chosen: HomeStore.Home?
    @State private var saving = false
    @State private var note: String?
    @FocusState private var focus: Field?

    /// Picking the city that's already home has nothing to save.
    private var isCurrent: Bool {
        guard let chosen, home.isSet else { return false }
        return chosen.locality == home.home.locality && chosen.country == home.home.country
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("The city you go out in. It sets the clock on your cards and where the map opens.")
                        .font(.subheadline)
                        .foregroundStyle(AppBackground.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)

                    if home.isSet {
                        Label {
                            Text("Now: \(Text("\(home.home.locality), \(home.home.country)").fontWeight(.semibold))")
                        } icon: {
                            Image(systemName: "house.fill")
                        }
                        .font(.subheadline)
                        .accessibilityLabel("Home is \(home.home.locality), \(home.home.country)")
                    }

                    CitySearchField(
                        text: $query,
                        chosen: $chosen,
                        prompt: "City",
                        focus: $focus,
                        focusValue: .city,
                        onPick: { _ in note = nil }
                    )

                    if let note {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(AppBackground.warning)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Nothing is saved until this is tapped, as onboarding's
                    // forward button: the field shows the choice first.
                    if chosen != nil {
                        PrimaryButton {
                            Task { await save() }
                        } label: {
                            if saving {
                                ProgressView()
                            } else {
                                Text(isCurrent ? "Already home" : "Set as home")
                            }
                        }
                        .disabled(saving || isCurrent)
                        .padding(.top, 4)
                        .transition(.opacity)
                    }
                }
                .padding(20)
                .animation(Motion.quick.reduced(reduceMotion), value: chosen)
            }
            .scrollDismissesKeyboard(.interactively)
            .appBackground(AppBackground.sheet)
            .sheetTitle("Home city") {
                dismiss()
            }
        }
        .foregroundStyle(AppBackground.ink)
        .appColorScheme()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { focus = .city }
    }

    private func save() async {
        guard let chosen, !saving else { return }
        saving = true
        defer { saving = false }
        note = nil
        if let error = await HomeStore.shared.save(chosen) {
            note = error
            return
        }
        Haptics.success()
        dismiss()
    }
}
