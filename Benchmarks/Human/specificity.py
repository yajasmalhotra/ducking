"""Intended swipes, with an independent motor seed for every attempt."""
import sys
from contrast import swipe

groups = {
    "near": [
        "the county", "my country", "these", "the", "all three", "they were",
        "on social", "a salad", "a trail", "its tail", "my career", "my car",
        "a college", "a collage", "a process", "new features", "they featured",
        "my charger", "the charge", "the latest", "see you later", "a layer",
        "the river", "some rubber", "the stars", "it starts", "they considered",
        "it consisted", "the world", "that works", "are you there", "they are",
    ],
    "recent": [
        "friendslop", "tokenmaxxing", "nonnamaxxing", "looksmaxxer", "a firewave",
        "carspreading", "postliterate", "vibehacking", "doomscrollers", "ultraprocessed",
        "swicy", "fricy", "bixie", "ghost job", "hydration break", "weather whiplash",
        "scroll fatigue", "engagement pod", "a paywall", "livestreaming", "gatekeeping",
        "a rizzler", "subtweeting", "clickbaity", "slopposting", "upskilling",
        "slopaganda", "doomscrolling", "looksmaxxing", "microdramas", "vibe coding",
    ],
    "specific": [
        "a subagent", "multiple subagents", "the clipboard", "the emulator", "a passkey",
        "their worktrees", "a worktree", "my dictionary", "the compiler", "the deployment",
        "my prescription", "the cafeteria", "a notification", "my recommendation",
        "the neighborhood", "the tournament", "my headphones", "your headphones",
        "the algorithm", "my internship", "the reservation", "the permission", "permissions",
        "a subscription", "my appointment", "the university", "the conference",
        "a thunderstorm", "a blueberry", "my itinerary", "the intersection", "my backpack",
    ],
}
for i, (name, phrases) in enumerate(groups.items()):
    for j, phrase in enumerate(phrases):
        prefix, _, target = phrase.rpartition(" ")
        for k in range(50):
            seed = (6102930 if "--check" in sys.argv else 5201130) + i*10000+j*103+k
            duration, xy = swipe(target, seed)
            count = len(xy.split()) // 2
            times = " ".join(str(t*duration/(count-1)) for t in range(count))
            print(target, prefix, duration, xy, times, "gesture", name, sep="\t")
