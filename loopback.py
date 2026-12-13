"""Audio FHSS frame generation, WAV decoding and repeatable channel tests."""
import argparse
import binascii
import csv
from pathlib import Path

import numpy as np
from scipy.signal import fftconvolve, spectrogram
from scipy.io import wavfile

FS = 44100
HOP_TIME = {2: 1.0, 4: .75, 8: .5}
MAGIC = 167
MAX_BYTES = 64
HEADER_TONES = np.array([1100, 2100])


def parameters(channel_id, order, fs):
    if len(channel_id) != 7 or not channel_id.isascii() or not channel_id.isdigit():
        raise ValueError('Channel ID must have seven digits')
    n5, n6, n7 = map(int, channel_id[-3:])
    if order == 2:
        centers = np.arange(1000, 5001, 500) + 100*(n7 % 5)*(2*((n6+1) % 2)-1)
        offsets = 100*np.array([-1, 1])
    elif order == 4:
        centers = np.arange(1500, 8501, 1000) + 100*n7*(2*((n5+1) % 2)-1)
        offsets = 150*np.array([-2, -1, 1, 2])
    elif order == 8:
        centers = np.arange(1000, 11001, 2000) + 100*n7
        offsets = 200*np.array([-4, -3, -2, -1, 1, 2, 3, 4])
    else:
        raise ValueError('FSK order must be 2, 4 or 8')
    if centers.min()+offsets.min() <= 0 or centers.max()+offsets.max() >= fs/2:
        raise ValueError('FSK tones outside the usable audio band')
    return centers, offsets


def hops(centers, seed, count):
    if not isinstance(seed, (int, np.integer)) or not 0 <= seed <= 2**32-1:
        raise ValueError('Seed must be an unsigned 32-bit integer')
    state = int(seed) % 2147483646 + 1
    out = []
    for _ in range(count):
        state = 16807*state % 2147483647
        out.append(centers[state % len(centers)])
    return np.array(out)


def counts(order, fs, pilot_freq, pilot_dur, end_freq, end_dur):
    if fs < 8000 or fs != int(fs) or not all(100 <= f < fs/2 for f in (pilot_freq, end_freq)):
        raise ValueError('Invalid sample rate or marker frequency')
    if min(pilot_dur, end_dur) < .15:
        raise ValueError('Pilot and end marker must be at least 0.15 s')
    # Match MATLAB's round for non-negative sample counts.
    return tuple(int(np.floor(t*fs+.5)) for t in (pilot_dur, .06, .05, HOP_TIME[order], end_dur))


