function p = fhss_frame(studentNo,M,Th,seed,fs,pivotFreq,pivotDur,endFreq,endDur)
    [p.centers, offsets, deltaF] = fhss_parameters(studentNo,M,fs);
    p.offsets = offsets*deltaF;
    validateattributes(seed,{'numeric'},{'scalar','integer','nonnegative','<=',2^32-1});
    validateattributes([Th,pivotDur,endDur],{'numeric'},{'finite','positive'});
    validateattributes([pivotFreq,endFreq],{'numeric'},{'finite','positive','<',fs/2});
    p.width = log2(M);
    p.hop = round(Th*fs);
    p.pilot = round(pivotDur*fs);
    p.tail = round(endDur*fs);
    p.guard = round(.06*fs);
    p.header = round(.05*fs);
    p.headerTones = [1100 2100];
    p.magic = 167;
    p.maxBytes = 64;
    if fs < 8000 || min([Th,pivotDur,endDur]) < .15 || any([pivotFreq,endFreq]<100)
        error('Use fs >= 8000 Hz, tones >= 100 Hz and tone durations >= 0.15 s.');
    end
end
