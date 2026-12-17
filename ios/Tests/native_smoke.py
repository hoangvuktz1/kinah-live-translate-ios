"""Run real Linux builds of the same C entry points against two CC0 16-kHz WAVs."""
from ctypes import CDLL, POINTER, c_float, c_int, c_char_p, c_void_p, byref
from pathlib import Path
import sys
import wave

lib = CDLL(sys.argv[1])
root = sys.argv[2].encode()
assets = str(Path(__file__).resolve().parents[1] / 'KinahLiveTranslate/Resources').encode()
def bind(name, result, *args):
    f = getattr(lib,name)
    f.argtypes, f.restype = args,result
    return f

online = bind('asr_open', c_void_p,c_char_p,c_char_p,c_int)
step = bind('asr_step', c_char_p,c_void_p,POINTER(c_float),c_int,c_int,POINTER(c_int),POINTER(c_int))
engine = bind('mt_open', c_void_p,c_char_p,c_char_p)(root,assets)
assert engine, "Marian failed to load"
translate = bind('mt_translate', c_char_p,c_void_p,c_char_p)
traditional = bind('tw_text', c_char_p,c_void_p,c_char_p)
assert '資料庫' in traditional(engine,'数据库'.encode()).decode()
sense = bind("sense_open",c_void_p,c_char_p)(root)
assert sense
for multi, path in enumerate(sys.argv[3:5]):
    asr = online(root,assets,multi)
    assert asr
    with wave.open(path) as wav:
        assert (wav.getframerate(),wav.getsampwidth(),wav.getnchannels()) == (16000,2,1)
        data = memoryview(wav.readframes(wav.getnframes())).cast('h')
    audio = (c_float*len(data))(*(x/32768 for x in data))
    partials, voice = set(),0
    end, speech = c_int(),c_int()
    for i in range(0,len(audio),320):
        n = min(320,len(audio)-i)
        chunk = (c_float*n)(*audio[i:i+n])
        raw = step(asr,chunk,n,0,byref(end),byref(speech))
        assert raw is not None and not end.value
        if raw: partials.add(raw)
        voice += speech.value
    raw = step(asr,None,0,1,byref(end),byref(speech))
    assert raw and partials and voice and end.value
    text, vi = traditional(engine,raw).decode(),translate(engine,raw).decode().strip()
    print('Multi-ZH' if multi else 'Eco',len(data),len(partials),voice,raw.decode(),text,vi,flush=True)
    assert vi
    again = bind("sense_run",c_char_p,c_void_p,POINTER(c_float),c_int)(sense,audio,len(audio)).decode()
    assert again.strip()
    print("SenseVoice",again)
    if not multi: assert text=='工業工程' and 'công nghiệp' in vi.lower()
    bind('asr_close',None,c_void_p)(asr)
bind('mt_close',None,c_void_p)(engine)
bind('sense_close',None,c_void_p)(sense)
