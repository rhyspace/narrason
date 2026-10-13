import pathlib,subprocess,json,numpy as np,torch,whisper,shutil
p=pathlib.Path('voices/2026-10-02/xiaolinshuo/verification');torch.set_num_threads(4)
m=whisper.load_model('/Users/caoyunyu/.cache/whisper/small.pt',device='cpu');results=[]
for name in ['flash-preview','plus-preview','pipeline-preview']:
 f=p/(name+'.audio')
 info=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_entries','format=duration:stream=codec_name,sample_rate,channels','-of','json',str(f)]))
 x=np.frombuffer(subprocess.check_output(['ffmpeg','-v','error','-i',str(f),'-f','f32le','-ac','1','-ar','16000','-']),dtype=np.float32).copy()
 r=m.transcribe(x,language='zh',fp16=False,temperature=0.0)
 ext={'mp3':'mp3','pcm_s16le':'wav'}.get(info['streams'][0]['codec_name'],'audio');out=p/(name+'.'+ext)
 if out!=f:shutil.copyfile(f,out)
 q={'name':name,'format':info,'full_decode_ok':True,'transcript':r['text'],'peak_dbfs':float(20*np.log10(max(np.abs(x).max(),1e-12))),'rms_dbfs':float(20*np.log10(max(np.sqrt(np.mean(x.astype(float)**2)),1e-12))),'samples_ge_0_999':int((np.abs(x)>=.999).sum()),'file':str(out)};results.append(q);print(json.dumps(q,ensure_ascii=False),flush=True)
(p/'audio-qa.json').write_text(json.dumps({'method':'Local Whisper small and full decoding; no cloud ASR','limits':'Not a human listening or perceptual speaker-similarity acceptance.','results':results},ensure_ascii=False,indent=2)+'\n')