def tone(freq, n, fs):
    x = np.sin(2*np.pi*freq*np.arange(n)/fs)
    r = min(int(np.floor(.004*fs+.5)), n//2)
    if r > 1:
        w = .5-.5*np.cos(np.pi*np.arange(r)/(r-1))
        x[:r] *= w
        x[-r:] *= w[::-1]
    return x


def encode(message, order=4, seed=42, channel_id='1234567', fs=FS,
           pilot_freq=700, pilot_dur=.5, end_freq=1500, end_dur=.2):
    data = message.encode('ascii')
    if not 1 <= len(data) <= MAX_BYTES:
        raise ValueError('Enter 1 to 64 ASCII characters')
    centers, offsets = parameters(channel_id, order, fs)
    p, g, h, n, e = counts(order, fs, pilot_freq, pilot_dur, end_freq, end_dur)
    crc = binascii.crc_hqx(bytes([len(data)])+data, 0xffff)
    header = bytes([MAGIC, len(data), crc >> 8, crc & 255])
    header_bits = np.unpackbits(np.frombuffer(header, dtype=np.uint8))
    bits = np.unpackbits(np.frombuffer(data, dtype=np.uint8))
    width = int(np.log2(order))
    bits = np.pad(bits, (0, -len(bits) % width))
    symbols = bits.reshape(-1, width) @ (2**np.arange(width-1, -1, -1))
    frequencies = hops(centers, seed, len(symbols)) + offsets[symbols]
    guard = np.zeros(g)
    frame = np.concatenate([.8*tone(pilot_freq, p, fs), guard,
                            *[.6*tone(HEADER_TONES[b], h, fs) for b in header_bits], guard,
                            *[.6*tone(f, n, fs) for f in frequencies], guard,
                            .7*tone(end_freq, e, fs)])
    return frame, frequencies


def detect_tone(signal, pos, n, freqs, fs):
    cut = int(.2*n)
    part = signal[pos+cut:pos+n-cut]
    part = part-part.mean()
    power = np.dot(part, part)
    if power < 1e-12:
        raise ValueError('Missing tone in frame')
    nf = 1 << (4*len(part)-1).bit_length()
    spec = np.abs(np.fft.rfft(part, nf))
    scores = []
    for f in freqs:
        tol = max(15, .0015*f)
        a = max(0, int(np.ceil((f-tol)*nf/fs)))
        b = min(nf//2, int(np.floor((f+tol)*nf/fs)))
        scores.append(spec[a:b+1].max()/np.sqrt(len(part)*power))
    idx = int(np.argmax(scores))
    best = scores[idx]
    scores[idx] = 0
    if best < .23 or (len(scores)>1 and best < 1.35*max(scores)):
        raise ValueError('Tone missing or ambiguous')
    return idx


def read_frame(x, start, p, g, h, n, e, fs, order, centers, offsets, seed, end_freq):
    pos = start+p+g
    if pos+32*h > len(x):
        raise ValueError('Incomplete length header')
    bits = [detect_tone(x, pos+j*h, h, HEADER_TONES, fs) for j in range(32)]
    magic, length, hi, lo = np.packbits(bits)
    length = int(length)
    if magic != MAGIC or not 1 <= length <= MAX_BYTES:
        raise ValueError('Invalid frame header')
    width = int(np.log2(order))
    nhops = (8*length+width-1)//width
    first = pos+32*h+g
    end_pos = first+nhops*n+g
    if end_pos+e-int(.1*e) > len(x):
        raise ValueError('Incomplete recording: need %.2f seconds after pilot' % ((end_pos+e-start)/fs))
    detect_tone(x, end_pos, e, [end_freq], fs)
    bits = []
    for i, center in enumerate(hops(centers, seed, nhops)):
        sym = detect_tone(x, first+i*n, n, center+offsets, fs)
        bits.extend((sym >> k) & 1 for k in range(width-1, -1, -1))
    data = np.packbits(bits[:8*length]).tobytes()
    if any(b > 127 for b in data) or binascii.crc_hqx(bytes([length])+data, 0xffff) != 256*int(hi)+int(lo):
        raise ValueError('CRC mismatch: wrong channel, seed, category, or corrupted audio')
    return data.decode('ascii'), {'start_seconds': start/fs, 'bytes': length,
                                  'hops': nhops, 'duration': (end_pos+e-start)/fs}


def decode(signal, order=4, seed=42, channel_id='1234567', fs=FS,
           pilot_freq=700, pilot_dur=.5, end_freq=1500, end_dur=.2, *, details=False):
    centers, offsets = parameters(channel_id, order, fs)
    p, g, h, n, e = counts(order, fs, pilot_freq, pilot_dur, end_freq, end_dur)
    signal = np.asarray(signal, dtype=float)
    if signal.ndim == 2:
        signal = signal.mean(axis=1)
    width = int(np.log2(order))
    if signal.ndim != 1 or len(signal) < p+3*g+32*h+((8+width-1)//width)*n+e:
        raise ValueError('Audio is too short for a complete FHSS frame')
    if not np.all(np.isfinite(signal)):
        raise ValueError('Invalid audio samples')
    signal = signal-signal.mean()
    if abs(signal).max() < 1e-8:
        raise ValueError('No audible signal found')
    stride = max(1, min(4, int(fs/(4*pilot_freq))))
    x = signal[::stride]
    rate = fs/stride
    size = int(np.floor(p/stride+.5))
    ref = np.exp(-2j*np.pi*pilot_freq*np.arange(size)/rate)
    corr = abs(fftconvolve(x, ref[::-1], mode='valid'))
    cum = np.r_[0, np.cumsum(x*x)]
    energy = np.maximum(0, cum[size:]-cum[:-size])
    score = corr/np.sqrt(np.maximum(size*energy, np.finfo(float).eps))
    rms_floor = max(1e-7, .025*np.sqrt(np.mean(x*x)))
    mask = (score>.40) & (energy>size*rms_floor**2)
    edges = np.diff(np.r_[False, mask, False].astype(int))
    starts, stops = np.flatnonzero(edges==1), np.flatnonzero(edges==-1)
    candidates = [int(a+np.argmax(corr[a:b])) for a, b in zip(starts, stops)]
    if not candidates:
        raise ValueError('Pilot not detected: check microphone, pilot frequency and volume')
    candidates.sort(key=lambda i: corr[i], reverse=True)
    last_error = None
    for candidate in candidates[:64]:
        try:
            msg, info = read_frame(signal, candidate*stride, p, g, h, n, e, fs,
                                   order, centers, offsets, seed, end_freq)
            return (msg, info) if details else msg
        except ValueError as exc:
            last_error = exc
    raise ValueError(f'Pilot candidate found, but decoding failed: {last_error}')


def save_wav(path, x, fs):
    wavfile.write(path, fs, np.round(np.clip(x, -1, 1)*32767).astype(np.int16))


def load_wav(path):
    fs, pcm = wavfile.read(path)
    if np.issubdtype(pcm.dtype, np.unsignedinteger):
        midpoint = 2**(pcm.dtype.itemsize*8-1)
        x = (pcm.astype(float)-midpoint)/midpoint
    elif np.issubdtype(pcm.dtype, np.signedinteger):
        x = pcm.astype(float)/2**(pcm.dtype.itemsize*8-1)
    else:
        x = pcm.astype(float)
    return fs, x


def verify():
    from scipy.signal import resample_poly, butter, sosfilt
    from tempfile import TemporaryDirectory
    rows = []
    rng = np.random.default_rng(42)
    with TemporaryDirectory() as tmp:
        for order in (2, 4, 8):
            for seed in (1, 42):
                text = 'OK' if seed == 1 else 'Hi!'
                x, _ = encode(text, order, seed)
                base = np.r_[np.zeros(int(.83*FS)), x, np.zeros(int(.32*FS))]
                echo = np.r_[np.zeros(round(.012*FS)), base[:-round(.012*FS)]]
                filtered = sosfilt(butter(2, [200, 14500], fs=FS, btype='bandpass', output='sos'), .23*(base+.35*echo))
                noisy = filtered + rng.normal(0, .009, len(base)) + .014
                rate48 = resample_poly(noisy, 160, 147)
                for name, fs, y in [('PCM WAV', FS, x), ('leading silence', FS, base),
                                    ('echo, gain, noise, bandpass, DC', FS, noisy),
                                    ('48 kHz resampling + stereo', 48000, np.column_stack([rate48, .7*rate48]))]:
                    if name == 'PCM WAV':
                        path = Path(tmp)/'frame.wav'
                        save_wav(path, y, fs)
                        fs, y = load_wav(path)
                    msg = decode(y, order, seed, fs=fs)
                    assert msg == text, (name, order, seed, msg)
                    rows.append([order, seed, name, text, msg])
        for order, seed, cid, text in [(2,0,'0000000','A'), (4,4294967295,'9876543','FHSS'),
                                       (8,7,'7654321','A')]:
            x, _ = encode(text, order, seed, cid)
            clipped = np.r_[np.zeros(12345), np.clip(x,-.3,.3), np.zeros(10000)]
            msg = decode(clipped, order, seed, cid)
            assert msg == text
            rows.append([order,seed,f'clipping, channel {cid}',text,msg])
        x, _ = encode('OK')
        p,g,h,n,e = counts(4, FS, 700,.5,1500,.2)
        damaged = x.copy()
        first = p+2*g+32*h
        # Replace a payload symbol with another allowed tone; CRC must reject it.
        centers, offsets = parameters('1234567',4,FS)
        center = hops(centers,42,1)[0]
        damaged[first:first+n] = .6*tone(center+offsets[3], n, FS)
        # ASCII 'O' starts with symbol 01, so symbol 11 changes the bits.
        bad = [('silence', np.zeros_like(x), 4, 42), ('truncated frame', x[:-FS], 4,42),
               ('wrong seed', x,4,43), ('wrong category', x,2,42),
               ('payload corruption', damaged,4,42), ('unrelated tone', tone(700,len(x),FS),4,42)]
        for name,y,order,seed in bad:
            try:
                decode(y, order,seed)
            except ValueError:
                rows.append([order,seed,name,'reject','reject'])
            else:
                raise AssertionError(f'Invalid recording accepted: {name}')
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--message', default='OK')
    parser.add_argument('--order', type=int, choices=HOP_TIME, default=4)
    parser.add_argument('--seed', type=int, default=42)
    parser.add_argument('--channel-id', default='1234567')
    parser.add_argument('--output', type=Path, default=Path('examples'))
    parser.add_argument('--decode', type=Path, help='Decode an existing WAV instead of generating one')
    parser.add_argument('--encode-only', action='store_true', help='Skip the regression suite')
    args = parser.parse_args()
    if args.decode:
        fs, x = load_wav(args.decode)
        msg, info = decode(x,args.order,args.seed,args.channel_id,fs,details=True)
        print(f'CRC verified: {msg!r}; {info}')
        return
    args.output.mkdir(parents=True, exist_ok=True)
    if not args.encode_only:
        rows = verify()
        with (args.output/'loopbacks.csv').open('w',newline='') as file:
            w = csv.writer(file); w.writerow(['FSK order','seed','channel condition','expected','decoded']); w.writerows(rows)
        print(f'{len(rows)} regression cases passed.')
    x,_ = encode(args.message,args.order,args.seed,args.channel_id)
    path = args.output/'transmission.wav'
    save_wav(path,x,FS)
    fs,pcm = load_wav(path)
    assert decode(pcm,args.order,args.seed,args.channel_id,fs) == args.message
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    f,t,power = spectrogram(x,FS,nperseg=1024,noverlap=768)
    fig,ax=plt.subplots(figsize=(11,4),layout='constrained')
    ax.pcolormesh(t,f/1000,10*np.log10(np.maximum(power,1e-14)),shading='auto',cmap='magma',vmin=-95,vmax=-35)
    ax.set(xlabel='Time (s)',ylabel='Frequency (kHz)',ylim=(0,12),title=f'{args.order}-FSK frame: {args.message!r}')
    fig.savefig(args.output/'spectrogram.png',dpi=150)
    print(f'WAV decoded and CRC verified: {args.message!r}. Duration {len(x)/FS:.2f} s.')


if __name__ == '__main__':
    main()
