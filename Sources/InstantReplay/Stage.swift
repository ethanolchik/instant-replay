import ReplayCore
import SwiftUI

/// Shows the recorded page as a browser window, lit by a soft glow of its own colours.
struct Stage<Page: View>: View {
    let address: String?
    @ViewBuilder let page: Page

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "globe").foregroundStyle(.tertiary)
                Text(address ?? " ").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .font(.caption)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(.quaternary.opacity(0.6), in: .capsule)
            .padding(.vertical, 7).padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
            .background(.background.secondary)
            Divider()
            page.aspectRatio(contentMode: .fit)
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12), lineWidth: 1) }
        .fixedSize(horizontal: false, vertical: true)
        .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            page.aspectRatio(contentMode: .fill)
                .blur(radius: 80, opaque: true).saturation(2).opacity(0.14)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .clipped()
    }
}

/// "http://localhost:3000/cart" reads better as "localhost:3000/cart".
func displayAddress(_ url: String?) -> String? {
    guard let url, let range = url.range(of: "://") else { return url }
    let address = String(url[range.upperBound...])
    return address.hasSuffix("/") ? String(address.dropLast()) : address
}
