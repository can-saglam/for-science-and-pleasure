import SwiftUI

/// The one full-width primary action: the white glass pill with its
/// label in `onProminent`, large, the label in the headline weight. Its
/// caller does its own haptic, since a save and a tap feel different.
struct PrimaryButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    init(action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Label) {
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) {
            label()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .primaryButtonStyle()
    }
}

extension PrimaryButton where Label == SwiftUI.Label<Text, Image> {
    /// A title with a symbol before it.
    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.init(action: action) { SwiftUI.Label(title, systemImage: systemImage) }
    }
}

extension PrimaryButton where Label == Text {
    init(_ title: String, action: @escaping () -> Void) {
        self.init(action: action) { Text(title) }
    }
}

extension View {
    /// The primary button's look, for a control that isn't a plain Button
    /// (the invite's ShareLink). Its label fills the width itself.
    func primaryButtonStyle() -> some View {
        font(.headline)
            .prominentGlass()
            .controlSize(.large)
    }
}
