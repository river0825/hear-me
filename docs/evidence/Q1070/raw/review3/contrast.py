import subprocess, sys, collections
def lum(c):
    f=lambda v:(v/255/12.92) if v/255<=.03928 else ((v/255+.055)/1.055)**2.4
    return .2126*f(c[0])+.7152*f(c[1])+.0722*f(c[2])
def region(p, crop):
    b=subprocess.run(["ffmpeg","-v","error","-i",p,"-vf","format=rgb24,crop="+crop,"-f","rawvideo","-pix_fmt","rgb24","-"],capture_output=True).stdout
    px=[tuple(b[i:i+3]) for i in range(0,len(b),3)]
    bg=collections.Counter(px).most_common(1)[0][0]
    far=max(px,key=lambda c:abs(lum(c)-lum(bg)))
    a,b2=sorted((lum(bg),lum(far)),reverse=True)
    return bg,far,round((a+.05)/(b2+.05),1)
for mode in ("light","dark"):
    for name,crop in (("result","340:20:14:88"),("caution","370:18:14:138"),("button","100:18:356:169"),("close","16:16:444:21")):
        print(mode,name,*region(f"{sys.argv[1]}/{mode}/answer-rewritten.png",crop))
