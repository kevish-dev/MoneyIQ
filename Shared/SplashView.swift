import SwiftUI

struct SplashView: View {
    @State private var logoAppeared = false

    var body: some View {
        ZStack {
            GlassBackdrop()

            VStack(spacing: 18) {
                MLogoView(size: 150)
                    .scaleEffect(logoAppeared ? 1 : 0.8)
                    .opacity(logoAppeared ? 1 : 0)

                Text("MoneyIQ")
                    .font(.largeTitle.weight(.semibold))
                .opacity(logoAppeared ? 1 : 0)
                .offset(y: logoAppeared ? 0 : 8)
            }
        }
        .onAppear {
            withAnimation(.spring(duration: 0.7, bounce: 0.3)) {
                logoAppeared = true
            }
        }
    }
}

#Preview {
    SplashView()
}
