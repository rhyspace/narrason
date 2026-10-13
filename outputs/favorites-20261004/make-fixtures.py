from pathlib import Path
from datetime import datetime
from zoneinfo import ZoneInfo
import json, sys
root = Path(sys.argv[1])
for i, title in enumerate(['收藏功能验证：普通讲述', '收藏功能验证：已标星讲述']):
    identifier = f'aaaaaaaa-bbbb-cccc-dddd-{i+1:012d}'
    created = f'2026-10-04T00:0{i}:00Z'
    name = datetime.fromisoformat(created.replace('Z', '+00:00')).astimezone(ZoneInfo('Asia/Shanghai')).strftime('%Y-%m-%d_%H-%M-%S')+'_'+identifier
    folder = root / ('Favorites' if i else 'History') / name
    folder.mkdir(parents=True, exist_ok=True)
    script = '用于验证收藏夹和星标按钮的测试录音。'
    record = dict(id=identifier, createdAt=created, title=title, script=script, sampleRate=24000,
                  durationSeconds=90, voice='test-reader', speed=1.1, compression=0.6,
                  inputChars=40, sourceTerminalID='narrason-macos', formatVersion=1)
    (folder/'audio.pcm').write_bytes(bytes(24000*2*90))
    (folder/'script.txt').write_text(script)
    (folder/'original.txt').write_text('# 收藏验证\n\n测试原文。')
    (folder/'record.json').write_text(json.dumps(record, ensure_ascii=False))
