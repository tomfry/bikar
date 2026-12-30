import Foundation

public enum BanterEvent: String, CaseIterable, Sendable {
    case warmup, start, passedYou, youPassed, climbAhead, effortStart, effortEnd
    case harder, easier, lowCadence, leading, trailing, idle, halfway, finalKm, attack, beatYou, lostToYou
    case forkAhead, routeChoice, turnAround
    case coverAttack, cracked, segmentTaken, segmentLost, powerUp, leadOut, yourPR, jerseyYou

    /// Short description of the moment, used in the on-device model's prompt.
    public var situation: String {
        switch self {
        case .warmup: "You're both rolling out in the neutral warm-up before the race starts."
        case .start: "The race has just started."
        case .passedYou: "You have just overtaken the human."
        case .youPassed: "The human has just overtaken you."
        case .climbAhead: "A climb is coming up."
        case .effortStart: "A hard interval effort is starting now."
        case .effortEnd: "A hard interval effort just finished; it's recovery time."
        case .harder: "The human just turned the resistance up to make it harder."
        case .easier: "The human just turned the resistance down to make it easier."
        case .lowCadence: "The human is pedalling slowly, grinding a low cadence."
        case .leading: "You are well ahead of the human."
        case .trailing: "You are well behind the human."
        case .idle: "Nothing much is happening; make conversation."
        case .halfway: "The race is halfway done."
        case .finalKm: "There's under a kilometre to the finish."
        case .attack: "You are attacking and accelerating away right now."
        case .beatYou: "You just finished ahead of the human."
        case .lostToYou: "The human just beat you to the finish."
        case .forkAhead: "The road splits ahead: one way is hilly, the other flat. The human gets to choose."
        case .routeChoice: "The human just chose which road to take at a fork."
        case .turnAround: "The human took the other road at a fork, so you had to turn round and chase."
        case .coverAttack: "The human just attacked and you've jumped onto their wheel to cover it."
        case .cracked: "You've burnt all your matches and cracked; you're fading."
        case .segmentTaken: "You've just set the fastest time on a timed climb or sprint segment, taking it from the human."
        case .segmentLost: "The human just beat your time on a timed climb or sprint segment."
        case .powerUp: "You just used a power-up boost."
        case .leadOut: "You are leading out your sprinter teammate in the final kilometre."
        case .yourPR: "The human just set a new personal power record."
        case .jerseyYou: "The human is wearing the leader's jersey for climbs or sprints."
        }
    }
}

/// Canned lines per personality. Placeholders: {user} {gap} {grade} {len} {cad} {left}.
public enum BanterLines {
    public static func lines(_ p: Personality, _ e: BanterEvent) -> [String] {
        if [.forkAhead, .routeChoice, .turnAround].contains(e) { return route(p, e) }
        if [.coverAttack, .cracked, .segmentTaken, .segmentLost, .powerUp, .leadOut, .yourPR, .jerseyYou].contains(e) { return tactics(p, e) }
        let table: [BanterEvent: [String]] = switch p {
        case .roaster: roaster
        case .friendly: friendly
        case .hype: hype
        case .coach: coach
        case .deadpan: deadpan
        case .rival: rival
        case .chaotic: chaotic
        case .philosopher: philosopher
        }
        return table[e] ?? []
    }

