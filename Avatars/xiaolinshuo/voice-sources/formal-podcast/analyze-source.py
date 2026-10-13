from pathlib import Path
import json,subprocess,numpy as np,torch,whisper
p=Path('Avatars/xiaolinshuo/voice-sources/formal-podcast');torch.set_num_threads(4)
m=whisper.load_model('/Users/caoyunyu/.cache/whisper/small.pt',device='cpu')
all=[]
for offset in [120,600,1080]:
 f=p/f'region-{offset}.wav'
 subprocess.run(['ffmpeg','-v','error','-ss',str(offset),'-i',str(p/'original.m4a'),'-t','90','-ac','1','-ar','16000',str(f)],check=True)
 r=m.transcribe(str(f),language='zh',fp16=False,word_timestamps=True,temperature=0.0,verbose=False)
 (p/f'asr-{offset}.json').write_text(json.dumps(r,ensure_ascii=False,indent=2)+'\n')
 for s in r['segments']:
  print(round(offset+s['start'],2),round(offset+s['end'],2),s['text'],flush=True)
 all.append({'offset':offset,'text':r['text']})
(p/'regions-summary.json').write_text(json.dumps(all,ensure_ascii=False,indent=2)+'\n')
