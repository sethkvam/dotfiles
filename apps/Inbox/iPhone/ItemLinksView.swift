import SwiftUI
struct ItemLinksView: View {
    let urls: [String]
    var body: some View {
        if !urls.isEmpty {
            Section("Links") {
                // The contract permits duplicate URLs. These stateless rows use
                // their positions to keep each occurrence distinct.
                ForEach(urls.indices, id: \.self) { index in
                    let value = urls[index]
                    if let url = URL(string: value), ["http", "https"].contains(url.scheme ?? "") {
                        Link(value, destination: url)
                    }
                }
            }
        }
    }
}
