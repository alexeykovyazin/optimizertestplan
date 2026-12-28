import json,sys
a,b=[json.load(open(x)) for x in sys.argv[1:3]]
bad=[n for n in a if a[n][0]!=b[n][0]]
print(sys.argv[1:3],'queries',len(a),'different',len(bad))
for n in bad[:int(sys.argv[3]) if len(sys.argv)>3 else 40]: print('  ',n,a[n][0][:2],b[n][0][:2],b[n][1])
