function centers = fhss_hops(freqArr, seed, nHops)
    % Park-Miller sequence: identical integer arithmetic in MATLAB and Python.
    validateattributes(seed, {'numeric'}, {'scalar','integer','nonnegative','<=',2^32-1});
    state = mod(double(seed),2147483646) + 1;
    centers = zeros(1,nHops);
    for k = 1:nHops
        state = mod(16807*state,2147483647);
        centers(k) = freqArr(mod(state,numel(freqArr))+1);
    end
end
