import SwiftUI
struct ItemRow: View {
    let title: String
    let workflow: String
    let state: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text("\(workflow.capitalized) · \(state.capitalized)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
