"""Generate disjoint synthetic tap sets or fit the on-device candidate scorer."""
import json, random, re, sys
from pathlib import Path
from selection import calibrate
root = Path(__file__).resolve().parents[1]
engine = root/"Engine"
if sys.argv[1] == 'fit':
    data = []
    for row in sys.stdin:
        if row.startswith('feature\t'):
            _, x, y = row.split()
            data.append(([float(v) for v in x.split(',')], int(y)))
    print(len(data),sum(y for _,y in data))
    path = engine/'context.txt'
    model = json.loads(path.read_text())
    model['typingChoice'] = calibrate(data,units=12)
    Path(sys.argv[2]).write_text(json.dumps(model,separators=(',',':'))+'\n')
    sys.exit()
part = ['train','dev','test'].index(sys.argv[1])
rng = random.Random(71420+part)
pairs, words = {}, []
for line in (engine/'model.tsv').read_text().splitlines():
    f = line.split('\t')
    if len(f)==2 and re.fullmatch('[a-z]{5,13}',f[0]): words.append(f[0])
    if len(f)==3: pairs.setdefault(f[1],[]).append(f[0])
random.Random(71819).shuffle(words)
keys = {c:(i+offset,j) for j,(row,offset) in enumerate(zip(['qwertyuiop','asdfghjkl','zxcvbnm'],[0,.5,1.5])) for i,c in enumerate(row)}
def mutate(s):
    i = rng.randrange(1,len(s)-1)
    c=s[i]
    x,y=keys[c]
    neighbor=rng.choice([k for k,(a,b) in keys.items() if k!=c and (x-a)**2+(y-b)**2<1.5])
    return rng.choice([s[:i]+s[i+1:],s[:i]+c+s[i:],s[:i]+neighbor+s[i+1:],s[:i]+s[i+1]+c+s[i+2:]])
def emit(kind,word,raw):
    left = rng.choice(pairs.get(word,[''])[:6]) if rng.random()<.6 else ''
    print(kind,word,raw,left or '_',sep='\t')
# Additional stress run uses separate draws and deduplicates mutations per target.
if "stress" in sys.argv:
    rng.seed((int(sys.argv[3]) if len(sys.argv)>3 else 98161)+part)
    for i,w in enumerate(words):
        if (0 if i%5<3 else i%5-2)!=part: continue
        seen=set()
        for _ in range(12):
            a=mutate(w)
            b=mutate(a)
            if a!=w and b!=w and a!=b and b not in seen:
                seen.add(b)
                emit('compound',w,b)
            bounce=a+a[-1]
            if a!=w and bounce!=w and bounce not in seen:
                seen.add(bounce)
                emit('bounce',w,bounce)
    for w in "deadass finna lowkey highkey shawty yall tryna ion even tho frfr bussin noooo yesss yessir alr bet wassup whatchu gotta gon imma shoulda coulda prolly bruhhh slayyyy bestie delulu rizz simp vibin oomf oomfs finna wya wyd fwiw iirc icymi iykyk smh tbh lmaooo skrrt rn ngl idk ig ongggg finna aight lemme gimme imma dunno wanna kinda hella soooo bae dawg brooo fireee".split():
        emit("informal",w,w)
    sys.exit()

for i,w in enumerate(words):
    if (0 if i%5<3 else i%5-2)!=part: continue
    for _ in range(4 if not part else 1):
        a=mutate(w)
        if a!=w: emit('one',w,a)
        b=mutate(a)
        if b!=w and a!=b: emit('compound',w,b)
    emit('clean',w,w)
source=(engine/'Predictor.swift').read_text()
slang=source.split('static let shorthand:',1)[1].split('"""')[1].split()
for w in sorted(set(slang)): emit('slang',w,w)
for w in sorted(set((engine/'terms.txt').read_text().splitlines())):
    if w.isalpha(): emit('acronym' if w.isupper() else 'term',w,w)
for w in 'NASA HTTP GPU GPT LLM IDK SQL PR API BTW RAG MCP URL CSS SMTP USB AI iOS macOS'.split():emit('acronym',w,w)
for w in 'Aaliyah Zayn Mikayla Mikhaila Jayden Priyansh Arjun Imani Zendaya Aishwarya Yajas Malhotra Devika Eoin Siobhan Saoirse Shreya Karthik Abhishek Joelle Jaiden Ashlee Jenniffer Danyel'.split():emit('name',w,w)
