import SwiftUI

@ViewBuilder
func liquidGlassCluster<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    content()
}

extension View {
    func liquidGlassSurface(cornerRadius: CGFloat = 8) -> some View {
        themedSurface(cornerRadius: cornerRadius)
    }
}

struct MinimalDivider: View {
    var width: CGFloat = 80

    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(0.14))
            .frame(width: width, height: 0.5)
            .frame(maxWidth: .infinity)
    }
}
