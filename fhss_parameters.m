function [freqArr, mkMap, deltaF] = fhss_parameters(studentNo, M, fs)
    if isempty(regexp(studentNo, '^[0-9]{7}$', 'once'))
        error('Enter a seven-digit channel ID.');
    end
    N7 = str2double(studentNo(7));
    N6 = str2double(studentNo(6));
    N5 = str2double(studentNo(5));
    switch M
        case 2
            b = mod(N6+1,2)*2-1;
            freqArr = (1000:500:5000) + 100*mod(N7,5)*b;
            mkMap = [-1 1]; deltaF = 100;
        case 4
            b = mod(N5+1,2)*2-1;
            freqArr = (1500:1000:8500) + 100*N7*b;
            mkMap = [-2 -1 1 2]; deltaF = 150;
        case 8
            freqArr = (1000:2000:11000) + 100*N7;
            mkMap = [-4 -3 -2 -1 1 2 3 4]; deltaF = 200;
        otherwise
            error('Unsupported FSK order.');
    end
    validateattributes(fs, {'numeric'}, {'scalar','finite','positive','integer'});
    if min(freqArr) + min(mkMap)*deltaF <= 0 || max(freqArr) + max(mkMap)*deltaF >= fs/2
        error('FSK tones must lie between DC and Nyquist.');
    end
end
