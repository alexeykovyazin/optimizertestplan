import json,sys
a,b=[json.load(open(x)) for x in sys.argv[1:3]]; K=[k for k in a if k in b]; er=lambda r:'ERR' in str(r[0]); to=lambda r:'cancel' in str(r[0])
ok=[k for k in K if not er(a[k]) and not er(b[k])]; print('common',len(K),'both finished',len(ok),'rows differ',[(k,a[k][0],b[k][0]) for k in ok if a[k][1]!=b[k][1]][:10])
print('timeout both',sum(to(a[k]) and to(b[k]) for k in K),'only first',[k for k in K if to(a[k]) and not to(b[k])],'only second',[k for k in K if to(b[k]) and not to(a[k])])
print('sum of finished',round(sum(a[k][2] for k in ok),1),round(sum(b[k][2] for k in ok),1))
print('slower',[(k,a[k][2],b[k][2]) for k in ok if b[k][2]>1.3*a[k][2] and b[k][2]-a[k][2]>.3]); print('faster',[(k,a[k][2],b[k][2]) for k in ok if a[k][2]>1.3*b[k][2] and a[k][2]-b[k][2]>.3])
