let sets = [
"hello world morning thanks coffee keyboard tomorrow dinner home lunch friends tonight going early water running late sorry train meeting",
"parking groceries errands pharmacy reservation pickup delivery airport flight traffic tickets weekend restaurant burrito smoothie charger headphones apartment roommate laundry",
"autocorrect screenshot screenshots calendar notification notifications link groupchat voicemail texting streaming wifi bluetooth iphone airpods chatgpt github testflight deploy debugging",
"finna tryna yall y'all lowkey highkey deadass imma prolly bruh bet nah vibe vibes bussin idk ngl lmao tbh frfr",
"awesome perfect absolutely definitely probably actually amazing hilarious awkward literally seriously exhausted excited hungry nearby downstairs outside later yesterday recently"
]

// Additional everyday words, distinct from the original swipe set.
let extra = [
"breakfast bakery sandwich chocolate blueberry yogurt cookie grocery chicken burger avocado kitchen bottle sparkling cereal dinnerware pasta salad plates dessert",
"drive directions address station subway highway construction shortcut luggage taxi delayed passport boarding downtown location intersection garage college library museum",
"invoice payment internet router computer laptop camera passwords security system network coding software hardware messaging download password update install upload",
"sports sneakers movie theater concert family cousin parents birthday party saturday sunday picture photos weather raining umbrella sunset beach hiking",
"important schedule reschedule appointment interview dentist doctor medication school teacher kids email conversation manager project business problem question answer help"
]

let repairs = [
    ("onbmybway","on my way"), ("thankyou","thank you"), ("iloveyou","i love you"),
    ("see youbsoon","see you soon"), ("callbme","call me"), ("goingto","going to"),
    ("goodmorning","good morning"), ("textbme","text me"), ("canbyou","can you"),
    ("letmeknow","let me know"), ("goodbmorning","good morning"), ("goingbto","going to"),
    ("ill be there in 5","I'll be there in 5"), ("cant wait","can't wait"),
    ("i dont know","i don't know"), ("im going home","I'm going home"),
    ("lets go","let's go"), ("were going home","we're going home"),
    ("its a nice day","it's a nice day"), ("youre welcome","you're welcome"),
    ("we finna go tomorow","we finna go tomorrow"), ("i wqs goinf","i was going"),
    ("she be workign","she be working"), ("where are yoi","where are you"),
    ("going gome","going home"), ("was gome","was gone"),
    ("i eamt ti gi hone","i want to go home"), ("i lobe you","i love you"),
    ("please send me teh adress","please send me the address"), ("wanna get cofgee","wanna get coffee")
]
let preserve = [
    "Ducking","fucking","API","LLMs","GPT4o","iOS","GitHub","XQZ","TEH","AAVE",
    "finna","tryna","imma","yall","ion","frfr","ngl","noooo","heyyy","bet",
    "we finna go","she be working","they been done","I ain't even tryna go","he stay ready",
    "I'm feeling ill","they were going","its color is blue","the cant of the roof","well done",
    "into","already","someone","keyboard","weekend","everyday","notebook","anyway",
    "https://teh","a@teh","@wrold","hello_world","we gon eat","youre","ok","tbh",
    "my phone is dead","ill effects","back home","see you soon"
]

let shorthandCases = """
ig idk ik ikr iktr idc idrk idrc iykyk ngl
wym wdym wyd wya wbu wsg hbu lmk smh tbh
rn fr frfr imo imho lowkey afk brb omw nvm
ty tysm yw ofc pls thx lol lmao omg bff
tryna finna yall imma deadass bet nah fasho bruh ion
""".split(whereSeparator:{ $0.isWhitespace }).map(String.init)

// Fixed clean prefixes. A changed suggestion is coverage, not proof of intent.
let sentenceStarts = [
    "hello", "hell", "world", "happy", "thank", "thanks", "good", "great", "sorry", "please", "phone",
    "friend", "tomorrow", "time", "morning", "coffee", "message", "keyboard", "quick", "good morning",
    "how are", "see you", "what time", "thank you", "let me", "let me know", "i love", "sounds good",
    "no problem", "apple", "home", "birthday", "looking forward", "have a nice", "will", "need", "talk",
    "meeting", "down", "fine", "really", "welcome", "work", "still", "think", "would", "should", "love",
    "want", "come", "right", "just", "your", "today", "send", "check", "like", "i guess", "i have",
    "number", "music", "there", "where", "help", "working", "wait", "next", "video", "auto", "miss",
    "happy birthday", "call", "text", "something", "amazing", "remember", "awesome", "perfect",
    "call me", "for the", "already", "have", "going", "also", "never", "night", "they", "about", "best",
    "make", "when", "after", "done", "finished", "lol", "idk", "ig", "cool", "happy new", "will be",
    "hello world",
]
