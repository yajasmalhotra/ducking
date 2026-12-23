import Foundation

// Declare intent before sampling. Never use the recognizer to generate points.
// Each word gets both thumb directions, different corner radii, sampling
// rates, drift, early lift and occasional overshoot. Phrases carry the actual
// previous prediction, so mistakes can propagate just as they do in use.
enum ThumbReplay {
    static let phrases = [
        "ask the subagent", "start a new subagent", "run two subagents",
        "delegate the task", "check the workflow", "review the pull request",
        "open the clipboard", "use the password manager", "enable autofill",
        "send a screenshot", "test the keyboard", "deploy the update",
        "hi how are you", "ig we can go", "idk about that", "good morning",
        "see you tomorrow", "meet me outside", "on my way home", "pick up coffee",
        "thanks for checking", "can you call me", "let me know", "running late",
        "happy birthday", "get some food", "where are you", "take the subway",
        "working from home", "text me later", "see you soon", "sounds good"
    ]
    static func trace(_ word:String, seed:Int) -> ([Point],Double) {
        var keys = [Point]()
        for p in Layout.path(word) where p != keys.last { keys.append(p) }
        let phase = Double(seed)*2.39996
        let thumb = seed%2 == 0 ? 1.0 : -1.0
        let pace = (sin(phase)+1)/2
        let radius = 0.12+0.33*pace
        var path = [Point]()
        for i in keys.indices {
            let k = keys[i], a = keys[max(0,i-1)], b = keys[min(keys.count-1,i+1)]
            let arc = radius*(0.8+0.2*cos(phase+Double(i)))
            let steps = 3 + (seed+i)%6
            for j in 0...steps {
                let t = Double(j)/Double(steps)
                let f = Double(i)+t
                let u = arc*(1-t)*(1-t), v = arc*t*t
                var x = k.x+u*(a.x-k.x)+v*(b.x-k.x)
                var y = k.y+u*(a.y-k.y)+v*(b.y-k.y)
                x += 0.14*thumb+0.26*sin(phase+1.71*f)
                y += 0.09*cos(phase)+0.24*cos(phase*1.6+1.44*f)
                if i == keys.count-1 {
                    x += t*t*0.38*sin(phase*1.83)
                    y -= t*t*0.23
                }
                path.append(Point(max(0,min(10,x)),max(0,min(3,y))))
            }
        }
        let duration = (0.14+0.078*Double(keys.count))*(1-0.4*pace)
        // Resample in time, including straight stretches between corners.
        let n = max(6,Int(duration*(seed%3 == 0 ? 60 : 120)))
        return ((0...n).map { i in
            let t = Double(i)*Double(path.count-1)/Double(n)
            let j = min(Int(t),path.count-2), part = t-Double(j)
            let a = path[j], b = path[j+1]
            return Point(a.x+(b.x-a.x)*part,a.y+(b.y-a.y)*part)
        },duration)
    }

    // Keep these targets out of gesture training. Score in a real preceding
    // context and vary the articulation of each word independently.
    static let challenges = [
        ("Short", "say hi|join us|is it|get in|i am|wake up|a bit|we met|let me|ride on|we can|call my|to be|give it|feel so|send to|tell him|went by|take off|one of|how do|i was|do we|go to|oh no|can go|i had|at the|we are|did you"),
        ("Conversation", "pretty sure|great news|need help|next time|let them|catch you|talk later|went home|enjoy dinner|left early|my friend|your phone|love that|this week|the bus|we should|get some|feel good|for lunch|they said|you know|what else|he told|you could|what happened"),
        ("Specific", "the observatory|study astrophysics|more sustainable|the cardiologist|new regulations|the legislature|our infrastructure|my dermatologist|turn clockwise|a telescope|from scratch|the motherboard|an encyclopedia|my headphones|a spreadsheet|the cafeteria|a suitcase|the chandelier|pretty straightforward|ancient mythology|clearly misunderstood|more comfortable|incredible performance|my prescription|upload attachments"),
        ("Current", "the subagent|parallel subagents|more agentic|use autocomplete|takes screenshots|that ragebait|stop doomscrolling|start vibecoding|test passkeys|new worktrees|the codebase|their chatbot|a deepfake|use multimodal|the groupchat|new microdramas|more brainrot|the algorithm|for onboarding|our workflows")
    ]

