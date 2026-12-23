"""Run python3 train.py /path/to/big.txt using https://norvig.com/big.txt."""
import collections, re, sys, pathlib
root=pathlib.Path(__file__).parent
lines=pathlib.Path(sys.argv[1]).read_bytes().decode('latin1').split('\n')
words=collections.Counter()
pairs=collections.Counter()
def add(text,weight):
    for phrase in re.split(r'[.!?\n]',text.lower()):
        tokens=re.findall(r"[a-z]+(?:'[a-z]+)?",phrase)
        for w in tokens:
            if 1<len(w)<=18 or w in ('a','i'): words[w]+=weight
        for pair in zip(tokens,tokens[1:]): pairs[pair]+=weight
for start,end in [(40,5183),(54306,121390)]:
    add('\n'.join(lines[start:end]),1)
add((root/'training.txt').read_text(),85)
with (root/'Engine/model.tsv').open('w') as out:
    vocab=dict(words.most_common(9000))
    for w,n in vocab.items(): print(w,n,sep='\t',file=out)
    for (a,b),n in pairs.most_common(14000):
        if a in vocab and b in vocab: print(a,b,n,sep='\t',file=out)