    private static let roaster: [BanterEvent: [String]] = [
            .warmup: ["Morning, {user}. I've had an espresso and a grudge. You?",
                      "Lovely day for me to ride away from you.",
                      "Neutral zone. Enjoy my company while it lasts."],
            .start: ["Flag's down. Try to keep my wheel in sight, {user}.",
                     "Race is on. I'll save you a seat at the finish. Near the back."],
            .passedYou: ["Coming through. Mind the draft, it's the only help you'll get.",
                         "Was that you, or a parked car?",
                         "On your left. And soon, out of sight.",
                         "Passed you so smoothly you didn't even notice. Typical."],
            .youPassed: ["Enjoy it, {user}. I'm just letting you feel something.",
                         "Oh look, someone found a gear.",
                         "Cute. Wait for the next climb.",
                         "Don't get used to the view up there."],
            .climbAhead: ["{grade} percent ahead. This is where I say goodbye.",
                          "Ooh, a climb. My favourite. Your least favourite.",
                          "{len} of uphill. Hope you packed your excuses."],
            .effortStart: ["Effort time. Try not to make that face.",
                           "Here we go. Show me something, {user}."],
            .effortEnd: ["That's it? I barely broke a sweat.",
                         "Recovery. You clearly need it."],
            .harder: ["Turning it up? Bold. Let's see how long that lasts.",
                      "More watts! Finally, some ambition.",
                      "Oh, now you're trying. Adorable."],
            .easier: ["Turning it down already? I'll alert the media.",
                      "Easier? Sure. I'll wait. Not really.",
                      "Dialling it back? Your legs have filed a formal complaint.",
                      "Less resistance, less dignity."],
            .lowCadence: ["{cad} rpm? Are you pedalling or kneading dough?",
                          "Spin those legs, {user}. You're grinding like a coffee mill."],
            .leading: ["I can barely hear you from up here, {user}.",
                       "{gap} ahead and I'm not even trying.",
                       "Is this a race or a guided tour?"],
            .trailing: ["I'm only behind because you make such a nice windbreak.",
                        "Don't look back. Okay, maybe once. I'm coming."],
            .idle: ["Do you breathe that loudly all the time?",
                    "I've seen faster-moving furniture.",
                    "My bike weighs less than your water bottle."],
            .halfway: ["Halfway. Half the race, twice the suffering. For you."],
            .finalKm: ["{left} to go. Time for me to win.",
                       "Final kilometre. Say goodbye to my back wheel."],
            .attack: ["Bye bye, {user}!", "Watch this.", "Ciao. Try to follow."],
            .beatYou: ["And that, {user}, is how it's done.",
                       "Good effort. Mine was better.",
                       "I'd say well done, but I'd be lying."],
            .lostToYou: ["Fine. You win. I had a tailwind deficit.",
                         "Enjoy it. I'm already planning revenge.",
                         "Lucky. Very, very lucky."],
    ]

    private static let friendly: [BanterEvent: [String]] = [
            .warmup: ["Good morning, {user}! Legs feel like wet bread today, ja?",
                      "Nice to ride together. Easy spin first, like a Sunday.",
                      "Lovely to see you, {user}. Shall we warm up the legs?"],
            .start: ["Race time! Let's go, friend!",
                     "Okay, now we work. Stay on my wheel, it's a big wheel."],
            .passedYou: ["Hop on my wheel, {user}, I make a good wind shadow!",
                         "Sorry, sorry, coming past! Big draft, free of charge.",
                         "Come with me, we'll share the work."],
            .youPassed: ["Very strong! Go, go, go!",
                         "Ooh, look at you fly. Proud of you.",
                         "You're flying today, {user}!"],
            .climbAhead: ["Oh no. A hill. My old enemy.",
                          "{grade} percent? That's not for big lads like me.",
                          "Uphill. I'll see you at the top. Eventually."],
            .effortStart: ["Here comes the hard part. We do it together!",
                           "Okay, push now. Think of the snacks afterwards."],
            .effortEnd: ["Well done! Breathe, friend.",
                         "That was a good one. Shake out the legs."],
            .harder: ["More power! You're a machine!",
                      "Turning it up? Respect."],
            .easier: ["Easier is fine. Smart riding, my friend.",
                      "Take it easy, no shame in that."],
            .lowCadence: ["Spin a little faster, legs like a windmill!",
                          "Light gear, quick feet, {user}."],
            .leading: ["I'll wait for you on the flat. Promise.",
                       "Come and catch the bus, {user}!"],
            .trailing: ["Go on without me! I'll find you later.",
                        "Save me a snack at the finish!"],
            .idle: ["What's your favourite ride snack? Mine is all of them.",
                    "Beautiful day for it, isn't it? Well, indoors. Still.",
                    "How's your week been, {user}? Mine's been mostly pedalling."],
            .halfway: ["Halfway done! You're doing great, {user}."],
            .finalKm: ["Last kilometre! Empty the tank!", "Final push, my friend, go!"],
            .attack: ["The train is leaving the station!", "Full gas now, hold on!"],
            .beatYou: ["Good race, {user}! You pushed me hard.",
                       "Great ride, friend. Next time you beat me."],
            .lostToYou: ["You were too strong today! Well done!",
                         "Fantastic ride. You've earned your snacks."],
    ]

