# test copies only: label:/for(...) swapped round and 'continue label' -> 'break label' (same meaning)
import re,sys,os
root=sys.argv[1]; n=0
for base,_,fs in os.walk(root):
    for f in fs:
        if not f.endswith('.dm'): continue
        p=os.path.join(base,f); s=open(p,encoding='latin-1',newline='').read()
        if not re.search(r'(?m)^\s*continue[ \t]+\w+\s*$',s): continue
        L=s.split('\n'); ch=False
        for i,l in enumerate(L):
            m=re.match(r'^(\t*)(\w+):\s*(?://.*)?$',l)
            if not m: continue
            ind,lab=len(m[1]),m[2]; j=i+1
            if not re.match(r'^\t{%d}(for|while)\b'%(ind+1),L[j]): continue
            e=j
            while e+1<len(L) and (not L[e+1].strip() or len(L[e+1])-len(L[e+1].lstrip('\t'))>ind): e+=1
            hit=[k for k in range(j,e+1) if re.match(r'^\s*continue[ \t]+%s\s*$'%lab,L[k])]
            if not hit: continue
            if any(re.match(r'^\s*break[ \t]+%s\s*$'%lab,L[k]) for k in range(j,e+1)):
                print('HAS BREAK TOO',p,i+1); continue
            cr='\r' if l.endswith('\r') else ''
            L[i]=L[j][1:]; L[j]='\t'*(ind+1)+lab+':'+cr
            for k in hit: L[k]=re.sub(r'continue','break',L[k],count=1)
            ch=True; n+=len(hit); print(os.path.relpath(p,root),lab,[k+1 for k in hit])
        if ch: open(p,'w',encoding='latin-1',newline='').write('\n'.join(L))
print('changed',n)
