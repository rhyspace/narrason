from pathlib import Path
import json,hashlib,shutil,os
src=Path(__file__).resolve().parent
root=Path('/Users/caoyunyu/Library/Mobile Documents/com~apple~CloudDocs/Narrason/Avatars/xiaolinshuo')
names=['original.m4a','selected-original.wav','master-clean.wav','master-quality.json','master-asr.json','source-data.json','source-page.html','new-sound.json','flash-preview.mp3','plus-preview.mp3','verification.json','avatar-comparison.json','README.md']
pairs=[(src/name,root/'voice-sources/formal-podcast'/name) for name in names]
workspace=src.parents[3];identity='voice_0D8D98AD0DE0';voice=workspace/'Avatars/xiaolinshuo/voices'/identity
if not voice.is_dir():
 voice=root/'voices'/identity
assert voice.is_dir(),voice
pairs += [(f,root/'voices'/identity/f.relative_to(voice)) for f in voice.rglob('*') if f.is_file()]
records=[]
for a,b in pairs:
 digest=hashlib.sha256(a.read_bytes()).hexdigest();b.parent.mkdir(parents=True,exist_ok=True)
 if b.exists():
  assert hashlib.sha256(b.read_bytes()).hexdigest()==digest, 'Existing archive differs: '+str(b)
 else:
  tmp=b.with_name(b.name+'.archive-tmp');shutil.copy2(a,tmp);os.replace(tmp,b)
 assert hashlib.sha256(b.read_bytes()).hexdigest()==digest
 records.append({'relative_path':str(b.relative_to(root)),'bytes':b.stat().st_size,'sha256':digest})
(src/'archive-verification.json').write_text(json.dumps(records,ensure_ascii=False,indent=2)+'\n')
shutil.copy2(src/'archive-verification.json',root/'voice-sources/formal-podcast/archive-verification.json')
print('Archived and hash-verified',len(records),'files;',sum(r['bytes'] for r in records),'bytes')