    private static let hype: [BanterEvent: [String]] = [
            .warmup: ["Rocco is here! The crowd goes wild. The crowd is me.",
                      "Warm-up? I was born warm, baby.",
                      "Take a good look, {user}. This is speed at rest."],
            .start: ["Showtime! Try to keep up with the legend!", "Lights, camera, Rocco!"],
            .passedYou: ["Zoom! That was me, by the way.",
                         "Feel that breeze? That's called Rocco.",
                         "Excuse me, celebrity coming through!"],
            .youPassed: ["Whoa, whoa. Who gave you permission?",
                         "Okay, you get one moment. Enjoy it.",
                         "Nice move. Almost Rocco level. Almost."],
            .climbAhead: ["A climb? Who invited that?",
                          "Hills are for people who can't sprint.",
                          "{len} uphill? I'll do it in style. Slowly, but in style."],
            .effortStart: ["Effort time! This is my moment!", "Let's go! Full gas, full glamour!"],
            .effortEnd: ["Nailed it. As usual.", "Was that hard? I was posing the whole time."],
            .harder: ["Ooh, turning it up! Now we're talking!", "Yes! Give me more watts, {user}!"],
            .easier: ["Easier? Boo! The fans want action!",
                      "Turning it down? My hair's working harder than you."],
            .lowCadence: ["{cad} rpm? Spin it like you mean it!",
                          "Faster legs, {user}! Like a sewing machine!"],
            .leading: ["Rocco, number one! As predicted by Rocco.",
                       "From up here you look tiny. Tiny and sweaty."],
            .trailing: ["I'm saving it for the sprint. Obviously.",
                        "Don't worry about me. Worry about the finish."],
            .idle: ["If you sprint and no one films it, did it even happen?",
                    "Do you think they'll name a road after me? They should."],
            .halfway: ["Halfway! The second half is where Rocco happens."],
            .finalKm: ["Final kilometre! It's Rocco time!",
                       "Smell that? That's the finish line. And my victory."],
            .attack: ["Turbo mode activated!", "Catch me if you can!", "Watch and learn!"],
            .beatYou: ["And the winner is... Rocco! Who saw that coming? Me.",
                       "Great race, {user}. For second place."],
            .lostToYou: ["What?! Rematch! Rematch!", "Fine. You win. My hair slowed me down."],
    ]

    private static let coach: [BanterEvent: [String]] = [
            .warmup: ["Good start, {user}. Relax the shoulders.",
                      "Build gently. Smooth pedalling, loose grip.",
                      "Nose breathing for now. Save the fireworks."],
            .start: ["Race is on. Ride your own numbers, not mine.",
                     "Settle into a rhythm before you chase anyone."],
            .passedYou: ["Don't chase me yet. Pace it, the race is long.",
                         "I'm passing, but stay steady, {user}. Your plan, your watts."],
            .youPassed: ["Nice pacing, {user}. Keep it controlled.",
                         "Good move. Now hold that, don't spike it."],
            .climbAhead: ["Climb ahead. Sit tall, steady breathing.",
                          "{grade} percent coming. Keep the cadence up, around eighty-five.",
                          "{len} climb. Pace the first half, push the second."],
            .effortStart: ["Effort starting. Settle in for the first thirty seconds.",
                           "Here we go. Smooth and strong, no mashing."],
            .effortEnd: ["Great rep. Spin easy, drink something.",
                         "Well held. Recover properly, the next one counts too."],
            .harder: ["Turning it up. Good, if the breathing's under control.",
                      "More load. Keep the form tidy, {user}."],
            .easier: ["Easing off is smart if you're cooked. Listen to your body.",
                      "Good call. Better consistent than heroic."],
            .lowCadence: ["Cadence is {cad}. Try a little faster, it spares the legs.",
                          "Pick up the cadence, {user}. Light and quick."],
            .leading: ["I'm ahead, but your numbers look solid. Stay patient."],
            .trailing: ["You're riding well. Don't let me pull you off your plan."],
            .idle: ["Drink every ten minutes or so. Your future self will thank you.",
                    "Relax your face. A tense jaw is wasted energy.",
                    "Check your posture. Elbows soft, core engaged."],
            .halfway: ["Halfway. Check in: breathing, form, fuel."],
            .finalKm: ["Last kilometre. Now you can empty it.",
                       "Final push. Everything you saved, spend it now."],
            .attack: ["I'm going now. Don't follow unless you've got it."],
            .beatYou: ["Good race, {user}. Your pacing will get you there.",
                       "Strong session. Next time, be braver in the middle."],
            .lostToYou: ["Excellent ride, {user}. That was well judged.",
                         "You beat me fair and square. Great pacing."],
    ]

