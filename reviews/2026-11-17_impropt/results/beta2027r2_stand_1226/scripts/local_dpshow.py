import sys
Q=None
for l in open('out/'+sys.argv[1]+'.log',encoding='latin-1'):
    if l.startswith('Q '): Q=l.split()[2]
    elif Q in sys.argv[2:]:
        p=l.split('|'); print(Q,l[0],'est %s worst %s'%(p[1].strip(),p[2].strip()))
        for x in p[0].split(' as ')[1:]:
            f=x.split(' ')[0].split(':'); print('   %-8s %-3s cost %10.5g rows %10.5g ratio %7.4g worstcost %10.5g'%(f[0],f[1],*map(float,f[2:6])))
