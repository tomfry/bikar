import SwiftUI
import BikarCore
import BikarApp

/// The credits the data's licences ask for, in one place for the maps and this page.
/// Settings > Credits: Bikar's licence, and everyone whose work it's built on. The same as NOTICE and
/// MAP-DATA-LICENSE.md in the repository; keep the three together.
struct CreditsView: View {
    struct Credit: Identifiable {
        let name: String
        let detail: String
        var licence: String
        var link: String?
        var id: String { name }
    }

    // Computed, so they're in the rider's language as it is now. The licences' names and the attribution statements the
    // licences ask for (Contains public sector information…, Produced using Copernicus data…) stay in English, and so do
    // details that are only names (Box Hill, Jezero).
    static var bikar: Credit {
        Credit(
            name: "Bikar",
            detail: tr("Free and open source. The Velora island and its maps, the 3D models and textures (but those credited below), the soundtrack and the workouts are made by the Bikar authors."),
            licence: "Apache License 2.0",
            link: "https://www.apache.org/licenses/LICENSE-2.0")
    }

    static var mapData: [Credit] {
        [
            Credit(name: "OpenStreetMap",
                   detail: tr("Map data \(MapCredits.openStreetMap): the streets, buildings, bridges, parks, water and trees of the London and Richmond Park maps.",
                              comment: "Credits: %@ is the credit OpenStreetMap's licence asks for (© OpenStreetMap contributors): keep it as it is.")
                       + " Box Hill, Cheddar Gorge.",
                   licence: "Open Database License (ODbL) 1.0",
                   link: "https://www.openstreetmap.org/copyright"),
            Credit(name: "Environment Agency LIDAR",
                   detail: tr("Ground heights and tree canopy for London and Richmond Park.")
                       + " Box Hill, Cheddar Gorge. Contains public sector information licensed under the Open Government Licence v3.0. © Environment Agency copyright and/or database right.",
                   licence: "Open Government Licence v3.0",
                   link: "https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/"),
            Credit(name: "Greater London Authority",
                   detail: tr("London's street and park trees.")
                       + " Contains public sector information licensed under the Open Government Licence v3.0.",
                   licence: "Open Government Licence v3.0",
                   link: "https://data.london.gov.uk"),
            Credit(name: "EU-DEM",
                   detail: tr("Heights for the London map.")
                       + " Produced using Copernicus data and information funded by the European Union.",
                   licence: "Copernicus data policy",
                   link: "https://land.copernicus.eu"),
            Credit(name: "Terrain Tiles",
                   detail: "Cheddar Gorge.",
                   licence: "Tilezen Joerd attributions",
                   link: "https://github.com/tilezen/joerd/blob/master/docs/attribution.md"),
            Credit(name: "Mars 2020 CTX DEM Mosaic",
                   detail: "Jezero. USGS Astrogeology Science Center, NASA/JPL/MSSS.",
                   licence: "Public domain"),
        ]
    }