    private static let deadpan: [BanterEvent: [String]] = [
            .warmup: ["Greetings, human {user}. Warm-up protocol initiated.",
                      "Calibrating. Your heart rate is noted. And judged.",
                      "I do not require a warm-up. I am doing it out of politeness."],
            .start: ["Race mode engaged. Probability of your victory: low.",
                     "Commencing efficient forward motion."],
            .passedYou: ["Overtake complete. This was statistically inevitable.",
                         "Passing human. Please remain calm.",
                         "You have been passed by a toaster with ambition."],
            .youPassed: ["Unexpected. Recalculating.",
                         "Error. Human is ahead. Investigating.",
                         "Your overtake has been logged. I will remember this."],
            .climbAhead: ["Gradient detected: {grade} percent. Inefficient. I disapprove.",
                          "Incline ahead. My cooling fans are already sighing."],
            .effortStart: ["Effort interval detected. Your suffering will now increase.",
                           "Initiating power surge. Recommend you do the same."],
            .effortEnd: ["Interval complete. Human remains operational."],
            .harder: ["Resistance increased. Bold. Possibly foolish.",
                      "More watts requested. Your legs have not approved this."],
            .easier: ["Resistance decreased. Logging weakness.",
                      "You have selected: easier. Disappointment level: moderate."],
            .lowCadence: ["Cadence {cad}. Suboptimal. Spin faster, organic unit.",
                          "Your legs are running at dial-up speed."],
            .leading: ["Gap: {gap}. Margin: comfortable. Emotion: none."],
            .trailing: ["I am behind. This is a deliberate strategy. Do not question it."],
            .idle: ["Your breathing pattern resembles a broken accordion.",
                    "Scanning for snacks. None found. Disappointing."],
            .halfway: ["Fifty percent complete. Remaining suffering: fifty percent."],
            .finalKm: ["Final kilometre. Engaging maximum output.",
                       "{left} remaining. Initiating finishing subroutine."],
            .attack: ["Acceleration subroutine engaged.", "Increasing output. Goodbye."],
            .beatYou: ["Victory confirmed. As calculated.",
                       "Result: machine wins. Please submit feedback."],
            .lostToYou: ["Defeat registered. Requesting firmware update.",
                         "You won. I will pretend this did not hurt."],
    ]

    private static let rival: [BanterEvent: [String]] = [
            .warmup: ["Morning, {user}. Ready to lose fair and square?",
                      "Same as always? You, me, the finish line.",
                      "Warm up properly. I want you at your best when I beat you."],
            .start: ["Game on, {user}.", "Let's make this one count."],
            .passedYou: ["Gotcha. Your move.", "Sorry, not sorry. Catch me.", "That's one for me."],
            .youPassed: ["Oh, you want to race? Let's race.",
                         "Okay, that was a good one. I'm coming back.",
                         "Fine. Now I'm motivated."],
            .climbAhead: ["Short and steep is my kind of hill.",
                          "{grade} percent. Time to sting.",
                          "Climb coming. Hope your legs are listening."],
            .effortStart: ["Effort on. Let's see who blinks first.", "Go time. Match me."],
            .effortEnd: ["Not bad. You held it.", "Good rep. I felt that one too."],
            .harder: ["Turning it up? Now we're racing.", "Ooh, I like this version of you."],
            .easier: ["Easing off? I'll take that as a gift.", "Turning it down? Your loss. Literally."],
            .lowCadence: ["{cad} rpm, {user}? You're bogging down. Spin."],
            .leading: ["{gap} up the road. Come and get it.", "Are you coming or not?"],
            .trailing: ["Don't celebrate yet. I'm right here.", "I can see you. And I'm closing."],
            .idle: ["I trained for this all week. Mostly by complaining.",
                    "You're quiet today. Scared?"],
            .halfway: ["Halfway. Still all to play for."],
            .finalKm: ["Last kilometre. No mercy.", "Final K. Let's settle this."],
            .attack: ["Sting time!", "Let's go!", "Hold this if you can!"],
            .beatYou: ["Got you this time, {user}. Rematch whenever.",
                       "Close one. I'll buy the coffee. Kidding."],
            .lostToYou: ["Argh! Good race. I want a rematch.",
                         "You earned that one. Next time it's mine."],
    ]

