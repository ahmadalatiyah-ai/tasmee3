"""What firebase/firestore.rules lets each person do, against the emulator (firebase emulators:start --only firestore,auth --project demo-tasmee3): python3 rules_test.py"""
import json,base64,time,urllib.request,urllib.error
B='http://127.0.0.1:8180/v1/projects/demo-tasmee3/databases/(default)/documents/'
b=lambda o: base64.urlsafe_b64encode(json.dumps(o).encode()).rstrip(b'=').decode()
def tok(uid,email,ver=True,by='google.com'):
    n=int(time.time()); return b({'alg':'none','typ':'JWT'})+'.'+b({'iss':'https://securetoken.google.com/demo-tasmee3','aud':'demo-tasmee3','iat':n,'exp':n+3600,'auth_time':n,'sub':uid,'user_id':uid,'email':email,'email_verified':ver,'firebase':{'sign_in_provider':by,'identities':{}}})+'.'
def v(x): return {'booleanValue':x} if isinstance(x,bool) else {'integerValue':str(x)} if isinstance(x,int) else {'arrayValue':{'values':[v(i) for i in x]}} if isinstance(x,list) else {'stringValue':x}
def q(m,p,t=None,f=None):
    r=urllib.request.Request(B+p,method=m,data=None if f is None else json.dumps({'fields':{k:v(x) for k,x in f.items()}}).encode(),headers={'content-type':'application/json',**({'authorization':'Bearer '+t} if t else {})})
    try: return urllib.request.urlopen(r).status
    except urllib.error.HTTPError as e: return e.code
