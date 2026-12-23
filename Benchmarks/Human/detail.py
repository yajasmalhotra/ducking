"""Fixed prompts chosen before comparing the two long-swipe decoders."""
from contrast import swipe

groups = {
    "extended": [
        "the turbocharger", "we grandfathered", "a crosswind", "the firetruck",
        "some boathouses", "the motorsports", "a roadblock", "my raincoat",
        "a paperclip", "the afterparty", "the snowplow", "the spreadsheet",
        "my headphones", "the motherboard", "a smartwatch", "the switchboard",
        "a synthesizer", "the airfield", "the photobomb", "the unboxing",
        "the campground", "a sleepover", "a scoreboard", "my bookshelf",
        "the intercom", "a watercolor", "the riverbank", "my audiobook",
        "the sweatshirt", "the backspace", "a thumbprint", "the playground",
    ],
    "familiar": [
        "hi", "yeah ig", "what if", "my subagent", "the compiler", "that works",
        "the computer", "a screenshot", "a quick question", "the community",
        "three people", "my friends", "are you", "the country", "my phone",
        "my birthday", "on the", "the first", "my favorite", "an appointment",
        "that makes", "good morning", "the system", "the government", "let me know",
        "the restaurant", "for example", "my brother", "the article", "the company",
        "i really", "the office",
    ],
}
for i,(kind,phrases) in enumerate(groups.items()):
    for j,phrase in enumerate(phrases):
        prefix,_,target = phrase.rpartition(" ")
        for n in range(50):
            duration,xy = swipe(target,827602+i*10000+j*100+n)
            count = len(xy.split())//2
            times = " ".join(str(t*duration/(count-1)) for t in range(count))
            print(target,prefix,duration,xy,times,"gesture",kind,sep="\t")