    /// The models adapted from others' (Tools/models/adapted.json: the animals, the pickups, the tractor, the boats, the
    /// balloons and airship, the beach huts, the country church, the windmill, the motel and the wind turbine): the credit
    /// CC BY asks for, and the CC0 ones' makers too. Keep in step with NOTICE.
    static var models: [Credit] {
        [
            Credit(name: "Cow frame test, by Nyilonelycompany",
                   detail: tr("The cows, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/cow-frame-test-c5782e43dcf442718a25b49bed00f582"),
            Credit(name: "Sheep, by kenchoo",
                   detail: tr("The sheep, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/sheep-08b05ae799d947f1a68c49b2d661eb53"),
            Credit(name: "border collie, by vicente betoret ferrero",
                   detail: tr("The dogs, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/border-collie-f5b9cb8ae12b46898afbc0d0e8cc8051"),
            Credit(name: "Marmot rig, by quentin.cdt",
                   detail: tr("The marmots, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/marmot-rig-bf70e9fdea114943b0dc5cff336bf3e0"),
            Credit(name: "Walia Ibex (mountain goat), by yared",
                   detail: tr("The ibex, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/walia-ibex-mountain-goat-fceb1ae54dfd45009feec0ea970295ea"),
            Credit(name: "Seagull, by Dayvable",
                   detail: tr("The gulls, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/seagull-dc42ffc81c86480e9e7f7752fa134174"),
            Credit(name: "Heron, by Poly by Google",
                   detail: tr("The herons, adapted for Bikar."),
                   licence: "CC BY 3.0",
                   link: "https://poly.pizza/m/74guNhJR5Ij"),
            Credit(name: "Old Deer Male, by Čestmír Dammer",
                   detail: tr("The deer, adapted for Bikar."),
                   licence: "CC0",
                   link: "https://opengameart.org/content/old-deer-male"),
            Credit(name: "Chicken (animated), by Čestmír Dammer",
                   detail: tr("The hens, adapted for Bikar."),
                   licence: "CC0",
                   link: "https://opengameart.org/content/chicken-animated"),
            Credit(name: "Horse basemesh, by Sid Ahearne",
                   detail: tr("The horses, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/horse-basemesh-0ef074acfc834c769a6ec37d6a4be1b9"),
            Credit(name: "Donkey, by Quaternius",
                   detail: tr("The donkeys, adapted for Bikar."),
                   licence: "CC0",
                   link: "https://poly.pizza/m/qmX6nhnvp7"),
            Credit(name: "Goat, by GerardoA400",
                   detail: tr("The goats, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/goat-5d7431517b634f4e9e8c0f3729cd9c59"),
            Credit(name: "Domestic Pig - male, by Noa Seller",
                   detail: tr("The pigs, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/domestic-pig-male-3abdf13ff0c341078526d4a4a79560f5"),
            Credit(name: "Piglet, by grs",
                   detail: tr("The piglets, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/piglet-8343f141936f4c799ed980a3c7c3ae27"),
            Credit(name: "Boar, by Polynudj",
                   detail: tr("The wild boar, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/boar-fdd9a3b960994ee3938f3ae45c2bcb37"),
            Credit(name: "Fox, by Quaternius",
                   detail: tr("The foxes, adapted for Bikar."),
                   licence: "CC0",
                   link: "https://poly.pizza/m/Bc97C66HKi"),
            Credit(name: "Jackrabbit, by Poly by Google",
                   detail: tr("The hares, adapted for Bikar."),
                   licence: "CC BY 3.0",
                   link: "https://poly.pizza/m/biNOm96olTH"),
            Credit(name: "Mallard Duck - Male, by Yvonne DeBandi",
                   detail: tr("The ducks, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/mallard-duck-male-8e460c98b5364c55b5ac4260ece97114"),
            Credit(name: "Swan, by merlincodes",
                   detail: tr("The swans, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/swan-56291f4202ba4d6f8755e71109107651"),
            Credit(name: "Stork-lowpoly, by Thirrum",
                   detail: tr("The storks, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/stork-lowpoly-e449b573c2be4a498f063d22de3248d7"),
            Credit(name: "Flamingosf, by kenchoo, rebuilt from American_flamingo_obj by SAVIA_Colombia",
                   detail: tr("The flamingos, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/flamingosf-1e3177972173413c9533f59395bd4910"),
            Credit(name: "Conquer '89 Pickup, by Daniel Zhabotinsky",
                   detail: tr("The pickup trucks, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/conquer-89-pickup-low-poly-model-6c48c94be8974dc7a5932f697c0ba68f"),
            Credit(name: "Rusty Old Truck (Free Raw Scan), by Renafox",
                   detail: tr("The rusty truck, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/rusty-old-truck-free-raw-scan-b811ddeee5db4508b3815c64a9d6ab7e"),
            Credit(name: "Tractor, by le0tard",
                   detail: tr("The tractors, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/tractor-278fc1e0516c401eba358d3aa2e55635"),
            Credit(name: "Large Beach Hut 1, by rhcreations",
                   detail: tr("The beach huts, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/large-beach-hut-1-fde51449d03840528d31d060597c53e5"),
            Credit(name: "St. Guevroc Chapel, by Loïc Norgeot",
                   detail: tr("The country church, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/st-guevroc-chapel-bb4098bdeec84cfbaf0476540662dd37"),
            Credit(name: "Windmill, by Yury Misiyuk",
                   detail: tr("The windmills, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/windmill-0730705327e045bd8cb98a888bd0f954"),
            Credit(name: "Fishing Ship game-ready asset, by Dominik Biały",
                   detail: tr("The fishing boats, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/fishing-ship-game-ready-asset-f791868a8b5f4996a49a3c8cd99336f6"),
            Credit(name: "Old Boat, by donnichols",
                   detail: tr("The rowing boats, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/old-boat-a9ce4ca0cac14f448c72bb94ad193437"),
            Credit(name: "Tartane, by fan3d",
                   detail: tr("The sailing boats, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/tartane-170e890a4f4542dead948b6218ec65ff"),
            Credit(name: "Paddle Steamer Searadia, by martyn169",
                   detail: tr("The ferry, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/paddle-steamer-searadia-52b4108f27cf4b7aa211295b8bdd2189"),
            Credit(name: "UNDERPOLY: Free Hot-Air Balloons, by UNDERPOLY Project",
                   detail: tr("The hot-air balloons, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/underpoly-free-hot-air-balloons-e57c211493db4b4fba6474e608a6e696"),
            Credit(name: "UNDERPOLY: Free Generic Airship, by UNDERPOLY Project",
                   detail: tr("The airship, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/underpoly-free-generic-airship-4e02f913150b4dbb8aefa40742f4fc33"),
            Credit(name: "Roadside Motel, by novusod",
                   detail: tr("The motel, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/roadside-motel-f52cfdfa6711424289ecc9df463acede"),
            Credit(name: "Game Ready Wind Turbine (Animated), by ThomasRedfern12",
                   detail: tr("The wind turbines, adapted for Bikar."),
                   licence: "CC BY 4.0",
                   link: "https://sketchfab.com/3d-models/game-ready-wind-turbine-animated-72cf2bacbe3e4bb9901280be9ce96514"),
        ]
    }

    /// The photographed surfaces in Base/textures (their CREDITS.md has each source and author).
    static var textures: [Credit] {
        [
            Credit(name: "ambientCG and Poly Haven",
                   detail: tr("Photographs of timber, stone, brick, bark and other surfaces that some of Bikar's own models are drawn with.",
                              comment: "Credits: the textures from ambientCG and Poly Haven."),
                   licence: "CC0 1.0",
                   link: "https://creativecommons.org/publicdomain/zero/1.0/"),
        ]
    }

    static var software: [Credit] {
        [
            Credit(name: "Kokoro",
                   detail: tr("The riders' voices: the Kokoro-82M speech model, downloaded when you turn voices on."),
                   licence: "Apache License 2.0",
                   link: "https://huggingface.co/hexgrad/Kokoro-82M"),
            Credit(name: "FluidAudio",
                   detail: tr("Runs the voices on the device, with Apple's Neural Engine."),
                   licence: "Apache License 2.0",
                   link: "https://github.com/FluidInference/FluidAudio"),
            Credit(name: "Incyclist",
                   detail: "Wahoo, ANT+ FE-C. Copyright (c) 2021 Incyclist.",
                   licence: "MIT License",
                   link: "https://github.com/incyclist/devices/blob/master/LICENSE"),
        ]
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsGroup("Bikar", glow: Theme.cyan, footer: tr("Version \(version)", comment: "Credits: the app's version, %@ is like 0.9.2 (6).")) {
                    CreditRow(credit: Self.bikar)
                }
                SettingsGroup(tr("Map data"), glow: Theme.lime,
                              footer: tr("Map files made from OpenStreetMap stay under the ODbL, with the credit. Images and rides made with the maps only need the credit.")) {
                    ForEach(Self.mapData) { CreditRow(credit: $0) }
                }
                SettingsGroup(tr("3D models"), glow: Theme.cyan,
                              footer: tr("Adapted from models their makers share openly: posed, coloured, scaled and simplified for Bikar.")) {
                    ForEach(Self.models) { CreditRow(credit: $0) }
                }
                SettingsGroup(tr("Textures", comment: "Credits: a group's heading, the photographed surfaces some models are drawn with."), glow: Theme.cyan) {
                    ForEach(Self.textures) { CreditRow(credit: $0) }
                }
                SettingsGroup(tr("Voices"), glow: Theme.violet) {
                    ForEach(Self.software) { CreditRow(credit: $0) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(Theme.bg.ignoresSafeArea())
        .neonTitle(tr("Credits"))
        .accessibilityIdentifier("creditsPage")
    }
}

private struct CreditRow: View {
    let credit: CreditsView.Credit

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(credit.name).font(Theme.body(15)).foregroundStyle(.white)
            Text(credit.detail).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            if let link = credit.link, let url = URL(string: link) {
                Link(destination: url) {
                    Text(credit.licence.uppercased()).font(Theme.mono(10, .heavy)).foregroundStyle(Theme.cyan)
                }
            } else {
                Text(credit.licence.uppercased()).font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("credit-\(credit.name)")
    }
}
