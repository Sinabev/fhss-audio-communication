function [finalSignal, freqUsed, binDataStr] = generateFHSSSignal_ShowHops( ...
    message, studentNo, M, Th, randomSeed, fs, pivotFreq, pivotDur, endFreq, endDur)
    p = fhss_frame(studentNo,M,Th,randomSeed,fs,pivotFreq,pivotDur,endFreq,endDur);
    if isstring(message), message = char(message); end
    if isempty(message) || ~isrow(message) || any(double(message)>127) || numel(message)>p.maxBytes
        error('Enter 1 to 64 ASCII characters.');
    end
    bytes = double(message);
    crc = fhss_crc16([numel(bytes) bytes]);
    header = [p.magic numel(bytes) floor(crc/256) mod(crc,256)];
    headerBits = reshape(dec2bin(header,8).',1,[])-'0';
    binDataStr = reshape(dec2bin(bytes,8).',1,[]);
    padded = [binDataStr repmat('0',1,mod(-numel(binDataStr),p.width))];
    symbols = bin2dec(reshape(padded,p.width,[]).')+1;
    freqUsed = fhss_hops(p.centers,randomSeed,numel(symbols)) + reshape(p.offsets(symbols),1,[]);
    % Guard intervals isolate the pilot, length header, payload and end marker.
    finalSignal = zeros(1,p.pilot+3*p.guard+32*p.header+numel(symbols)*p.hop+p.tail);
    finalSignal(1:p.pilot) = .8*tone(pivotFreq,p.pilot,fs);
    pos = p.pilot+p.guard+1;
    for k = 1:32
        finalSignal(pos:pos+p.header-1) = .60*tone(p.headerTones(headerBits(k)+1),p.header,fs);
        pos = pos+p.header;
    end
    pos = pos+p.guard;
    for k = 1:numel(symbols)
        finalSignal(pos:pos+p.hop-1) = .60*tone(freqUsed(k),p.hop,fs);
        pos = pos+p.hop;
    end
    pos = pos+p.guard;
    finalSignal(pos:end) = .70*tone(endFreq,p.tail,fs);
end

function y = tone(f,n,fs)
    y = sin(2*pi*f*(0:n-1)/fs);
    ramp = min(round(.004*fs),floor(n/2));
    if ramp>1
        w = .5-.5*cos(pi*(0:ramp-1)/(ramp-1));
        y(1:ramp)=y(1:ramp).*w;
        y(end-ramp+1:end)=y(end-ramp+1:end).*fliplr(w);
    end
end
