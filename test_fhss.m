function test_fhss()
    fs = 44100;
    rng(42);
    assert(fhss_crc16(uint8('123456789'))==hex2dec('29B1'));
    centers = fhss_parameters('1234567',4,fs);
    assert(isequal(fhss_hops(centers,42,8),[5800 800 3800 1800 4800 1800 2800 7800]));
    nTests = 0;
    file = [tempname '.wav'];
    cleanup = onCleanup(@() deleteIfPresent(file)); %#ok<NASGU>
    for M = [2 4 8]
        if M==2, Th=1; elseif M==4, Th=.75; else, Th=.5; end
        for seed = [1 42]
            if seed==1, msg='OK'; else, msg='Hi!'; end
            x = generateFHSSSignal_ShowHops(msg,'1234567',M,Th,seed,fs,700,.5,1500,.2);
            audiowrite(file,x(:),fs,'BitsPerSample',16);
            [wav,rate]=audioread(file);
            assert(strcmp(msg,decodeFHSS(wav,rate,'1234567',M,Th,seed,700,.5,1500,.2)));
            y = [zeros(1,round(.83*fs)),x,zeros(1,round(.32*fs))];
            delay=round(.012*fs);
            echo=[zeros(1,delay),y(1:end-delay)];
            y=.23*(y+.35*echo)+.009*randn(size(y))+.014;
            assert(strcmp(msg,decodeFHSS(y,fs,'1234567',M,Th,seed,700,.5,1500,.2)));
            nTests=nTests+2;
        end
    end
    % Fixed PCM fixtures created by the independently tested Python encoder.
    root = fileparts(mfilename('fullpath'));
    [fixture,rate] = audioread(fullfile(root,'examples','transmission.wav'));
    assert(strcmp('OK',decodeFHSS(fixture,rate,'1234567',4,.75,42,700,.5,1500,.2)));
    generated=generateFHSSSignal_ShowHops('OK','1234567',4,.75,42,rate,700,.5,1500,.2);
    assert(numel(generated)==numel(fixture));
    assert(max(abs(generated(:)-fixture(:)))<7e-5);
    [fixture,rate] = audioread(fullfile(root,'examples','simulated_recording.wav'));
    assert(strcmp('OK',decodeFHSS(fixture,rate,'1234567',4,.75,42,700,.5,1500,.2)));
    nTests=nTests+2;
    x=generated;
    mustReject(@() decodeFHSS(zeros(size(x)),fs,'1234567',4,.75,42,700,.5,1500,.2));
    mustReject(@() decodeFHSS(x(1:end-fs),fs,'1234567',4,.75,42,700,.5,1500,.2));
    mustReject(@() decodeFHSS(x,fs,'1234567',4,.75,43,700,.5,1500,.2));
    fprintf('%d positive and 3 negative MATLAB frame tests passed.\n',nTests);
end

function mustReject(run)
    rejected=false;
    try, run(); catch, rejected=true; end
    assert(rejected,'Invalid frame was accepted.');
end

function deleteIfPresent(file)
    if exist(file,'file'), delete(file); end
end
