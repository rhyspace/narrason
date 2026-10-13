import urllib.request,json,sys
from pathlib import Path
p=Path(__file__).parent;url='http://127.0.0.1:17831/api/config'
def get():
 with urllib.request.urlopen(url,timeout=30) as f:return json.load(f)
def put(c,r):
 req=urllib.request.Request(url,json.dumps(c).encode(),{'Content-Type':'application/json','If-Match':r,'x-narrason-cloud-voice-deletion':'1'},method='PUT')
 with urllib.request.urlopen(req,timeout=30) as f:return json.load(f)
a=sys.argv[1];x=get()
if a=='route':
 c=x['config'];old=c['provider'].copy();c['provider']['billingMode']='payg';n=put(c,x['configRevision']);(p/'temporary-route.json').write_text(json.dumps({'original':old,'routed':n['config']['provider']},indent=2)+'\n');print('Temporarily routed Plus cloning to pay-as-you-go')
elif a=='restore':
 state=json.loads((p/'temporary-route.json').read_text());c=x['config'];assert c['provider']==state['routed'],'Provider changed concurrently';c['provider']=state['original'];n=put(c,x['configRevision']);(p/'config-after.json').write_text(json.dumps(n,ensure_ascii=False,indent=2)+'\n');print('Original provider routing restored')
else:
 (p/'config-current.json').write_text(json.dumps(x,ensure_ascii=False,indent=2)+'\n');reader=next(z for z in x['config']['personas'] if z['id']=='xiaolinshuo');print(json.dumps({'id':reader['id'],'voice':reader['voice']},ensure_ascii=False,indent=2))
