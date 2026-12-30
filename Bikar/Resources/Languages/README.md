# Bikar's languages

Bikar's screens come in 30 languages. Each language is its own plain-text file, so anyone who speaks one can open
it, make it better and send the change as a pull request. You don't need Xcode, a Mac or any code.

```
Bikar/Resources/Languages/
  en.lproj/Localizable.strings        English: the source every other language follows
  en.lproj/Localizable.stringsdict    English words that change with a count (1 ride, 2 rides)
  en.lproj/InfoPlist.strings          what iOS shows when Bikar asks for Bluetooth, Photos, the local network and Health
  ja.lproj/Localizable.strings        Japanese
  ja.lproj/Localizable.stringsdict
  ja.lproj/InfoPlist.strings
  …                                   one folder for each of the 30 languages
```

| Folder | Language | Folder | Language | Folder | Language |
|---|---|---|---|---|---|
| `en` | English | `ru` | Русский (Russian) | `ko` | 한국어 (Korean) |
| `zh-Hans` | 中文（简体）(Chinese, Simplified) | `ur` | اردو (Urdu) | `it` | Italiano (Italian) |
| `zh-Hant` | 中文（繁體）(Chinese, Traditional) | `id` | Bahasa Indonesia (Indonesian) | `fa` | فارسی (Persian) |
| `hi` | हिन्दी (Hindi) | `de` | Deutsch (German) | `th` | ไทย (Thai) |
| `es` | Español (Spanish) | `ja` | 日本語 (Japanese) | `gu` | ગુજરાતી (Gujarati) |
| `fr` | Français (French) | `mr` | मराठी (Marathi) | `pl` | Polski (Polish) |
| `ar` | العربية (Arabic) | `te` | తెలుగు (Telugu) | `uk` | Українська (Ukrainian) |
| `bn` | বাংলা (Bengali) | `tr` | Türkçe (Turkish) | `nl` | Nederlands (Dutch) |
| `pt-BR` | Português (Brasil) | `ta` | தமிழ் (Tamil) | `ms` | Bahasa Melayu (Malay) |
| | | `vi` | Tiếng Việt (Vietnamese) | `sw` | Kiswahili (Swahili) |
| | | | | `fil` | Filipino |

## Improve a translation

The translations other than English were machine-translated to begin with. If you speak one of these languages,
you can make it read the way a rider would say it.

1. Open your language's `Localizable.strings` (in `<code>.lproj`) in any text editor. Each entry looks like this:

   ```
   /* Home screen: the button that starts a race against your friends. Under 30 characters. */
   "Private race with friends" = "Course privée entre amis";
   ```

   The comment says where the words show and how much room they have. Left of `=` is the English: **never change
   it**, it's how Bikar finds the line. Right of `=` is your language: change that.
2. Keep every placeholder. `%@` is a word or a number Bikar fills in (the comment says which), `%lld` is a whole
   number. If your language needs them in another order, number them: `"%1$@ passed %2$@"` can become
   `"%2$@ ... %1$@"`. Keep `\n` (a new line) and `\"` (a quotation mark) as they are, and any space the English
   starts or ends with (`"%@ · %@ kg · "`): it joins the line to the words Bikar puts beside it.
3. Keep the `"` round both sides and the `;` at the end of each line.
4. Words that change with a count are in `Localizable.stringsdict`: each one has a form for each plural category
   your language uses (`zero`, `one`, `two`, `few`, `many`, `other`). Add or remove forms to suit your language;
   `other` must always be there.
5. Check it, if you can: `python3 Tools/languages/check.py` lists anything missing or broken. The same check runs in
   Bikar's tests, so a pull request with a mistake in it says so.
6. Open a pull request with your changes. Say which language it is, and that you speak it.

Short is good: a button has room for a few words, and the ride screen for fewer. Where the English is in capitals
(`THRESHOLD`), the screen shows a label: use your language's usual way of writing a short label.

A line that's still the same as the English is shown as English, and the check lists it as a warning, not an
error. Names stay as they are: Bikar, Strava, Spotify, Garmin, Kokoro, the riders' and maps' names.

To see your language in the app, choose it in **Settings › Language**. It switches at once.

## For developers: writing text riders read

**The key is the English text.** There are no ids like `home.title`.

