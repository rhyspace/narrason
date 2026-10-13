from pathlib import Path
import json,urllib.request
p=Path(__file__).parent;base='http://127.0.0.1:17831'
with urllib.request.urlopen(base+'/api/config') as f: c=json.load(f)['config']
r=next(r for r in c['personas'] if r['id']=='xiaolinshuo');s=next(s for s in r['voice']['identities'] if s['name']=='外汇正式播客 · 干净讲解版')
(p/'new-sound.json').write_text(json.dumps(s,ensure_ascii=False,indent=2)+'\n')
for model in ['plus','flash']:
 body={'model':'qwen-audio-3.0-tts-'+model,'text':s['previewPrompt']};url=base+'/api/personas/xiaolinshuo/voices/'+s['id']+'/preview'
 with urllib.request.urlopen(urllib.request.Request(url,json.dumps(body).encode(),{'Content-Type':'application/json'},method='POST'),timeout=180) as f:
  data=f.read();(p/(model+'-preview.wav')).write_bytes(data);print(model,len(data),'bytes',flush=True)
with urllib.request.urlopen(base+'/api/personas/xiaolinshuo/voices/'+s['id']+'/master') as f: data=f.read()
assert data==(p/'master-clean.wav').read_bytes(),'Uploaded master differs'
print('Uploaded master verified byte-for-byte; '+s['id'])