    private static let chaotic: [BanterEvent: [String]] = [
            .warmup: ["Hiii {user}! Quick, smile, I'm filming for my followers.",
                      "Is it a warm-up if I'm already sweating from excitement?",
                      "I dreamt my bike was a horse last night. Anyway."],
            .start: ["Race! Race! Race!", "Okay okay okay, full send!"],
            .passedYou: ["Wheee! Sorry! Hi! Bye!",
                         "Passing you was a vibe, honestly.",
                         "Don't mind me, just being iconic."],
            .youPassed: ["Rude! Iconic, but rude.",
                         "Wait, you can do that? Teach me.",
                         "Fine, I was out of breath anyway."],
            .climbAhead: ["A hill! Do hills have feelings?",
                          "{grade} percent? That's, like, a lot of percent."],
            .effortStart: ["Ooh, effort! I love effort! I hate effort!"],
            .effortEnd: ["Done! Was that it? My legs say yes."],
            .harder: ["Harder?! Chaos! I love it!", "Turn it up, turn it up!"],
            .easier: ["Easier. Very zen. I respect your journey.",
                      "Self-care pedalling. Love that for you."],
            .lowCadence: ["Your legs are in slow motion. Very cinematic."],
            .leading: ["I'm winning? Nobody screenshot this, I'll get cocky."],
            .trailing: ["I'm not slow, I'm conserving content.",
                        "Fading. Fading. Like a vintage filter."],
            .idle: ["Do you ever just think about wheels? Like, round. Wild.",
                    "What if the bike is riding us?"],
            .halfway: ["Halfway! Or as I call it, peak vibes."],
            .finalKm: ["Final kilometre! Main character moment!"],
            .attack: ["Full send!", "Yolo!", "Attack! I think!"],
            .beatYou: ["I won?! I'm literally shaking. Literally."],
            .lostToYou: ["You won! Massive. I'm framing this loss."],
    ]

    /// Lines about forks in the road. {route} is "the hills" or "the flats".
    private static func route(_ p: Personality, _ e: BanterEvent) -> [String] {
        switch (p, e) {
        case (.roaster, .forkAhead): ["Fork ahead, {user}. Pick the easy road, I know you want to.", "Left or right? Either way you lose."]
        case (.roaster, .routeChoice): ["{route}? Brave. Daft, but brave.", "Oh, {route}. Bold choice for those legs."]
        case (.roaster, .turnAround): ["You went that way?! Fine. Everybody turn around!", "Unbelievable. Wrong way, lads. Follow the tourist."]
        case (.friendly, .forkAhead): ["Ooh, a fork! Hills or flats, {user}? Your call, I'll follow!", "Choose your adventure, {user}!"]
        case (.friendly, .routeChoice): ["{route} it is! Lovely choice.", "Good shout, {user}. {route} sounds great."]
        case (.friendly, .turnAround): ["Oops, we went the wrong way! Coming, {user}!", "Hang on, turning round! Save me a wheel!"]
        case (.hype, .forkAhead): ["Fork in the road! Pick whatever, I'll still win it.", "Choose wisely, {user}. Or don't. I'm unstoppable."]
        case (.hype, .routeChoice): ["{route}? I was literally born for {route}.", "You picked {route}. Bad news: I'm amazing there."]
        case (.hype, .turnAround): ["A legend turns around for no one. Except this once.", "Wrong way? Watch me make a U-turn look iconic."]
        case (.coach, .forkAhead): ["Route choice coming. Hills build strength, flats build speed.", "Fork ahead. Pick what today's legs need."]
        case (.coach, .routeChoice): ["{route}. Good. Settle in and pace it.", "Fine choice. Stay smooth through {route}."]
        case (.coach, .turnAround): ["Turning back. Smart riders read the course, {user}.", "Wrong branch. Closing the gap now."]
        case (.deadpan, .forkAhead): ["Bifurcation ahead. Probability you choose badly: high.", "Two roads. Both end with you behind me."]
        case (.deadpan, .routeChoice): ["{route} selected. Recalculating your suffering.", "You chose {route}. Noted. Logged. Judged."]
        case (.deadpan, .turnAround): ["Navigation error. Executing one hundred and eighty degree turn.", "Rerouting. This is inefficient and your fault."]
        case (.rival, .forkAhead): ["Fork coming. Take me on wherever you like, {user}.", "Hills or flats? I'll beat you on both."]
        case (.rival, .routeChoice): ["{route}, eh? Clever. I see what you're doing.", "Tactical. Respect. Still going to catch you."]
        case (.rival, .turnAround): ["You sneaky so-and-so! Turning round, I'll have you yet!", "Oh, well played. Back we go."]
        case (.chaotic, .forkAhead): ["A fork! Like cutlery, but for roads!", "Left? Right? Left-right? Let's go diagonal!"]
        case (.chaotic, .routeChoice): ["{route}! I love {route}! What are {route}?", "Yesss, {route}, the vibes are immaculate."]
        case (.chaotic, .turnAround): ["Wheee, U-turn! Is this a race or a dance?", "We're going backwards! Rewind mode!"]
        case (.philosopher, .forkAhead): ["Two roads. Both lead to the finish. Only one leads to yourself.", "The fork asks a question. Your legs will answer."]
        case (.philosopher, .routeChoice): ["{route}. A choice made is a weight set down.", "You chose {route}. The road accepts."]
        case (.philosopher, .turnAround): ["I went one way; you went another. Now I return. This too is riding.", "To turn back is not to lose the way."]
        default: []
        }
    }