O='owner'
ROOT=B.split('/v1/')[1]
hour=lambda: 'h'+str(int(time.time())//3600); day=lambda: 'b'+str(int(time.time())//86400)
rid=[0]
def send(f,i=None,count=True,bucket=None,report=True):
    rid[0]+=1; i=i or 'n%d'%rid[0]; w=[]
    if report: w.append({'update':{'name':ROOT+'reports/'+i,'fields':{k:v(x) for k,x in f.items()}},'currentDocument':{'exists':False}})
    if count: w.append({'update':{'name':ROOT+'quota/'+(bucket or (day() if 'body' in f else hour())),'fields':{'last':v(i)}},'updateMask':{'fieldPaths':['last']},'updateTransforms':[{'fieldPath':'n','increment':v(1)}]})
    r=urllib.request.Request(B[:-1]+':commit',data=json.dumps({'writes':w}).encode(),headers={'content-type':'application/json'})
    try: return urllib.request.urlopen(r).status
    except urllib.error.HTTPError as e: return e.code
# A clean start, so a second run is as the first.
urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8180/emulator/v1/projects/demo-tasmee3/databases/(default)/documents',method='DELETE'))
q('PATCH','admins/head',O,{}); q('PATCH','helpers/h@x.com',O,{'at':1,'can':['reports']}); q('PATCH','helpers/t@x.com',O,{'at':1,'can':['texts']}); q('PATCH','reports/r1',O,{'kind':'a','note':'n','app':'x','at':1})
texts=tok('tx','t@x.com')
# Someone who registered a helper's address with a password, and the helper pressed the link.
squat=tok('sq','t@x.com',True,'password')
head,helper,fake,me,other=tok('head','o@x.com'),tok('hh','h@x.com'),tok('ff','h@x.com',False),tok('me','m@x.com'),tok('ot','q@x.com')
doc={'json':'{}'}; acc={'email':'m@x.com','by':'p','app':'i','created':1,'seen':1}
T=[('anon reads reports','GET','reports/r1',None,None,403),('anon lists users','GET','accounts',None,None,403),('anon publishes','PATCH','published/current',None,doc,403),
('reader publishes','PATCH','published/current',me,doc,403),('reader reads reports','GET','reports/r1',me,None,403),
('reader writes own progress','PATCH','users/me/data/progress',me,doc,200),('reader reads own','GET','users/me/data/progress',me,None,200),
('other reads it','GET','users/me/data/progress',other,None,403),('other writes it','PATCH','users/me/data/progress',other,doc,403),('odd document id','PATCH','users/me/data/evil',me,doc,403),
('own account row','PATCH','accounts/me',me,acc,200),('account row, another email','PATCH','accounts/ot',other,acc,403),('makes self admin','PATCH','admins/me',me,{},403),('makes self helper','PATCH','helpers/m@x.com',me,{'at':1},403),
('helper reads reports','GET','reports/r1',helper,None,200),('helper marks a report seen to','PATCH','reports/r1',helper,{'kind':'a','note':'n','app':'x','at':1,'done':True},200),('helper rewrites a report','PATCH','reports/r1',helper,{'kind':'a','note':'other','app':'x','at':1,'done':True},403),
('account seen far ahead','PATCH','accounts/me',me,{**acc,'seen':int(time.time()*1000)+3*86400000},403),('helper outside their part','PATCH','published/config',helper,doc,403),('helper widens own part','PATCH','helpers/h@x.com',helper,{'at':1,'can':['reports','app']},403),('helper sees accounts','GET','accounts/me',helper,None,403),
('helper sees own entry','GET','helpers/h@x.com',helper,None,200),('UNVERIFIED address of a helper: entry','GET','helpers/h@x.com',fake,None,403),('UNVERIFIED address: reports','GET','reports/r1',fake,None,403),
('head publishes','PATCH','published/config',head,doc,200),('head reads log','GET','log',head,None,200),
('good report, no sign-in','SEND','reports',None,{'kind':'a','note':'n','app':'x','at':1},200),('huge report','SEND','reports',None,{'kind':'a','note':'n'*5001,'app':'x','at':1},403),('report with extra field','SEND','reports',None,{'kind':'a','note':'n','app':'x','at':1,'z':1},403),
('offered text','SEND','reports',None,{'kind':'نص مقترح','text':'t','note':'','app':'x','at':1,'body':'ن'*60000},200),('offered text too long','SEND','reports',None,{'kind':'نص مقترح','note':'','app':'x','at':1,'body':'n'*60001},403),('offered text not a string','SEND','reports',None,{'kind':'نص مقترح','note':'','app':'x','at':1,'body':5},403),
('body on another kind','SEND','reports',None,{'kind':'a','note':'','app':'x','at':1,'body':'n'},403),('report dated far ahead','SEND','reports',None,{'kind':'a','note':'n','app':'x','at':int(time.time()*1000)+3*86400000},403),('report dated now','SEND','reports',None,{'kind':'a','note':'n','app':'x','at':int(time.time()*1000)},200),
('password sign-up with a helper address: entry','GET','helpers/t@x.com',squat,None,403),('...publishes','PATCH','published/current',squat,doc,403),
('helper without reports reads them','GET','reports/r1',texts,None,403),
('texts helper edits a draft','PATCH','drafts/d1',texts,doc,200),('texts helper publishes the list','PATCH','published/current',texts,doc,200),('texts helper keeps a version','PATCH','history/000001',texts,doc,200),
('texts helper deletes a draft','DELETE','drafts/d1',texts,None,403),('texts helper deletes the list','DELETE','published/current',texts,None,403),('head deletes the list','DELETE','published/current',head,None,403),('head deletes the settings','DELETE','published/config',head,None,403),
('head deletes a draft','DELETE','drafts/d1',head,None,403),('head deletes a version','DELETE','history/000001',head,None,403),('head deletes a report','DELETE','reports/r1',head,None,403),('helper deletes a report','DELETE','reports/r1',helper,None,403),
('head deletes a reader\'s progress','DELETE','users/me/data/progress',head,None,403),('other deletes it','DELETE','users/me/data/progress',other,None,403),('reader deletes own progress','DELETE','users/me/data/progress',me,None,200),('reader deletes own account row','DELETE','accounts/me',me,None,200)]
bad=0
for n,m,p,t,f,w in T:
    g=send(f) if m=='SEND' else q(m,p,t,f); bad+=g!=w; print('ok  ' if g==w else 'FAIL',n,g)
def check(n,g,w):
    global bad
    bad+=g!=w; print('ok  ' if g==w else 'FAIL',n,g)
ok={'kind':'a','note':'n','app':'x','at':1}; offer={'kind':'نص مقترح','note':'','app':'x','at':1,'body':'n'}
def clear():
    for k in (hour(),day()): q('DELETE','quota/'+k,O)
clear()
L=[('report without its count',lambda: send(ok,count=False),403),('count without a report',lambda: send(ok,report=False),403),
('count of another hour',lambda: send(ok,bucket='h1'),403),('offered text on the hourly count',lambda: send(offer,bucket=hour()),403),
('a report',lambda: send(ok,'same'),200),('the same one again',lambda: send(ok,'same'),403),('asking after one that arrived',lambda: q('GET','reports/same'),403),('asking after one that did not',lambda: q('GET','reports/none'),404),
('anon lists reports',lambda: q('GET','reports'),403),('anon reads the count',lambda: q('GET','quota/'+hour()),403),('anon resets the count',lambda: q('PATCH','quota/'+hour(),None,{'n':0,'last':'same'}),403),
('the other 19 of the hour',lambda: max(send(ok) for _ in range(19)),200),('the 21st',lambda: send(ok),403),
('ten offered texts while reports are full',lambda: max(send(offer) for _ in range(10)),200),('the 11th',lambda: send(offer),403)]
for n,f,w in L: check(n,f(),w)
print(len(T)+len(L),'checks,',bad,'failed')
raise SystemExit(bad)
