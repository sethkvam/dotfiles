import SwiftUI
struct ItemLinksView: View {
    let urls: [String]
    var title = ""
    var notes = ""
    var body: some View {
        if !urls.isEmpty {
            Section("Links") {
                // The contract permits duplicate URLs. These stateless rows use
                // their positions to keep each occurrence distinct.
                ForEach(urls.indices, id: \.self) { index in
                    let value = urls[index]
                    if let url = URL(string: value), ["http", "https"].contains(url.scheme ?? "") {
                        VStack(alignment: .leading, spacing: 6) {
                            if !title.isEmpty { Text(title).font(.headline) }
                            Text(url.host() ?? value).font(.subheadline).foregroundStyle(.secondary)
                            if !notes.isEmpty { Text(String(notes.prefix(180))).font(.subheadline).lineLimit(3) }
                            Link(value, destination: url).font(.caption)
                        }.padding(.vertical, 4)
                    }
                }
            }
        }
    }
}
