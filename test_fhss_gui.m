function test_fhss_gui()
    root = fileparts(mfilename('fullpath'));
    tx = FHSS_Transmitter_GUI();
    cleanupTx = onCleanup(@() closeIfValid(tx)); %#ok<NASGU>
    button = findobj(tx,'Tag','FHSSGenerate');
    callback = get(button,'Callback');
    callback(button,[]);
    assert(~isempty(findobj(findobj(tx,'Tag','FHSSTransmitAxes'),'Type','image')), ...
        'Transmitter spectrogram not rendered.');
    assert(contains(get(findobj(tx,'Tag','FHSSStatus'),'String'),'Frame ready'));
    fixtures = {'transmission.wav','simulated_recording.wav'};
    for k = 1:numel(fixtures)
        rx = FHSS_Receiver_GUI(fullfile(root,'examples',fixtures{k}));
        cleanupRx = onCleanup(@() closeIfValid(rx));
        assert(strcmp(get(findobj(rx,'Tag','FHSSDecodedMessage'),'String'),'OK'), ...
            'Receiver did not decode the fixture.');
        assert(contains(get(findobj(rx,'Tag','FHSSStatus'),'String'),'CRC verified'));
        assert(~isempty(findobj(findobj(rx,'Tag','FHSSReceivedAxes'),'Type','image')));
        assert(~isempty(findobj(findobj(rx,'Tag','FHSSPayloadAxes'),'Type','image')));
        clear cleanupRx
    end
    fprintf('Transmitter plot and both receiver WAV/plot tests passed.\n');
end

function closeIfValid(fig)
    if isgraphics(fig), close(fig); end
end
