module de2_115_top (
    sw,
    key,
    clock_50,
    clock2_50,
    clock3_50,
    gpio_i,
    ledr,
    hex0,
    hex1,
    hex2,
    hex3,
    hex4,
    hex5,
    hex6,
    hex7,
    ledg,
    gpio_o,
    gpio_oe,
    vga_r,
    vga_g,
    vga_b,
    vga_hs,
    vga_vs,
    vga_clk,
    vga_blank_n,
    vga_sync_n
);

    input [17:0] sw;
    input [3:0] key;
    input clock_50;
    input clock2_50;
    input clock3_50;
    input [35:0] gpio_i;
    output [17:0] ledr;
    output [6:0] hex0;
    output [6:0] hex1;
    output [6:0] hex2;
    output [6:0] hex3;
    output [6:0] hex4;
    output [6:0] hex5;
    output [6:0] hex6;
    output [6:0] hex7;
    output [8:0] ledg;
    output [35:0] gpio_o;
    output [35:0] gpio_oe;
    output [7:0] vga_r;
    output [7:0] vga_g;
    output [7:0] vga_b;
    output vga_hs;
    output vga_vs;
    output vga_clk;
    output vga_blank_n;
    output vga_sync_n;

    wire _29;
    wire [7:0] _34;
    wire [35:0] _37;
    wire [8:0] _39;
    wire [6:0] _78;
    wire [6:0] _77;
    wire [6:0] _76;
    wire [6:0] _75;
    wire [6:0] _74;
    wire [6:0] _73;
    wire [6:0] _72;
    wire [6:0] _71;
    wire [6:0] _70;
    wire [6:0] _69;
    wire [6:0] _68;
    wire [6:0] _67;
    wire [6:0] _66;
    wire [6:0] _65;
    wire [6:0] _64;
    wire [6:0] _63;
    wire [3:0] _62;
    reg [6:0] _79;
    wire [6:0] _80;
    wire [3:0] _81;
    reg [6:0] _98;
    wire [6:0] _99;
    wire [3:0] _100;
    reg [6:0] _117;
    wire [6:0] _118;
    wire [3:0] _119;
    reg [6:0] _136;
    wire [6:0] _137;
    wire [3:0] _138;
    reg [6:0] _155;
    wire [6:0] _156;
    wire [3:0] _157;
    reg [6:0] _174;
    wire [6:0] _175;
    wire [3:0] _176;
    reg [6:0] _193;
    wire [6:0] _194;
    wire [3:0] _195;
    reg [6:0] _212;
    wire [6:0] _213;
    wire [17:0] _21;
    wire [13:0] _59;
    wire [31:0] _60;
    wire _56;
    wire _54;
    wire _52;
    wire [3:0] _49;
    wire [3:0] _23;
    wire [3:0] _50;
    wire _51;
    wire _53;
    wire _55;
    wire _57;
    wire [31:0] _48;
    wire [7:0] _45;
    wire vdd;
    wire [7:0] _216;
    wire [7:0] _217;
    wire _215;
    wire [7:0] _218;
    wire [7:0] _24;
    reg [7:0] _44;
    wire _46;
    wire _47;
    wire _26;
    wire [31:0] _219;
    wire [31:0] _220;
    wire [31:0] _27;
    reg [31:0] _58;
    wire [31:0] _61;
    wire [17:0] _221;
    assign _29 = 1'b0;
    assign _34 = 8'b00000000;
    assign _37 = 36'b000000000000000000000000000000000000;
    assign _39 = 9'b000000000;
    assign _78 = 7'b1110001;
    assign _77 = 7'b1111001;
    assign _76 = 7'b1011110;
    assign _75 = 7'b0111001;
    assign _74 = 7'b1111100;
    assign _73 = 7'b1110111;
    assign _72 = 7'b1101111;
    assign _71 = 7'b1111111;
    assign _70 = 7'b0000111;
    assign _69 = 7'b1111101;
    assign _68 = 7'b1101101;
    assign _67 = 7'b1100110;
    assign _66 = 7'b1001111;
    assign _65 = 7'b1011011;
    assign _64 = 7'b0000110;
    assign _63 = 7'b0111111;
    assign _62 = _61[31:28];
    always @* begin
        case (_62)
        0:
            _79 <= _63;
        1:
            _79 <= _64;
        2:
            _79 <= _65;
        3:
            _79 <= _66;
        4:
            _79 <= _67;
        5:
            _79 <= _68;
        6:
            _79 <= _69;
        7:
            _79 <= _70;
        8:
            _79 <= _71;
        9:
            _79 <= _72;
        10:
            _79 <= _73;
        11:
            _79 <= _74;
        12:
            _79 <= _75;
        13:
            _79 <= _76;
        14:
            _79 <= _77;
        default:
            _79 <= _78;
        endcase
    end
    assign _80 = ~ _79;
    assign _81 = _61[27:24];
    always @* begin
        case (_81)
        0:
            _98 <= _63;
        1:
            _98 <= _64;
        2:
            _98 <= _65;
        3:
            _98 <= _66;
        4:
            _98 <= _67;
        5:
            _98 <= _68;
        6:
            _98 <= _69;
        7:
            _98 <= _70;
        8:
            _98 <= _71;
        9:
            _98 <= _72;
        10:
            _98 <= _73;
        11:
            _98 <= _74;
        12:
            _98 <= _75;
        13:
            _98 <= _76;
        14:
            _98 <= _77;
        default:
            _98 <= _78;
        endcase
    end
    assign _99 = ~ _98;
    assign _100 = _61[23:20];
    always @* begin
        case (_100)
        0:
            _117 <= _63;
        1:
            _117 <= _64;
        2:
            _117 <= _65;
        3:
            _117 <= _66;
        4:
            _117 <= _67;
        5:
            _117 <= _68;
        6:
            _117 <= _69;
        7:
            _117 <= _70;
        8:
            _117 <= _71;
        9:
            _117 <= _72;
        10:
            _117 <= _73;
        11:
            _117 <= _74;
        12:
            _117 <= _75;
        13:
            _117 <= _76;
        14:
            _117 <= _77;
        default:
            _117 <= _78;
        endcase
    end
    assign _118 = ~ _117;
    assign _119 = _61[19:16];
    always @* begin
        case (_119)
        0:
            _136 <= _63;
        1:
            _136 <= _64;
        2:
            _136 <= _65;
        3:
            _136 <= _66;
        4:
            _136 <= _67;
        5:
            _136 <= _68;
        6:
            _136 <= _69;
        7:
            _136 <= _70;
        8:
            _136 <= _71;
        9:
            _136 <= _72;
        10:
            _136 <= _73;
        11:
            _136 <= _74;
        12:
            _136 <= _75;
        13:
            _136 <= _76;
        14:
            _136 <= _77;
        default:
            _136 <= _78;
        endcase
    end
    assign _137 = ~ _136;
    assign _138 = _61[15:12];
    always @* begin
        case (_138)
        0:
            _155 <= _63;
        1:
            _155 <= _64;
        2:
            _155 <= _65;
        3:
            _155 <= _66;
        4:
            _155 <= _67;
        5:
            _155 <= _68;
        6:
            _155 <= _69;
        7:
            _155 <= _70;
        8:
            _155 <= _71;
        9:
            _155 <= _72;
        10:
            _155 <= _73;
        11:
            _155 <= _74;
        12:
            _155 <= _75;
        13:
            _155 <= _76;
        14:
            _155 <= _77;
        default:
            _155 <= _78;
        endcase
    end
    assign _156 = ~ _155;
    assign _157 = _61[11:8];
    always @* begin
        case (_157)
        0:
            _174 <= _63;
        1:
            _174 <= _64;
        2:
            _174 <= _65;
        3:
            _174 <= _66;
        4:
            _174 <= _67;
        5:
            _174 <= _68;
        6:
            _174 <= _69;
        7:
            _174 <= _70;
        8:
            _174 <= _71;
        9:
            _174 <= _72;
        10:
            _174 <= _73;
        11:
            _174 <= _74;
        12:
            _174 <= _75;
        13:
            _174 <= _76;
        14:
            _174 <= _77;
        default:
            _174 <= _78;
        endcase
    end
    assign _175 = ~ _174;
    assign _176 = _61[7:4];
    always @* begin
        case (_176)
        0:
            _193 <= _63;
        1:
            _193 <= _64;
        2:
            _193 <= _65;
        3:
            _193 <= _66;
        4:
            _193 <= _67;
        5:
            _193 <= _68;
        6:
            _193 <= _69;
        7:
            _193 <= _70;
        8:
            _193 <= _71;
        9:
            _193 <= _72;
        10:
            _193 <= _73;
        11:
            _193 <= _74;
        12:
            _193 <= _75;
        13:
            _193 <= _76;
        14:
            _193 <= _77;
        default:
            _193 <= _78;
        endcase
    end
    assign _194 = ~ _193;
    assign _195 = _61[3:0];
    always @* begin
        case (_195)
        0:
            _212 <= _63;
        1:
            _212 <= _64;
        2:
            _212 <= _65;
        3:
            _212 <= _66;
        4:
            _212 <= _67;
        5:
            _212 <= _68;
        6:
            _212 <= _69;
        7:
            _212 <= _70;
        8:
            _212 <= _71;
        9:
            _212 <= _72;
        10:
            _212 <= _73;
        11:
            _212 <= _74;
        12:
            _212 <= _75;
        13:
            _212 <= _76;
        14:
            _212 <= _77;
        default:
            _212 <= _78;
        endcase
    end
    assign _213 = ~ _212;
    assign _21 = sw;
    assign _59 = 14'b00000000000000;
    assign _60 = { _59,
                   _21 };
    assign _56 = _50[0:0];
    assign _54 = _50[1:1];
    assign _52 = _50[2:2];
    assign _49 = 4'b1111;
    assign _23 = key;
    assign _50 = _23 ^ _49;
    assign _51 = _50[3:3];
    assign _53 = _51 | _52;
    assign _55 = _53 | _54;
    assign _57 = _55 | _56;
    assign _48 = 32'b00000000000000000000000000000000;
    assign _45 = 8'b11111111;
    assign vdd = 1'b1;
    assign _216 = 8'b00000001;
    assign _217 = _44 + _216;
    assign _215 = _44 == _45;
    assign _218 = _215 ? _44 : _217;
    assign _24 = _218;
    always @(posedge _26) begin
        _44 <= _24;
    end
    assign _46 = _44 == _45;
    assign _47 = ~ _46;
    assign _26 = clock_50;
    assign _219 = 32'b00000000000000000000000000000001;
    assign _220 = _58 + _219;
    assign _27 = _220;
    always @(posedge _26) begin
        if (_47)
            _58 <= _48;
        else
            if (_57)
                _58 <= _27;
    end
    assign _61 = _58 ^ _60;
    assign _221 = _61[17:0];
    assign ledr = _221;
    assign hex0 = _213;
    assign hex1 = _194;
    assign hex2 = _175;
    assign hex3 = _156;
    assign hex4 = _137;
    assign hex5 = _118;
    assign hex6 = _99;
    assign hex7 = _80;
    assign ledg = _39;
    assign gpio_o = _37;
    assign gpio_oe = _37;
    assign vga_r = _34;
    assign vga_g = _34;
    assign vga_b = _34;
    assign vga_hs = _29;
    assign vga_vs = _29;
    assign vga_clk = _29;
    assign vga_blank_n = _29;
    assign vga_sync_n = _29;

endmodule
