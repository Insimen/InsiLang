import SwiftUI

@MainActor
struct InsiScorePanel: View {
    typealias Evaluate = @MainActor (Int32) -> Int64

    private let evaluate: Evaluate
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AccessibilityFocusState private var scoreHasAccessibilityFocus: Bool
    @State private var input = ""
    @State private var score: Int64?

    init(evaluate: @escaping Evaluate) {
        self.evaluate = evaluate
    }

    private var number: Int32? { NativeScoreInput.parse(input) }

    private var fieldValue: Binding<String> {
        Binding(
            get: { input },
            set: { value in
                input = value
                score = nil
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Calculate score")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                inputGroup
                primaryAction
                Divider()
                result
            }
            .frame(maxWidth: 420, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(minWidth: 360, minHeight: 320)
    }

    private var inputGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Integer")
                .font(.subheadline.weight(.medium))
                .accessibilityHidden(true)
            TextField("Integer", text: fieldValue, prompt: Text("e.g. 160"))
                .textFieldStyle(.roundedBorder)
                .font(.body.monospacedDigit())
                .accessibilityLabel(Text("Integer"))
                .onSubmit(calculate)
            if !input.isEmpty && number == nil {
                Text("Enter an integer from −2147483648 to 2147483647.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("No periods or commas.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var action: some View {
        Button(action: calculate) {
            Text("Calculate")
                .frame(minWidth: 60, minHeight: 32)
        }
        .controlSize(.large)
        .disabled(number == nil)
    }

    @ViewBuilder private var primaryAction: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !reduceTransparency, contrast != .increased {
            action.buttonStyle(.glassProminent)
        } else {
            action.buttonStyle(.borderedProminent)
        }
        #else
        action.buttonStyle(.borderedProminent)
        #endif
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Score").font(.subheadline.weight(.medium))
            Group {
                if let score {
                    Text(verbatim: String(score))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                } else {
                    Text("No result yet")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.title.weight(.semibold))
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused($scoreHasAccessibilityFocus)
    }

    private func calculate() {
        guard let number else { return }
        score = evaluate(number)
        scoreHasAccessibilityFocus = true
    }
}
