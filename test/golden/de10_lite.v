module de10_lite_top (
    sw,
    key,
    clock_50,
    clock2_50,
    clock_adc_10,
    dram_dq_i,
    gpio_i,
    ledr,
    hex0,
    hex1,
    hex2,
    hex3,
    hex4,
    hex5,
    gpio_o,
    gpio_oe,
    vga_r,
    vga_g,
    vga_b,
    vga_hs,
    vga_vs,
    dram_addr,
    dram_ba,
    dram_cas_n,
    dram_cke,
    dram_clk,
    dram_cs_n,
    dram_dq_o,
    dram_dq_oe,
    dram_dqm,
    dram_ras_n,
    dram_we_n
);

    input [9:0] sw;
    input [1:0] key;
    input clock_50;
    input clock2_50;
    input clock_adc_10;
    input [15:0] dram_dq_i;
    input [35:0] gpio_i;
    output [9:0] ledr;
    output [7:0] hex0;
    output [7:0] hex1;
    output [7:0] hex2;
    output [7:0] hex3;
    output [7:0] hex4;
    output [7:0] hex5;
    output [35:0] gpio_o;
    output [35:0] gpio_oe;
    output [3:0] vga_r;
    output [3:0] vga_g;
    output [3:0] vga_b;
    output vga_hs;
    output vga_vs;
    output [12:0] dram_addr;
    output [1:0] dram_ba;
    output dram_cas_n;
    output dram_cke;
    output dram_clk;
    output dram_cs_n;
    output [15:0] dram_dq_o;
    output [15:0] dram_dq_oe;
    output [1:0] dram_dqm;
    output dram_ras_n;
    output dram_we_n;

    wire _34;
    wire [1:0] _36;
    wire [15:0] _37;
    wire [12:0] _44;
    wire [3:0] _47;
    wire [35:0] _50;
    wire [6:0] _87;
    wire [6:0] _86;
    wire [6:0] _85;
    wire [6:0] _84;
    wire [6:0] _83;
    wire [6:0] _82;
    wire [6:0] _81;
    wire [6:0] _80;
    wire [6:0] _79;
    wire [6:0] _78;
    wire [6:0] _77;
    wire [6:0] _76;
    wire [6:0] _75;
    wire [6:0] _74;
    wire [6:0] _73;
    wire [6:0] _72;
    wire [3:0] _71;
    reg [6:0] _88;
    wire [7:0] _89;
    wire [7:0] _90;
    wire [3:0] _91;
    reg [6:0] _108;
    wire [7:0] _109;
    wire [7:0] _110;
    wire [3:0] _111;
    reg [6:0] _128;
    wire [7:0] _129;
    wire [7:0] _130;
    wire [3:0] _131;
    reg [6:0] _148;
    wire [7:0] _149;
    wire [7:0] _150;
    wire [3:0] _151;
    reg [6:0] _168;
    wire [7:0] _169;
    wire [7:0] _170;
    wire [23:0] _70;
    wire [3:0] _171;
    reg [6:0] _188;
    wire [7:0] _189;
    wire [7:0] _190;
    wire [9:0] _26;
    wire [21:0] _67;
    wire [31:0] _68;
    wire _55;
    wire [1:0] _52;
    wire [1:0] _28;
    wire [1:0] _53;
    wire _54;
    wire _56;
    wire [31:0] _65;
    wire [7:0] _62;
    wire vdd;
    wire [7:0] _59;
    wire [7:0] _193;
    wire [7:0] _194;
    wire _192;
    wire [7:0] _195;
    wire [7:0] _29;
    reg [7:0] _61;
    wire _63;
    wire _64;
    wire _31;
    wire [31:0] _196;
    wire [31:0] _197;
    wire [31:0] _32;
    reg [31:0] _66;
    wire [31:0] _69;
    wire [9:0] _198;
    assign _34 = 1'b0;
    assign _36 = 2'b00;
    assign _37 = 16'b0000000000000000;
    assign _44 = 13'b0000000000000;
    assign _47 = 4'b0000;
    assign _50 = 36'b000000000000000000000000000000000000;
    assign _87 = 7'b1110001;
    assign _86 = 7'b1111001;
    assign _85 = 7'b1011110;
    assign _84 = 7'b0111001;
    assign _83 = 7'b1111100;
    assign _82 = 7'b1110111;
    assign _81 = 7'b1101111;
    assign _80 = 7'b1111111;
    assign _79 = 7'b0000111;
    assign _78 = 7'b1111101;
    assign _77 = 7'b1101101;
    assign _76 = 7'b1100110;
    assign _75 = 7'b1001111;
    assign _74 = 7'b1011011;
    assign _73 = 7'b0000110;
    assign _72 = 7'b0111111;
    assign _71 = _70[23:20];
    always @* begin
        case (_71)
        0:
            _88 <= _72;
        1:
            _88 <= _73;
        2:
            _88 <= _74;
        3:
            _88 <= _75;
        4:
            _88 <= _76;
        5:
            _88 <= _77;
        6:
            _88 <= _78;
        7:
            _88 <= _79;
        8:
            _88 <= _80;
        9:
            _88 <= _81;
        10:
            _88 <= _82;
        11:
            _88 <= _83;
        12:
            _88 <= _84;
        13:
            _88 <= _85;
        14:
            _88 <= _86;
        default:
            _88 <= _87;
        endcase
    end
    assign _89 = { _56,
                   _88 };
    assign _90 = ~ _89;
    assign _91 = _70[19:16];
    always @* begin
        case (_91)
        0:
            _108 <= _72;
        1:
            _108 <= _73;
        2:
            _108 <= _74;
        3:
            _108 <= _75;
        4:
            _108 <= _76;
        5:
            _108 <= _77;
        6:
            _108 <= _78;
        7:
            _108 <= _79;
        8:
            _108 <= _80;
        9:
            _108 <= _81;
        10:
            _108 <= _82;
        11:
            _108 <= _83;
        12:
            _108 <= _84;
        13:
            _108 <= _85;
        14:
            _108 <= _86;
        default:
            _108 <= _87;
        endcase
    end
    assign _109 = { _56,
                    _108 };
    assign _110 = ~ _109;
    assign _111 = _70[15:12];
    always @* begin
        case (_111)
        0:
            _128 <= _72;
        1:
            _128 <= _73;
        2:
            _128 <= _74;
        3:
            _128 <= _75;
        4:
            _128 <= _76;
        5:
            _128 <= _77;
        6:
            _128 <= _78;
        7:
            _128 <= _79;
        8:
            _128 <= _80;
        9:
            _128 <= _81;
        10:
            _128 <= _82;
        11:
            _128 <= _83;
        12:
            _128 <= _84;
        13:
            _128 <= _85;
        14:
            _128 <= _86;
        default:
            _128 <= _87;
        endcase
    end
    assign _129 = { _56,
                    _128 };
    assign _130 = ~ _129;
    assign _131 = _70[11:8];
    always @* begin
        case (_131)
        0:
            _148 <= _72;
        1:
            _148 <= _73;
        2:
            _148 <= _74;
        3:
            _148 <= _75;
        4:
            _148 <= _76;
        5:
            _148 <= _77;
        6:
            _148 <= _78;
        7:
            _148 <= _79;
        8:
            _148 <= _80;
        9:
            _148 <= _81;
        10:
            _148 <= _82;
        11:
            _148 <= _83;
        12:
            _148 <= _84;
        13:
            _148 <= _85;
        14:
            _148 <= _86;
        default:
            _148 <= _87;
        endcase
    end
    assign _149 = { _56,
                    _148 };
    assign _150 = ~ _149;
    assign _151 = _70[7:4];
    always @* begin
        case (_151)
        0:
            _168 <= _72;
        1:
            _168 <= _73;
        2:
            _168 <= _74;
        3:
            _168 <= _75;
        4:
            _168 <= _76;
        5:
            _168 <= _77;
        6:
            _168 <= _78;
        7:
            _168 <= _79;
        8:
            _168 <= _80;
        9:
            _168 <= _81;
        10:
            _168 <= _82;
        11:
            _168 <= _83;
        12:
            _168 <= _84;
        13:
            _168 <= _85;
        14:
            _168 <= _86;
        default:
            _168 <= _87;
        endcase
    end
    assign _169 = { _56,
                    _168 };
    assign _170 = ~ _169;
    assign _70 = _69[23:0];
    assign _171 = _70[3:0];
    always @* begin
        case (_171)
        0:
            _188 <= _72;
        1:
            _188 <= _73;
        2:
            _188 <= _74;
        3:
            _188 <= _75;
        4:
            _188 <= _76;
        5:
            _188 <= _77;
        6:
            _188 <= _78;
        7:
            _188 <= _79;
        8:
            _188 <= _80;
        9:
            _188 <= _81;
        10:
            _188 <= _82;
        11:
            _188 <= _83;
        12:
            _188 <= _84;
        13:
            _188 <= _85;
        14:
            _188 <= _86;
        default:
            _188 <= _87;
        endcase
    end
    assign _189 = { _56,
                    _188 };
    assign _190 = ~ _189;
    assign _26 = sw;
    assign _67 = 22'b0000000000000000000000;
    assign _68 = { _67,
                   _26 };
    assign _55 = _53[0:0];
    assign _52 = 2'b11;
    assign _28 = key;
    assign _53 = _28 ^ _52;
    assign _54 = _53[1:1];
    assign _56 = _54 | _55;
    assign _65 = 32'b00000000000000000000000000000000;
    assign _62 = 8'b11111111;
    assign vdd = 1'b1;
    assign _59 = 8'b00000000;
    assign _193 = 8'b00000001;
    assign _194 = _61 + _193;
    assign _192 = _61 == _62;
    assign _195 = _192 ? _61 : _194;
    assign _29 = _195;
    always @(posedge _31) begin
        _61 <= _29;
    end
    assign _63 = _61 == _62;
    assign _64 = ~ _63;
    assign _31 = clock_50;
    assign _196 = 32'b00000000000000000000000000000001;
    assign _197 = _66 + _196;
    assign _32 = _197;
    always @(posedge _31) begin
        if (_64)
            _66 <= _65;
        else
            if (_56)
                _66 <= _32;
    end
    assign _69 = _66 ^ _68;
    assign _198 = _69[9:0];
    assign ledr = _198;
    assign hex0 = _190;
    assign hex1 = _170;
    assign hex2 = _150;
    assign hex3 = _130;
    assign hex4 = _110;
    assign hex5 = _90;
    assign gpio_o = _50;
    assign gpio_oe = _50;
    assign vga_r = _47;
    assign vga_g = _47;
    assign vga_b = _47;
    assign vga_hs = _34;
    assign vga_vs = _34;
    assign dram_addr = _44;
    assign dram_ba = _36;
    assign dram_cas_n = _34;
    assign dram_cke = _34;
    assign dram_clk = _34;
    assign dram_cs_n = _34;
    assign dram_dq_o = _37;
    assign dram_dq_oe = _37;
    assign dram_dqm = _36;
    assign dram_ras_n = _34;
    assign dram_we_n = _34;

endmodule
