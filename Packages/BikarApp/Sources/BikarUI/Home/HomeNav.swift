import SwiftUI
import BikarCore
import BikarApp

/// The pages one tap from the home screen, each with its name under its picture: your bike and sensors (its dot says
/// whether a trainer's connected), your kit, your fitness, your rides and the settings. The same row in every layout.
struct HomeNav: View {
    @Environment(AppModel.self) private var app
    /// Share out a phone's width, or keep to its own beside the wordmark.
    var fill = false
    let open: (HomeView.Sheet) -> Void

    var body: some View {
        HStack(spacing: 0) {
            item("bicycle", tr("Bike"), "homeBike", .devices)
                .overlay(alignment: .top) {
                    Circle().fill(BikeStatusCard.light(app.hub)).frame(width: 7, height: 7).offset(x: 17, y: 7).allowsHitTesting(false)
                }
                .accessibilityValue(app.hub.isConnected ? tr("Connected", comment: "Home screen, the bike's card: the trainer is connected.")
                                    : tr("Not connected · tap to pair", comment: "Home screen, the bike's card: no trainer. Short."))
            item("tshirt.fill", tr("Kit"), "homeKit", .kit)
            item("chart.line.uptrend.xyaxis", tr("Fitness", comment: "Home: the button that opens the Fitness page."), "fitnessButton", .fitness)
            item("clock.arrow.circlepath", tr("History"), "homeHistory", .history)
            item("gearshape.fill", tr("Settings"), "homeSettings", .settings)
        }
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.violet.opacity(0.5)))
    }

    private func item(_ symbol: String, _ title: String, _ id: String, _ page: HomeView.Sheet) -> some View {
        Button { open(page) } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: .bold)).frame(height: 20)
                Text(title).font(Theme.body(10, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
            .frame(minWidth: 0, idealWidth: 58 * Theme.textScale, maxWidth: fill ? .infinity : 58 * Theme.textScale, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}
