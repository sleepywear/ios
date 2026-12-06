import SwiftUI

@main
struct SleepywearApp: App {
    @State private var store = RingStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Theme.text1)
        }
    }
}

struct RootView: View {
    @Environment(RingStore.self) private var store

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            // A freshly minted key keeps onboarding up until it has been backed up.
            if let key = store.unconfirmedKey {
                KeyBackupView(keyHex: key)
            } else if store.isPaired {
                HomeView()
            } else {
                WelcomeView()
            }
        }
        .animation(.smooth(duration: 0.3), value: store.isPaired)
        .animation(.smooth(duration: 0.3), value: store.unconfirmedKey)
    }
}
