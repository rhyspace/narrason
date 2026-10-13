from pathlib import Path
import subprocess,json,hashlib,re,numpy as np,torch,whisper
p=Path('Avatars/xiaolinshuo/voice-sources/formal-podcast')
a,b=1086.0,1106.84; duration=b-a
for src,offset,dst in [(p/'original.m4a',a,p/'selected-original.wav'),(p/'separated/htdemucs/theory-context/vocals.wav',a-1083,p/'master-clean.wav')]:
 subprocess.run(['ffmpeg','-y','-v','error','-ss',str(offset),'-i',str(src),'-t',str(duration),'-ac','1','-ar','24000','-c:a','pcm_s16le','-af',f'afade=t=in:d=0.008,afade=t=out:st={duration-.008}:d=0.008',str(dst)],check=True)
def metrics(f):
 x=np.frombuffer(subprocess.check_output(['ffmpeg','-v','error','-i',str(f),'-f','f32le','-ac','1','-ar','24000','-']),np.float32)
 framed=x[:len(x)//480*480].reshape(-1,480); rms=np.sqrt((framed**2).mean(axis=1));return {'duration':len(x)/24000,'peak_dBFS':float(20*np.log10(max(abs(x))+1e-12)),'clip_samples':int((abs(x)>=.9999).sum()),'frame_rms_5th_dBFS':float(20*np.log10(np.quantile(rms,.05)+1e-12)),'frame_rms_median_dBFS':float(20*np.log10(np.median(rms)+1e-12)),'sha256':hashlib.sha256(f.read_bytes()).hexdigest()}
torch.set_num_threads(4);m=whisper.load_model('/Users/caoyunyu/.cache/whisper/small.pt',device='cpu');r=m.transcribe(str(p/'master-clean.wav'),language='zh',fp16=False,temperature=0.0,verbose=False)
(p/'master-asr.json').write_text(json.dumps(r,ensure_ascii=False,indent=2)+'\n')
qa={'source':'https://www.xiaoyuzhoufm.com/episode/66a8bd6a33ddcbb53c213652','title':'【硬核】一口气了解外汇','excerpt_start_seconds':a,'excerpt_end_seconds':b,'processing':'Local Demucs htdemucs two-stem vocals; mono PCM16 24000 Hz; 8 ms edge fades; no tempo or pitch change','original':metrics(p/'selected-original.wav'),'master':metrics(p/'master-clean.wav'),'asr_text':r['text'],'characters_per_second':len(re.findall('[\u4e00-\u9fff]',r['text']))/duration}
(p/'master-quality.json').write_text(json.dumps(qa,ensure_ascii=False,indent=2)+'\n');print(json.dumps(qa,ensure_ascii=False,indent=2))