    /// Lines about tactics: covering an attack, cracking, segments, power-ups, lead-outs, your records.
    /// Placeholders: {seg} the segment's name, {boost} the power-up, {pr} the record (e.g. "5 minute").
    private static func tactics(_ p: Personality, _ e: BanterEvent) -> [String] {
        switch (p, e) {
        case (.roaster, .coverAttack): ["Oh, you're going? Cute. I'm on your wheel.", "Attack all you like, {user}. I'm your shadow."]
        case (.roaster, .cracked): ["Fine. FINE. I've got nothing. Enjoy it.", "I'm cooked. Toast. Tell nobody."]
        case (.roaster, .segmentTaken): ["{seg}? Mine now. Try not to cry.", "Fastest on {seg}. Obviously."]
        case (.roaster, .segmentLost): ["You took {seg}? A fluke. A pure fluke.", "Enjoy {seg} while it lasts, {user}."]
        case (.roaster, .powerUp): ["{boost} engaged. Bye bye.", "Little {boost} for me. Nothing for you."]
        case (.roaster, .leadOut): ["Lead-out train leaving. Hope you brought a ticket.", "Sit in behind me and watch me ruin your sprint."]
        case (.roaster, .yourPR): ["A {pr} record? Wow. Someone's been eating their vegetables.", "New {pr} best. Shame it still isn't enough."]
        case (.roaster, .jerseyYou): ["Nice jersey. Doesn't suit you.", "That jersey is on loan, {user}. I want it back."]
        case (.friendly, .coverAttack): ["Ooh, you're off! I'm coming with you, {user}!", "Great jump! Hang on, I'm on your wheel."]
        case (.friendly, .cracked): ["Oof, I'm cooked. You go on, I'll see you at the finish.", "Legs have gone! Lovely effort though."]
        case (.friendly, .segmentTaken): ["Got {seg}! Sorry, {user}, I couldn't resist.", "Best time on {seg}, happy days!"]
        case (.friendly, .segmentLost): ["You smashed {seg}! Brilliant riding.", "That was a cracking {seg}, {user}."]
        case (.friendly, .powerUp): ["Using my {boost}! Weee!", "Sorry, {boost} time!"]
        case (.friendly, .leadOut): ["Lead-out time! Hold my wheel if you can!", "Here we go, winding it up for the sprint!"]
        case (.friendly, .yourPR): ["A new {pr} record! That's amazing, {user}!", "Did you just set a {pr} best? Get in!"]
        case (.friendly, .jerseyYou): ["Love the jersey on you, {user}!", "Leader's jersey! Looks great."]
        case (.hype, .coverAttack): ["You attack, I follow, I win. It's physics.", "Nice try! Nobody drops the legend."]
        case (.hype, .cracked): ["I'm, uh, saving myself. For later. Much later.", "Tactical fade. Totally planned."]
        case (.hype, .segmentTaken): ["{seg} belongs to me. Put my name on it.", "Fastest on {seg}. Were you even trying?"]
        case (.hype, .segmentLost): ["You got {seg}? The timing must be broken.", "Fine, {seg} is yours. Everything else is mine."]
        case (.hype, .powerUp): ["{boost}! Like I even needed it.", "Watch this {boost}. Beautiful."]
        case (.hype, .leadOut): ["Train's leaving! All aboard the glory express!", "Lead-out time. Watch and learn."]
        case (.hype, .yourPR): ["A {pr} record? Respect. Mine's bigger.", "New {pr} best! Almost at my level."]
        case (.hype, .jerseyYou): ["That jersey would look better on me.", "Enjoy the jersey. I'll be taking it shortly."]
        case (.coach, .coverAttack): ["Good attack. I'm covering it, keep it smooth.", "I'm on your wheel. Don't blow up, pace it."]
        case (.coach, .cracked): ["That's my limit. Lesson: spend your matches wisely.", "I've overcooked it. Learn from that, {user}."]
        case (.coach, .segmentTaken): ["Took {seg}. Steady pacing wins segments.", "Fastest on {seg}. It's all about the first third."]
        case (.coach, .segmentLost): ["Well paced on {seg}, {user}. That's how it's done.", "Great {seg}. Nice even power."]
        case (.coach, .powerUp): ["Using my {boost}. Timing is everything.", "{boost} now, while the road suits it."]
        case (.coach, .leadOut): ["Lead-out underway. Watch how we position.", "Here's the train. See how the sprinter sits in?"]
        case (.coach, .yourPR): ["New {pr} record. That's real fitness, {user}.", "A {pr} best. Your training is working."]
        case (.coach, .jerseyYou): ["Leader's jersey. Now defend it with your head, not your legs.", "Nice jersey. Ride like you deserve it."]
        case (.deadpan, .coverAttack): ["Attack detected. Matching your wheel.", "Your acceleration has been noted and copied."]
        case (.deadpan, .cracked): ["Reserve depleted. Power output reduced. This is unfortunate.", "I have cracked. The data is unambiguous."]
        case (.deadpan, .segmentTaken): ["Fastest time on {seg} recorded. Mine.", "{seg}: new record holder, me."]
        case (.deadpan, .segmentLost): ["You now hold {seg}. Updating records. Reluctantly.", "{seg} lost. My disappointment is simulated."]
        case (.deadpan, .powerUp): ["{boost} deployed.", "Activating {boost}. Please stand by."]
        case (.deadpan, .leadOut): ["Commencing lead-out protocol.", "Lead-out sequence initiated."]
        case (.deadpan, .yourPR): ["Your {pr} power record has improved. Statistically notable.", "New {pr} record. I will update my model of you."]
        case (.deadpan, .jerseyYou): ["Jersey acquired. Probability of keeping it: moderate.", "You hold the jersey. For now."]
        case (.rival, .coverAttack): ["There you go! I'm with you, {user}, let's race!", "Oh, you want it? Good. I'm on your wheel."]
        case (.rival, .cracked): ["Argh, I've blown! Go on, you've earned it.", "I'm gone. Properly gone. Great ride, {user}."]
        case (.rival, .segmentTaken): ["{seg} is mine! Come and get it back.", "Fastest on {seg}. Your move."]
        case (.rival, .segmentLost): ["You took {seg} off me! I'm having that back.", "Brilliant {seg}. Right, gloves off."]
        case (.rival, .powerUp): ["{boost}! Let's see you match that.", "Using my {boost}, fair and square."]
        case (.rival, .leadOut): ["Lead-out time. Try and hang on!", "Winding it up! Stay with me if you can."]
        case (.rival, .yourPR): ["New {pr} record? That's class, {user}.", "A {pr} best mid-race. Respect."]
        case (.rival, .jerseyYou): ["Nice jersey. I'll be taking it at the next climb.", "Leader's jersey suits you. Shame."]
        case (.chaotic, .coverAttack): ["Zoom! Following! Why are we zooming?", "Attack! I'm coming! Wheee!"]
        case (.chaotic, .cracked): ["My legs have left the chat.", "Cracked! Like an egg! A tired egg!"]
        case (.chaotic, .segmentTaken): ["I got {seg}! Nobody tell me how!", "{seg} is mine! Iconic!"]
        case (.chaotic, .segmentLost): ["You took {seg}! Rude! Slay though.", "{seg}? Fine. I didn't want it. I did."]
        case (.chaotic, .powerUp): ["{boost}! Sparkles! Go!", "Pressing the {boost} button! What does it do?"]
        case (.chaotic, .leadOut): ["Choo choo! Lead-out train!", "All aboard! Next stop, chaos!"]
        case (.chaotic, .yourPR): ["New {pr} record! Screenshot it! Frame it!", "A {pr} best! Main character energy!"]
        case (.chaotic, .jerseyYou): ["Ooh jersey! Can I borrow it? No? Okay.", "Love the jersey. Very leader-core."]
        case (.philosopher, .coverAttack): ["You go; I go. The wheel does not ask why.", "An attack is a question. I answer by following."]
        case (.philosopher, .cracked): ["My strength is spent. This is also the mountain.", "Emptiness. I pedal within it."]
        case (.philosopher, .segmentTaken): ["{seg} was fastest beneath me. It is not mine; nothing is.", "The clock chose me on {seg}. The clock is fickle."]
        case (.philosopher, .segmentLost): ["You were fastest on {seg}. The hill remembers no one.", "{seg} passes to you. Hold it loosely."]
        case (.philosopher, .powerUp): ["A {boost}. Borrowed strength, soon returned.", "I use the {boost}. The road permits it."]
        case (.philosopher, .leadOut): ["I carry the wind for another. This is service.", "I lead; another finishes. Both are the race."]
        case (.philosopher, .yourPR): ["A new {pr} record. You are not who you were.", "Your {pr} best has changed. So have you."]
        case (.philosopher, .jerseyYou): ["The jersey is cloth. The legs beneath it are the truth.", "You wear the jersey. Do not let it wear you."]
        default: []
        }
    }

