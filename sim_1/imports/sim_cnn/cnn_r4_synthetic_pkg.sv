package cnn_r4_synthetic_pkg;
    // Synthetic stimulus generation ONLY;no inference model or expected scores.
    function automatic logic [31:0] payload(input integer mode,input integer beat);
        integer word_number,group_number,bank,channel,n,pixel;
        logic [63:0] weight_word;
        logic [31:0] image_low;
        begin
            payload=0;
            case(mode)
                1:begin
                    word_number=beat/2;group_number=word_number/16;bank=word_number%16;weight_word=0;
                    for(n=0;n<8;n++) weight_word[n*8+:8]=8'((group_number+bank+n)%3-1);
                    if(group_number<9) weight_word[63:24]=0;
                    if(group_number>=2205 && bank>=11) weight_word=0;
                    payload=(beat%2)?weight_word[63:32]:weight_word[31:0];
                end
                2:begin
                    channel=beat/4;
                    case(beat%4)
                        0:payload=32'((channel*11)%23-11);
                        1:payload=32'(1+channel%3);
                        2:payload=32'(7+channel%3);
                        3:payload=0;
                    endcase
                end
                3:begin
                    pixel=beat/2;image_low=0;
                    image_low[7:0]=8'(pixel*7-64);
                    image_low[15:8]=8'(pixel*3+17);
                    image_low[23:16]=8'(pixel*11-99);
                    payload=(beat%2)?32'd0:image_low;
                end
                default:payload=0;
            endcase
        end
    endfunction
    function automatic integer beats(input integer mode);
        case(mode)1:beats=75168;2:beats=1664;3:beats=32768;default:beats=0;endcase
    endfunction
endpackage
