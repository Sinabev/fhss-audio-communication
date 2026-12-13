function crc = fhss_crc16(bytes)
    crc = uint16(65535);
    for b = uint8(bytes(:).')
        crc = bitxor(crc,bitshift(uint16(b),8));
        for k = 1:8
            if bitget(crc,16)
                crc = bitxor(bitshift(crc,1),uint16(4129));
            else
                crc = bitshift(crc,1);
            end
        end
    end
    crc = double(crc);
end
