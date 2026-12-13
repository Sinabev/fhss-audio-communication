function fig = FHSS_Receiver_GUI(wavFile)
    checkProjectFiles({'decodeFHSS','fhss_frame','fhss_parameters','fhss_hops','fhss_crc16'});
    fig = figure('Name','FHSS Receiver','NumberTitle','off', ...
        'Position',[100 70 1150 780],'Resize','off','CloseRequestFcn',@closeWindow);
    channel = field('Channel ID',720,'1234567');
    label('FSK category',680);
    category = uicontrol(fig,'Style','popupmenu','Position',[170 680 190 28], ...
        'String',{'2-FSK (1 s/hop)','4-FSK (0.75 s/hop)','8-FSK (0.5 s/hop)'},'Value',2);
    seed = field('Seed',640,'42');
    sampleRate = field('Record rate (Hz)',600,'44100');
    pilotFreq = field('Pilot frequency (Hz)',560,'700');
    pilotDur = field('Pilot duration (s)',520,'0.5');
    endFreq = field('End frequency (Hz)',480,'1500');
    endDur = field('End duration (s)',440,'0.2');
    duration = field('Max recording (s)',400,'30');
    loadButton = uicontrol(fig,'Style','pushbutton','Position',[20 345 160 38],'String','Load WAV and decode','Callback',@loadAudio);
    recordButton = uicontrol(fig,'Style','pushbutton','Position',[190 345 170 38],'String','Start recording','Callback',@startRecording);
    stopButton = uicontrol(fig,'Style','pushbutton','Position',[20 298 160 38],'String','Stop and decode','Enable','off','Callback',@stopRecording);
    decodeButton = uicontrol(fig,'Style','pushbutton','Position',[190 298 170 38],'String','Decode again','Callback',@decodeAudio);
    status = uicontrol(fig,'Style','text','Position',[20 190 340 100], ...
        'String','Load a WAV or start recording. Message length is automatic.','HorizontalAlignment','left','Tag','FHSSStatus');
    uicontrol(fig,'Style','text','Position',[20 160 340 25],'String','Decoded message','HorizontalAlignment','left');
    output = uicontrol(fig,'Style','edit','Max',2,'Min',0,'Enable','inactive', ...
        'Position',[20 20 340 135],'HorizontalAlignment','left','Tag','FHSSDecodedMessage');
    axFull = axes('Parent',fig,'Units','pixels','Position',[420 435 680 290],'Tag','FHSSReceivedAxes');
    axData = axes('Parent',fig,'Units','pixels','Position',[420 75 680 290],'Tag','FHSSPayloadAxes');
    title(axFull,'Received audio'); title(axData,'FHSS payload');
    x = []; fs = 44100; recorder = [];

    set(findall(fig,'Type','uicontrol'),'Units','normalized');
    set(findall(fig,'Type','axes'),'Units','normalized');
    set(fig,'Units','normalized','Position',[.05 .08 .88 .84],'Resize','on');

    if nargin > 0 && ~isempty(wavFile)
        importWav(wavFile);
    end

    function label(name,y)
        uicontrol(fig,'Style','text','Position',[20 y 145 26],'String',name,'HorizontalAlignment','left');
    end
    function h = field(name,y,value)
        label(name,y);
        h = uicontrol(fig,'Style','edit','Position',[170 y 190 28],'String',value);
    end
    function v = number(h), v = str2double(get(h,'String')); end
    function showAudio(newSignal,newFs,source)
        if isvector(newSignal), x = double(newSignal(:));
        else, x = mean(double(newSignal),2); end
        fs = newFs;
        set(output,'String',''); cla(axData); title(axData,'FHSS payload');
        set(status,'String',sprintf('%s: %.2f s at %d Hz. Decoding...',source,numel(x)/fs,fs));
        drawnow;
        try
            drawFHSS(axFull,x,fs,'Received audio');
        catch err
            warning('Cannot draw received audio: %s',err.message);
        end
        decodeAudio([],[]);
    end
    function loadAudio(~,~)
        [name,path] = uigetfile({'*.wav','WAV audio (*.wav)'},'Select transmitted WAV');
        if isequal(name,0), return; end
        importWav(fullfile(path,name));
    end
    function importWav(file)
        try
            [newSignal,newFs] = audioread(file);
            if isempty(newSignal), error('WAV file contains no audio.'); end
            set(sampleRate,'String',num2str(newFs));
            [~,name,ext] = fileparts(file);
            showAudio(newSignal,newFs,[name ext]);
        catch err
            set(status,'String',err.message); errordlg(err.message,'WAV load failed');
        end
    end
    function startRecording(~,~)
        try
            seconds = number(duration); rate = number(sampleRate);
            validateattributes(seconds,{'numeric'},{'scalar','finite','positive','<=',600});
            validateattributes(rate,{'numeric'},{'scalar','integer','>=',8000,'<=',192000});
            recorder = audiorecorder(rate,16,1);
            set(recorder,'StopFcn',@recordingFinished);
            x = []; set(output,'String','');
            set([loadButton recordButton decodeButton],'Enable','off'); set(stopButton,'Enable','on');
            set(status,'String','Recording now. Play the entire transmitter frame, then stop.'); drawnow;
            record(recorder,seconds);
        catch err
            set([loadButton recordButton decodeButton],'Enable','on'); set(stopButton,'Enable','off');
            set(status,'String',err.message); errordlg(err.message,'Recording failed');
        end
    end
    function stopRecording(~,~)
        if ~isempty(recorder) && isrecording(recorder), stop(recorder); end
    end
    function recordingFinished(obj,~)
        if ~ishandle(fig), return; end
        set([loadButton recordButton decodeButton],'Enable','on'); set(stopButton,'Enable','off');
        try
            showAudio(getaudiodata(obj,'double'),get(obj,'SampleRate'),'Microphone');
        catch err, set(status,'String',err.message); end
    end
    function decodeAudio(~,~)
        if isempty(x), set(status,'String','Load or record audio first.'); return; end
        orders=[2 4 8]; times=[1 .75 .5]; k=get(category,'Value');
        set(output,'String',''); cla(axData); title(axData,'FHSS payload');
        try
            [msg,data,info] = decodeFHSS(x,fs,get(channel,'String'),orders(k),times(k), ...
                number(seed),number(pilotFreq),number(pilotDur),number(endFreq),number(endDur));
        catch err
            set(status,'String',err.message); return;
        end
        set(output,'String',msg);
        set(status,'String',sprintf('CRC verified. %d ASCII bytes, %d hops. Pilot at %.2f s.',info.nBytes,info.nHops,info.startSeconds));
        try
            drawFHSS(axData,data,fs,'Decoded FHSS payload');
        catch err, warning('Cannot draw payload: %s',err.message); end
    end
    function closeWindow(~,~)
        if ~isempty(recorder)
            set(recorder,'StopFcn',[]);
            if isrecording(recorder), stop(recorder); end
        end
        delete(fig);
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
