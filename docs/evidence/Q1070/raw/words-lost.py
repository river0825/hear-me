import re,sys
FILL=re.compile(r'呃|嗯|欸')
n=lambda s:re.sub(r'[\W_]','',s.lower())
def miss(a,b):
    i=0;m=''
    for c in a:
        j=b.find(c,i)
        if j<0 or j-i>40: m+=c
        else: i=j+1
    return m
from collections import Counter
for f in sys.argv[1:]:
    raw=''
    for l in open(f):
        l=l.strip()
        if l.startswith('==='): raw=l[3:].strip(); continue
        if not raw or l.startswith(('load','prompt (','[general]','polished')) or not l: continue
        a,b=Counter(n(raw)),Counter(n(l.replace('[aiPrompt]','')))
        lost=a-b
        print(''.join(lost.elements()) or 'none','|',raw[:22])
