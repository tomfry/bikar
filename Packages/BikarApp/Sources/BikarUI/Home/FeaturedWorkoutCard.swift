import SwiftUI
import BikarCore
import BikarApp

/// The workout bikar.app features, at the top of For you: what it is, and a button that adds it to My workouts.
/// Once it's yours, it's a workout card like any other. With no featured workout (or no status file), nothing shows.
struct FeaturedWorkoutCard: View {
    @Environment(AppModel.self) private var app
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        if let featured = app.featuredWorkout {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Featured", comment: "Workouts page: the heading over the workout bikar.app features. Short."),
                              trailing: tr("FROM BIKAR.APP", comment: "Workouts page: beside the Featured heading. Keep bikar.app as it is. Short."))
                if let w = app.workouts.has(featured) {
                    NavigationLink(value: w) {
                        WorkoutCardBody(workout: w, selected: app.solo.chosenWorkout.id == w.id, last: app.lastResult(for: w.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("featuredWorkout")
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(featured.title).font(Theme.mono(15, .black)).foregroundStyle(.white)
                        if !featured.about.isEmpty {
                            Text(featured.about).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        }
                        Button { get(featured) } label: {
                            Label(busy ? "Adding…" : "Add to My workouts", systemImage: busy ? "arrow.down.circle" : "plus.circle.fill")
                                .font(Theme.mono(13, .bold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .buttonStyle(PressScale())
                        .foregroundStyle(.black)
                        .background(Capsule().fill(Theme.cyan))
                        .disabled(busy)
                        .accessibilityIdentifier("addFeaturedWorkout")
                        if let problem {
                            Text(problem).font(Theme.body(11, .medium)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
                }
            }
        }
    }

    private func get(_ featured: AppStatus.FeaturedWorkout) {
        busy = true
        problem = nil
        Task {
            do {
                try await app.workouts.add(featured)
            } catch {
                problem = (error as? LocalizedError)?.errorDescription
                    ?? tr("Couldn't download it: \(error.localizedDescription)", comment: "Workouts page: the featured workout didn't download. %@ is the system's reason.")
            }
            busy = false
        }
    }
}
