function fig = FHSS_Transmitter_GUI()
    checkProjectFiles({'generateFHSSSignal_ShowHops','fhss_frame','fhss_parameters','fhss_hops','fhss_crc16'});
    fig = figure('Name','FHSS Transmitter','NumberTitle','off', ...
        'Position',[80 100 1050 660],'Resize','off');
    message = field('ASCII message',595,'OK');
    channel = field('Channel ID',550,'1234567');
    label('FSK category',505);
    category = uicontrol(fig,'Style','popupmenu','Position',[175 505 200 30], ...
        'String',{'2-FSK (1 s/hop)','4-FSK (0.75 s/hop)','8-FSK (0.5 s/hop)'},'Value',2);
    seed = field('Seed',460,'42');
    sampleRate = field('Sample rate (Hz)',415,'44100');
    pilotFreq = field('Pilot frequency (Hz)',370,'700');
    pilotDur = field('Pilot duration (s)',325,'0.5');
    endFreq = field('End frequency (Hz)',280,'1500');
    endDur = field('End duration (s)',235,'0.2');
    uicontrol(fig,'Style','pushbutton','Position',[20 175 110 38],'String','Generate','Callback',@generate,'Tag','FHSSGenerate');
    uicontrol(fig,'Style','pushbutton','Position',[140 175 110 38],'String','Play audio','Callback',@playAudio);
    uicontrol(fig,'Style','pushbutton','Position',[260 175 110 38],'String','Save WAV','Callback',@saveAudio);
    status = uicontrol(fig,'Style','text','Position',[20 90 350 70], ...
        'HorizontalAlignment','left','String','Generate a message first.','Tag','FHSSStatus');
    sent = uicontrol(fig,'Style','edit','Max',2,'Min',0,'Enable','inactive', ...
        'Position',[20 20 350 65],'HorizontalAlignment','left');
    ax = axes('Parent',fig,'Units','pixels','Position',[430 100 570 500],'Tag','FHSSTransmitAxes');
    title(ax,'Transmitted frame');
    x = []; fs = 44100; player = [];

    set(findall(fig,'Type','uicontrol'),'Units','normalized');
    set(findall(fig,'Type','axes'),'Units','normalized');
    set(fig,'Units','normalized','Position',[.05 .08 .88 .84],'Resize','on');

    function label(name,y)
        uicontrol(fig,'Style','text','Position',[20 y 150 28],'String',name,'HorizontalAlignment','left');
    end
    function h = field(name,y,value)
        label(name,y);
        h = uicontrol(fig,'Style','edit','Position',[175 y 200 30],'String',value);
    end
    function v = number(h), v = str2double(get(h,'String')); end
    function generate(~,~)
        orders = [2 4 8]; times = [1 .75 .5]; k = get(category,'Value');
        try
            newFs = number(sampleRate);
            [newSignal,freqs,bits] = generateFHSSSignal_ShowHops(get(message,'String'), ...
                get(channel,'String'),orders(k),times(k),number(seed),newFs, ...
                number(pilotFreq),number(pilotDur),number(endFreq),number(endDur));
            x = newSignal; fs = newFs;
            set(status,'String',sprintf('Frame ready: %.2f seconds. Record at least %.0f seconds on receiver.',numel(x)/fs,ceil(numel(x)/fs+5)));
            set(sent,'String',sprintf('Bits: %s\nHop frequencies (Hz): %s',bits,num2str(freqs)));
        catch err
            x = [];
            set(status,'String',err.message);
            errordlg(err.message,'Generation failed');
            return;
        end
        try
            drawFHSS(ax,x,fs,'Transmitted frame');
        catch err
            warning('Cannot draw transmitted audio: %s',err.message);
        end
    end
    function playAudio(~,~)
        if isempty(x), errordlg('Generate a frame first.'); return; end
        try
            if ~isempty(player), stop(player); end
            player = audioplayer(x(:),fs);
            play(player);
        catch err, errordlg(err.message,'Playback failed'); end
    end
    function saveAudio(~,~)
        if isempty(x), errordlg('Generate a frame first.'); return; end
        [name,path] = uiputfile('*.wav','Save FHSS audio','transmitted_fhss_signal.wav');
        if isequal(name,0), return; end
        try
            if numel(name)<4 || ~strcmpi(name(end-3:end),'.wav'), name=[name '.wav']; end
            file = fullfile(path,name);
            audiowrite(file,x(:),fs,'BitsPerSample',16);
            set(status,'String',sprintf('Saved %.2f s to %s',numel(x)/fs,file));
        catch err, errordlg(err.message,'WAV save failed'); end
    end
end

function drawFHSS(ax,signal,fs,plotTitle)
    % STFT using base MATLAB; no Signal Processing Toolbox needed.
    signal = signal(:);
    cla(ax);
    n = min(1024,numel(signal));
    if n<4, title(ax,plotTitle); return; end
    step = max([1,floor(n/4),ceil((numel(signal)-n+1)/2000)]);
    starts = 1:step:numel(signal)-n+1;
    win = .5-.5*cos(2*pi*(0:n-1)'/(n-1));
    nf = 2^nextpow2(n);
    db = zeros(nf/2+1,numel(starts));
    for k=1:numel(starts)
        z = fft(signal(starts(k):starts(k)+n-1).*win,nf);
        db(:,k) = 20*log10(max(abs(z(1:nf/2+1))/sum(win),1e-8));
    end
    imagesc(ax,(starts-1+n/2)/fs,(0:nf/2)*fs/nf/1000,db);
    axis(ax,'xy');
    ylim(ax,[0 min(13,fs/2000)]);
    peak = max(db(:));
    caxis(ax,[peak-65 peak]);
    xlabel(ax,'Time (s)'); ylabel(ax,'Frequency (kHz)'); title(ax,plotTitle);
end

function checkProjectFiles(names)
    root = fileparts(mfilename('fullpath'));
    addpath(root,'-begin');
    rehash;
    for k = 1:numel(names)
        expected = fullfile(root,[names{k} '.m']);
        if ~isfile(expected)
            error('FHSS:MissingFile','Missing %s. Extract the complete project ZIP into one folder.',expected);
        end
        actual = which(names{k});
        if ispc, same = strcmpi(actual,expected); else, same = strcmp(actual,expected); end
        if ~same
            error('FHSS:WrongPath','MATLAB resolves %s to %s. Set Current Folder to %s and run clear functions.',names{k},actual,root);
        end
    end
end
