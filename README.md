# Frequency-Hopping Audio Modem

An audio-frequency communication system that transmits ASCII text using pseudorandom frequency hopping and M-ary frequency-shift keying (FSK). The transmitter turns a message into a framed waveform; the receiver searches for synchronization, estimates the data tones relative to the hopping sequence, and accepts the decoded text only after checking its integrity.

![4-FSK transmission of OK](examples/spectrogram.png)

*The 700 Hz pilot precedes a short binary-FSK header, eight frequency-hopped payload symbols, and the 1.5 kHz end marker.*

## Try the modem

Two ready-to-decode recordings are included. Both contain the message **OK**, use category 2 (4-FSK), channel ID `1234567`, seed `42`, a 700 Hz pilot lasting 0.5 s, and a 1.5 kHz end tone lasting 0.2 s.

- [Clean 44.1 kHz PCM transmission](examples/transmission.wav) — 8.48 seconds.
- [Simulated 48 kHz microphone recording](examples/simulated_recording.wav) — includes leading and trailing silence, attenuation, echo, bandpass filtering, DC offset and additive noise. This is a synthetic test, not a physical microphone capture.

### MATLAB graphical interfaces

Extract the complete repository into a single folder and set that folder as the MATLAB Current Folder. The GUI checks that its decoder/encoder dependencies resolve to this same folder. Both GUI files include their own spectrogram routine, so no external plotting helper is required. No Signal Processing Toolbox is required for the spectrograms or decoder. The two graphical interfaces run independently:

```matlab
FHSS_Transmitter_GUI
FHSS_Receiver_GUI
```

**Digital WAV test:** leave both interfaces at their default settings, enter `OK`, click **Generate**, then **Save WAV** and choose a location. In the receiver click **Load WAV and decode** and select that file. The received spectrogram appears even if the frame cannot be decoded. A valid decode displays the message, payload spectrogram, number of hops and CRC verification status. Alternatively, load either of the included WAV examples immediately without generating a signal.

**Speaker-to-microphone test:** generate the message first and note the frame duration reported by the transmitter. Set the receiver's maximum recording time to at least that duration plus five seconds. Click **Start recording**, play the entire waveform from the transmitter or a separate device, then click **Stop and decode**. Recording is nonblocking, so the transmitter can be operated while the receiver is recording. Use the same FSK category, seed, channel ID and marker settings on both sides. Sample rate is taken from the loaded WAV or recording device.

Start with a short message and moderate volume. A separate playback device avoids laptop acoustic echo cancellation suppressing audio from its own speakers. Disable microphone voice/noise suppression if it removes the tones. Some speakers and microphones cannot reproduce the highest 8-FSK frequencies; the lower-frequency 2-FSK category can be more suitable, although it transmits more slowly.

### Python command-line interface

The Python implementation uses the same channel plan, frame layout, integer hopping generator and CRC. It is an alternative for systems without MATLAB:

```bash
python -m pip install -r requirements.txt
python loopback.py --decode examples/transmission.wav
python loopback.py --decode examples/simulated_recording.wav
python loopback.py --message HELLO --order 4 --seed 42 --output results
```

The last command runs the regression suite and writes a new PCM WAV and spectrogram. Add `--encode-only` to generate without rerunning the suite. The CLI uses the default pilot/end frequencies and durations; the Python functions also accept custom marker settings.

## Frame design

The payload is encoded as eight bits per ASCII character, split into groups of `log2(M)` bits. The final group is zero-padded if needed. Each group selects a frequency offset from the assigned hopping center. For hop `k`, the transmitted frequency is

`f[k] = center[k] + offset[symbol[k]]`.

The channel ID determines the channel plan, and a shared seed initializes a Park–Miller generator. Both MATLAB and Python implement its recurrence using integer-valued arithmetic, avoiding differences between built-in random generators. This is a deterministic channel sequence, not an encryption mechanism.

| Category | Bits per hop | Hop duration | Offset values (Hz) |
|---|---:|---:|---|
| 2-FSK | 1 | 1 s | -100, +100 |
| 4-FSK | 2 | 0.75 s | -300, -150, +150, +300 |
| 8-FSK | 3 | 0.5 s | -800, -600, -400, -200, +200, +400, +600, +800 |

A frame contains the following segments, in order:

| Segment | Default duration | Purpose |
|---|---:|---|
| Pilot | 0.50 s | Quadrature synchronization at 700 Hz |
| Guard | 0.06 s | Separates pilot from header |
| Header | 1.60 s | 32 bits of binary FSK at 1100/2100 Hz |
| Guard | 0.06 s | Separates header from payload |
| Payload | Variable | Frequency-hopped M-FSK symbols |
| Guard | 0.06 s | Separates payload from end marker |
| End marker | 0.20 s | Verifies the frame boundary |

The header holds a magic byte `0xA7`, the message length (1–64 bytes), and CRC-16/CCITT-FALSE of the length byte followed by the message. Bytes and symbols are sent most-significant bit first. For `B` bytes the payload duration is `ceil(8B/log2(M)) * hop_duration`. This gives the 8.48-second 4-FSK example. Short raised-cosine ramps soften tone transitions. Pilot, payload and end-marker amplitudes are comparable so the end marker does not disappear at low recording gain.

## Receiver implementation

```text
PCM WAV / microphone
    -> Remove DC; detect pilot using quadrature correlation
    -> Read fixed-length FSK header; obtain byte count and CRC
    -> Regenerate channel sequence and check frame boundary
    -> FFT tone estimates in the central portion of each hop
    -> Map frequencies to symbols; remove final padding
    -> Check CRC; display text and payload spectrogram
```

The pilot is detected by normalized correlation with a complex reference, allowing an unknown phase and recording gain. Candidate peaks are tested against the header rather than treating the largest tone anywhere in a recording as a valid frame. Each FSK decision compares spectral energy in narrow bands around the expected frequencies, ignoring the first and last 20% of each symbol to reduce sensitivity to transients and small timing offsets. A relative spectral-confidence test rejects missing or ambiguous tones. The receiver checks the end marker and CRC before returning a message; it never relies on the operator to provide the number of characters.

This frame format is not compatible with WAVs generated before the length header and new shared hopping generator were introduced. Regenerate old transmissions using the included encoder.

## Verification

The Python regression suite executes 33 cases, including 27 successful decodes and six intentional rejection cases. The matrix covers all three FSK categories, multiple seeds and channel IDs, one- to four-character messages, PCM WAV import, delayed recordings, reduced gain, noise, echo, filtering, 48 kHz stereo resampling and clipping. Silence, truncated frames, wrong seed/category, payload corruption and an unrelated tone must be rejected. The CRC prevents a changed symbol from being presented as valid text in the tested corruption case.

[Regression results](examples/loopbacks.csv) are generated by the test program. Both supplied WAVs were separately decoded to `OK` with verified CRC. The MATLAB test harness checks the same protocol, exercises actual `audiowrite`/`audioread`, compares a generated waveform against the fixed Python fixture and checks the simulated recording. Run it in MATLAB:

```matlab
test_fhss
test_fhss_gui
```

The second test requires desktop MATLAB graphics. It invokes transmitter generation, opens both example WAVs through the receiver import path, and checks the decoded message, CRC status and plotted images. It does not exercise physical microphone hardware. To import a known file directly without a file chooser, run `FHSS_Receiver_GUI(fullfile(pwd,'examples','transmission.wav'))`.

The Python implementation and fixtures were executed directly; desktop MATLAB and physical audio equipment were not available for this validation, so the MATLAB harness and GUI still require a local run. The GitHub Actions workflow runs the Python regression suite. Acoustic communication performance depends on the speaker, microphone, operating-system audio processing, interference and recording duration; the synthetic tests do not establish maximum range or guarantee successful physical reception.

## Source files

| File | Responsibility |
|---|---|
| `FHSS_Transmitter_GUI.m` | Message configuration, waveform preview, asynchronous playback and WAV export |
| `FHSS_Receiver_GUI.m` | WAV import, nonblocking microphone recording, status and text display |
| `generateFHSSSignal_ShowHops.m` | ASCII framing, header, symbol mapping and waveform construction |
| `decodeFHSS.m` | Pilot acquisition, frame parsing, tone decisions and CRC validation |
| `fhss_parameters.m` | Category-specific channel plans and frequency validation |
| `fhss_frame.m` | Common sample counts, framing constants and configuration validation |
| `fhss_hops.m` | Shared deterministic hopping sequence |
| `fhss_crc16.m` | Frame integrity checksum |
| `test_fhss.m` | MATLAB digital loopback and cross-language fixture tests |
| `test_fhss_gui.m` | Desktop MATLAB GUI generation, WAV import and spectrogram smoke tests |
| `loopback.py` | Python implementation, WAV I/O, regression suite and visualization |
| `examples/` | Reference audio, spectrogram and test results |