**In SwiftUI's own views, write literals as usual.** `Text`, `Button`, `Label`, `Toggle`, `TextField`, `Section`,
`LabeledContent`, `.navigationTitle`, `.accessibilityLabel` and `.alert` look a literal up in the rider's language by
themselves:

```swift
Text("Upload to Apple Health", comment: "Ride results: the row that saves the ride to Health. Under 30 characters.")
Button("Connect") { … }
.navigationTitle("Fitness")
Text("\(rides) rides this week", comment: "Fitness page: %lld is the number of rides.")
```

**Anything else a rider reads goes through `tr`** (BikarCore, so it works in the app and in BikarCore alike): a String
made in a model or a view's helper, an enum's `title`, an alert's message, an error, a toast, and every String you pass
to one of Bikar's own views (`SettingsGroup`, `LinkRow`, `ToggleRow`, `ValueRow`, `ChoiceRow`, `SliderRow`,
`SectionHeader`, `Chip`, `ServiceButton`, `bikarDialog`, `CloseX(label:)`…, which take Strings). `Text(someString)` shows
a String as it is, so the String must come from `tr`:

```swift
var title: String { tr("Ramp test", comment: "Fitness: where your FTP came from. Under 20 characters.") }
message = tr("Couldn't reach intervals.icu. Check your connection and try again.", comment: "intervals.icu settings: the error after a failed upload.")
SettingsGroup(tr("Apple Health"), glow: Theme.lime, footer: tr("Rides go to Health as cycling workouts.")) { … }
```

`tr` is looked up when it's called, in the language the rider has chosen, and a view that calls it draws again when
they choose another. Don't keep its result somewhere long-lived (a `let` on a model) when you can call it where the text
is shown. Not `String(localized:)` or `NSLocalizedString`: they follow the device's language, not the rider's choice.

- **Comments.** Give every new string a `comment:` saying where it shows, what each placeholder is, and how long it
  may be. `Tools/languages/sync.py` copies it into the language files for translators.
- **Interpolation.** Interpolate Strings and whole numbers (`Int`) only: `"\(name) passed you"` is the key
  `%@ passed you`, `"Lap \(n)"` is `Lap %lld`. Never interpolate a `Double`, `Float` or `CGFloat` (it becomes
  `%lf` and shows six decimals): format it first with `Format.*` (which writes numbers in the rider's locale) and
  interpolate the String: `tr("\(Format.distance(m, units)) \(Format.distanceUnit(units)) to go")`. Put a whole
  sentence in one string with placeholders rather than gluing pieces together, so a translator can reorder it.
- **Counts.** For words that change with a count, write the sentence once with the `Int` (`Text("\(n) rides")`, not
  `n == 1 ? "1 ride" : "\(n) rides"`) and add the English singular and plural to `en.lproj/Localizable.stringsdict`;
  sync copies it to the other languages.
- **Never localise** anything that feeds an ID, a hash, a signature, a saved file's keys, the wire, a FIT/TCX file or a
  log: race IDs, calendar race names that go into IDs, map IDs, protocol messages, quick messages between riders (they
  travel as codes and are put into words on the phone that shows them). Those stay plain `String`s.
- **Text from data.** The jerseys' names (`jerseys.json`), and the names, summaries and step labels of the workouts and
  the training plans that come with the app (their JSON) are in the language files too: `sync.py` reads them from the
  data, and the app shows them with `trData(name)` (`Workout.title`, `WorkoutStep.title`). A new field the app shows
  from those files needs a line in `sync.py`'s `data_keys`. Everything else in data files (maps' names and blurbs, the
  workouts' coach calls, the bots' lines and bios) stays in the language it's written in, for now.
- **Don't edit the language files by hand for new strings.** Write the code, then run `Tools/languages/sync.sh`: it
  builds Bikar with the compiler's string extraction, writes every key with its comment into `en.lproj`, adds new
  keys to the other 29 languages (in English until someone translates them) and drops keys no code uses.
- **Layout.** Leave room: German and Tamil run long. Give one-line labels `.lineLimit(1).minimumScaleFactor(0.7)`,
  and let longer text wrap (`.fixedSize(horizontal: false, vertical: true)`). Use `leading`/`trailing`, never
  `left`/`right`, so Arabic, Urdu and Persian mirror properly.

Launch with `-bikar-language <code>` (`-bikar-language ja`) to start in a language, for tests and screenshots. UI
tests launch with `-bikar-language en`, since they find buttons by their English words.
