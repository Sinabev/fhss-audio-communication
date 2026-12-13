function [message, hoppedSignal, info] = decodeFHSS(signal, fs, studentNo, M, Th, seed, pivotFreq, pivotDur, endFreq, endDur)
    p = fhss_frame(studentNo,M,Th,seed,fs,pivotFreq,pivotDur,endFreq,endDur);
    if isempty(signal) || ~isnumeric(signal) || any(~isfinite(signal(:)))
        error('No valid audio samples.');
    end
    if ~isvector(signal), signal = mean(signal,2); end
    signal = double(signal(:).');
    signal = signal-mean(signal);
    minLength = p.pilot+3*p.guard+32*p.header+ceil(8/p.width)*p.hop+p.tail;
    if length(signal)<minLength, error('Audio is too short for a complete FHSS frame.'); end
    if max(abs(signal))<1e-8, error('No audible signal found.'); end
    % Quadrature matched filter and local energy, evaluated at 1/4 sample rate
    % to limit memory for long recordings. Pilot frequency is kept below Nyquist.
    stride = max(1,min(4,floor(fs/(4*pivotFreq))));
    x = signal(1:stride:end);
    rate = fs/stride;
    n = round(p.pilot/stride);
    ref = exp(-1i*2*pi*pivotFreq*(0:n-1)/rate);
    nf = 2^nextpow2(numel(x)+n-1);
    c = ifft(fft(x,nf).*fft(fliplr(ref),nf));
    c = abs(c(n:numel(x)));
    e = [0 cumsum(x.^2)];
    energy = max(0,e(n+1:end)-e(1:end-n));
    score = c./sqrt(max(n*energy,eps));
    rmsFloor = max(1e-7,.025*sqrt(mean(x.^2)));
    mask = score>.40 & energy>n*rmsFloor^2;
    edges = diff([false mask false]);
    starts = find(edges==1); stops = find(edges==-1)-1;
    candidates = []; strengths = [];
    for k=1:numel(starts)
        [a,j] = max(c(starts(k):stops(k)));
        candidates(end+1) = (starts(k)+j-2)*stride+1; %#ok<AGROW>
        strengths(end+1) = a; %#ok<AGROW>
    end
    if isempty(candidates), error('Pilot not detected. Check microphone, pilot frequency and volume.'); end
    [~,order] = sort(strengths,'descend');
    lastError = 'No valid frame header found. Regenerate the WAV with this transmitter.';
    for k = order(1:min(64,numel(order)))
        start = candidates(k);
        try
            [message,hoppedSignal,info] = readFrame(signal,start,p,fs,seed,endFreq);
            return;
        catch err
            lastError = err.message;
        end
    end
    error('Pilot candidate found, but decoding failed: %s Check settings and record the entire frame.',lastError);
end

function [message, payload, info] = readFrame(x,start,p,fs,seed,endFreq)
    pos = start+p.pilot+p.guard;
    if pos+32*p.header-1>numel(x), error('Incomplete length header.'); end
    bits = '';
    for j=1:32
        sym = detectTone(x,pos,p.header,p.headerTones,fs);
        bits(end+1) = char('0'+sym-1); %#ok<AGROW>
        pos = pos+p.header;
    end
    header = bin2dec(reshape(bits,8,[]).');
    if header(1)~=p.magic || header(2)<1 || header(2)>p.maxBytes
        error('Invalid frame header.');
    end
    nBytes = header(2);
    expectedCRC = 256*header(3)+header(4);
    nHops = ceil(8*nBytes/p.width);
    pos = pos+p.guard;
    first = pos;
    endPos = first+nHops*p.hop+p.guard;
    if endPos+p.tail-1-floor(.1*p.tail)>numel(x), error('Incomplete recording: need %.2f seconds after the pilot.',(endPos+p.tail-start)/fs); end
    detectTone(x,endPos,p.tail,endFreq,fs);
    centers = fhss_hops(p.centers,seed,nHops);
    bits = '';
    for j = 1:nHops
        sym = detectTone(x,pos,p.hop,centers(j)+p.offsets,fs);
        bits = [bits dec2bin(sym-1,p.width)]; %#ok<AGROW>
        pos = pos+p.hop;
    end
    bytes = bin2dec(reshape(bits(1:8*nBytes),8,[]).').';
    if any(bytes>127) || fhss_crc16([nBytes bytes])~=expectedCRC
        error('CRC mismatch: wrong channel, seed, category, or corrupted audio.');
    end
    message = char(bytes);
    payload = x(first:first+nHops*p.hop-1);
    info = struct('startSeconds',(start-1)/fs,'nBytes',nBytes,'nHops',nHops,'duration',(endPos+p.tail-start)/fs);
end

function idx = detectTone(x,pos,n,freqs,fs)
    cut = floor(.20*n);
    part = x(pos+cut:pos+n-cut-1);
    part = part-mean(part);
    power = sum(part.^2);
    if power<1e-12, error('Missing tone in frame.'); end
    nf = 2^nextpow2(4*numel(part));
    spec = abs(fft(part,nf));
    % Look near the expected frequencies, allowing small audio clock errors.
    scores = zeros(size(freqs));
    for j=1:numel(freqs)
        tol = max(15, .0015*freqs(j));
        a = max(1,ceil((freqs(j)-tol)*nf/fs)+1);
        b = min(floor(nf/2)+1,floor((freqs(j)+tol)*nf/fs)+1);
        scores(j) = max(spec(a:b))/sqrt(numel(part)*power);
    end
    [best,idx] = max(scores);
    scores(idx)=0;
    if best<.23 || (numel(freqs)>1 && best<1.35*max(scores))
        error('Tone missing or ambiguous.');
    end
end