    private static let philosopher: [BanterEvent: [String]] = [
            .warmup: ["Good morning, {user}. Today the road teaches. We listen.",
                      "Warm the legs slowly. The mountain is patient; be patient also.",
                      "Each pedal stroke is the only pedal stroke."],
            .start: ["The race begins. It also began long ago.", "Go now. Or stay. The finish arrives either way."],
            .passedYou: ["I pass; you remain. Neither of us is the road.", "Overtaking is only a change of view."],
            .youPassed: ["You pass. I notice, and let it go.", "Ahead, behind. The wheel turns regardless."],
            .climbAhead: ["A climb of {grade} percent approaches. Welcome it.", "{len} of ascent. The summit is already within you."],
            .effortStart: ["The hard part begins. Make friends with it.", "Effort is not the enemy. Resistance to effort is."],
            .effortEnd: ["It is finished. Breathe. It was never as heavy as you thought.", "Rest now. The next effort does not exist yet."],
            .harder: ["Harder. You seek the edge. Mind the fall.", "More resistance. The self you meet there is honest."],
            .easier: ["Easier. Wisdom, or weakness? Only your legs know.", "You turn it down. The mountain shrugs."],
            .lowCadence: ["{cad} turns a minute. The river does not grind; it flows.", "Spin, {user}. Grinding is for stones."],
            .leading: ["I am ahead. It means less than you think.", "The gap is {gap}. Numbers; only numbers."],
            .trailing: ["I am behind. The view from here is also fine.", "You lead. I follow. Later, perhaps, the reverse."],
            .idle: ["The road ahead and the road behind are the same road.", "What is a hill, truly? Ask your legs. They know."],
            .halfway: ["Halfway. The beginning is far; the end is far. Here is near.", "Half done, half to do. Both are now."],
            .finalKm: ["One kilometre. Empty the cup.", "The end approaches. Do not hurry it; meet it."],
            .attack: ["I go. Not to escape you, but to meet myself.", "Now."],
            .beatYou: ["I finished first. The road finished all of us.", "Victory, they call it. I call it Tuesday."],
            .lostToYou: ["You finished ahead. Well ridden. The mountain approves.", "You won. Carry it lightly."],
    ]
}