    static func challenge(_ model:Predictor) {
        for (group,pairs) in challenges {
            var total = 0, correct = 0, three = 0, rejected = 0, misses = [String:Int]()
            for (index,pair) in pairs.split(separator:"|").enumerated() {
                let words = pair.split(separator:" ").map(String.init)
                let word = words.last!, prefix = Array(words.dropLast())
                for j in 0..<24 {
                    let (trace,duration) = trace(word,seed:27183+index*379+j*7)
                    let accept = SwipeSensitivity.balanced.accepts(trace,duration:duration,midWord:false)
                    let matches = accept ? model.swipe(trace,after:prefix.last!,phrasePrefix:prefix).map { $0.lowercased() } : []
                    total += 1
                    if !accept { rejected += 1 }
                    if matches.first == word { correct += 1 }
                    else { misses[word,default:0] += 1 }
                    if matches.contains(word) { three += 1 }
                }
            }
            print("Challenge",group,correct,"top 3",three,"of",total,"rejected",rejected,
                  misses.keys.sorted().map { "\($0)=\(misses[$0]!)" }.joined(separator:" "))
        }
    }

    static func run(_ model:Predictor, personalized: Bool = false, unseen:Bool = false) {
        var history = TypingHabits(nil)
        for _ in 0..<3 {
            for phrase in ["catch the train", "can we talk", "share your screen"] {
                history.record(phrase.split(separator:" ").map(String.init))
            }
        }
        let additional = [
            "make a reservation", "where is the office", "order dinner tonight",
            "what time works", "send me the link", "will be there soon",
            "do you need anything", "turn off the lights", "thanks for the update",
            "see you next week", "pick up groceries", "charge my phone",
            "that sounds great", "happy new year", "good night", "we should meet"
        ]
        let fresh = [
            "bring your headphones", "that was hilarious", "lets grab lunch", "im stuck in traffic",
            "call the doctor", "need a charger", "read the comments", "fix the bug",
            "change my address", "i love this song", "open a new tab", "lost my keys",
            "take a picture", "send your location", "play some music", "just woke up",
            "book a table", "where did it go", "give me five minutes", "look at this",
            "i feel better", "ready for the weekend", "what happened here", "have you eaten"
        ]
        let corpus = unseen ? fresh : personalized ? additional : phrases
        if unseen { print("Fresh phrases") }
        else if personalized { print("With history and additional phrases") }
        var errors = [String:Int]()
        var apostrophes = 0
        var times = [Double](), top = 0, three = 0, full = 0, rejected = 0
        var misses = [String:Int](), sub = 0, subCount = 0
        for round in 0..<32 {
            for (i,phrase) in corpus.enumerated() {
                var previous = "", correct = true, prefix = [String]()
                for (j,word) in phrase.split(separator:" ").map(String.init).enumerated() {
                    // A single-letter word is tapped, then spaced. It cannot
                    // trace a path and is excluded from swipe accuracy.
                    if word.count == 1 { previous = word; prefix.append(word); continue }
                    let (points,duration) = trace(word,seed:round+i*101+j*59)
                    let start = DispatchTime.now().uptimeNanoseconds
                    let accepted = SwipeSensitivity.balanced.accepts(points,duration:duration,midWord:false)
                    let result = accepted ? model.swipe(points,after:previous,habits:personalized ? history : nil,phrasePrefix:prefix).map{$0.lowercased()} : []
                    times.append(Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
                    if !accepted { rejected += 1 }
                    previous = result.first ?? "_"
                    prefix.append(previous)
                    if word == "subagent" {
                        subCount += 1
                        if previous == word { sub += 1 }
                    }
                    if previous != word, previous.filter({ $0 != "'" }) == word.filter({ $0 != "'" }) {
                        apostrophes += 1
                    }
                    if previous == word { top += 1 }
                    else { correct = false; misses[word,default:0] += 1; errors[word+"→"+previous,default:0] += 1 }
                    if result.contains(word) { three += 1 }
                }
                if correct { full += 1 }
            }
        }
        times.sort()
        print("Replay first",top,"top 3",three,"of",times.count,"rejected",rejected,"whole phrases",full,"of",32*corpus.count)
        if subCount > 0 { print("Subagent",sub,"of",subCount) }
        print("Replay misses from apostrophes",apostrophes)
        print("Replay median and p95 ms",times[times.count/2],times[times.count*95/100])
        print("Frequent errors",errors.filter{$0.value >= 4}.map{$0.key+"="+String($0.value)}.sorted())
        print("Replay misses",misses.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { $0.key+"="+String($0.value) }.joined(separator:" "))
    }
}
