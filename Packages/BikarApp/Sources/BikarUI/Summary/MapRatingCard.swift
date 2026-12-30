import SwiftUI
import BikarCore
import BikarApp

/// "Rate this map", on the results of a ride long enough to rate the map it was on (an added map: 5 km or more,
/// a whole lap included; `MapRatings.rideEnded`). One tap gives the stars: they're signed with the rider's key and go
/// to other riders now, or the next time the rider rides with others.
struct MapRatingCard: View {
    @Environment(AppModel.self) private var app
    let offer: MapRatings.Offer
    @State private var giving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Rate this map", comment: "Ride results: the heading of the card that asks for 1 to 5 stars for the map just ridden. Under 24 characters."))
            Text(offer.mapName).font(Theme.display(22)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            if let given = offer.given {
                StarPicker(chosen: given) { _ in }
                Text(thanks).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("You rode far enough to rate it. How was it?",
                     comment: "Ride results, rate-this-map card: above the five stars, after 5 km or more on a map, a lap included.")
                    .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                StarPicker(chosen: nil) { n in
                    guard !giving else { return }
                    giving = true
                    Task {
                        await app.rateMap(n)
                        giving = false
                    }
                }
                .opacity(giving ? 0.5 : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(Theme.yellow)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map-rating-card")
    }

    private var thanks: String {
        if offer.demo {
            return tr("Demo-bike rides don't rate maps: this is how it looks after a ride on your trainer.",
                      comment: "Ride results, rate-this-map card, after choosing stars on a demo-bike ride (tests and screenshots).")
        }
        return app.net.isRunning
            ? tr("Thanks! Your stars are on their way to other riders.", comment: "Ride results, rate-this-map card, after choosing stars while riding with others is on.")
            : tr("Thanks! Your stars go to other riders the next time you ride with others.",
                 comment: "Ride results, rate-this-map card, after choosing stars with the network off: they're sent when it's next on.")
    }
}

extension AppModel {
    /// The rider gives the map on the ride's results its stars: their rider key is made first if they have none (a
    /// second's work, once), then the rating is signed and kept, and goes out now (and into the ledger's outbox) if the
    /// node's running, else when it next runs (`MapRatings.sendUnsent`).
    func rateMap(_ stars: Int) async {
        guard let offer = mapRatings.offer, offer.given == nil else { return }
        if !offer.demo {
            await net.ensureIdentity()
            // Another screen may be making the key already: wait for it (a few seconds at most).
            var waited = 0
            while net.identity == nil, waited < 100 {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
            }
        }
        mapRatings.rate(stars, identity: net.identity) { [net] in net.publishRating($0) }
    }
}
