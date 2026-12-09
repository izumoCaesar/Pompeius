import SwiftUI

struct ContentView: View {
    @State private var store = GameStore()

    var body: some View {
        Group {
            switch store.screen {
            case .preparation:
                PreparationView(store: store)
            case .battle:
                BattleView(store: store)
            case .review:
                PostBattleReviewView(store: store)
            }
        }
        .preferredColorScheme(.dark)
    }
}

@main
struct PompeiusApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
