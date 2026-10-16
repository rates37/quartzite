module de10_lite_top (
    sw,
    key,
    clock_50,
    clock2_50,
    clock_adc_10,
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
    vga_vs
);

    input [9:0] sw;
    input [1:0] key;
    input clock_50;
    input clock2_50;
    input clock_adc_10;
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

    wire _23;
    wire [3:0] _25;
    wire [35:0] _28;
    wire [6:0] _65;
    wire [6:0] _64;
    wire [6:0] _63;
    wire [6:0] _62;
    wire [6:0] _61;
    wire [6:0] _60;
    wire [6:0] _59;
    wire [6:0] _58;
    wire [6:0] _57;
    wire [6:0] _56;
    wire [6:0] _55;
    wire [6:0] _54;
    wire [6:0] _53;
    wire [6:0] _52;
    wire [6:0] _51;
    wire [6:0] _50;
    wire [3:0] _49;
    reg [6:0] _66;
    wire [7:0] _67;
    wire [7:0] _68;
    wire [3:0] _69;
    reg [6:0] _86;
    wire [7:0] _87;
    wire [7:0] _88;
    wire [3:0] _89;
    reg [6:0] _106;
    wire [7:0] _107;
    wire [7:0] _108;
    wire [3:0] _109;
    reg [6:0] _126;
    wire [7:0] _127;
    wire [7:0] _128;
    wire [3:0] _129;
    reg [6:0] _146;
    wire [7:0] _147;
    wire [7:0] _148;
    wire [23:0] _48;
    wire [3:0] _149;
    reg [6:0] _166;
    wire [7:0] _167;
    wire [7:0] _168;
    wire [9:0] _15;
    wire [21:0] _45;
    wire [31:0] _46;
    wire _33;
    wire [1:0] _30;
    wire [1:0] _17;
    wire [1:0] _31;
    wire _32;
    wire _34;
    wire [31:0] _43;
    wire [7:0] _40;
    wire vdd;
    wire [7:0] _37;
    wire [7:0] _171;
    wire [7:0] _172;
    wire _170;
    wire [7:0] _173;
    wire [7:0] _18;
    reg [7:0] _39;
    wire _41;
    wire _42;
    wire _20;
    wire [31:0] _174;
    wire [31:0] _175;
    wire [31:0] _21;
    reg [31:0] _44;
    wire [31:0] _47;
    wire [9:0] _176;
    assign _23 = 1'b0;
    assign _25 = 4'b0000;
    assign _28 = 36'b000000000000000000000000000000000000;
    assign _65 = 7'b1110001;
    assign _64 = 7'b1111001;
    assign _63 = 7'b1011110;
    assign _62 = 7'b0111001;
    assign _61 = 7'b1111100;
    assign _60 = 7'b1110111;
    assign _59 = 7'b1101111;
    assign _58 = 7'b1111111;
    assign _57 = 7'b0000111;
    assign _56 = 7'b1111101;
    assign _55 = 7'b1101101;
    assign _54 = 7'b1100110;
    assign _53 = 7'b1001111;
    assign _52 = 7'b1011011;
    assign _51 = 7'b0000110;
    assign _50 = 7'b0111111;
    assign _49 = _48[23:20];
    always @* begin
        case (_49)
        0:
            _66 <= _50;
        1:
            _66 <= _51;
        2:
            _66 <= _52;
        3:
            _66 <= _53;
        4:
            _66 <= _54;
        5:
            _66 <= _55;
        6:
            _66 <= _56;
        7:
            _66 <= _57;
        8:
            _66 <= _58;
        9:
            _66 <= _59;
        10:
            _66 <= _60;
        11:
            _66 <= _61;
        12:
            _66 <= _62;
        13:
            _66 <= _63;
        14:
            _66 <= _64;
        default:
            _66 <= _65;
        endcase
    end
    assign _67 = { _34,
                   _66 };
    assign _68 = ~ _67;
    assign _69 = _48[19:16];
    always @* begin
        case (_69)
        0:
            _86 <= _50;
        1:
            _86 <= _51;
        2:
            _86 <= _52;
        3:
            _86 <= _53;
        4:
            _86 <= _54;
        5:
            _86 <= _55;
        6:
            _86 <= _56;
        7:
            _86 <= _57;
        8:
            _86 <= _58;
        9:
            _86 <= _59;
        10:
            _86 <= _60;
        11:
            _86 <= _61;
        12:
            _86 <= _62;
        13:
            _86 <= _63;
        14:
            _86 <= _64;
        default:
            _86 <= _65;
        endcase
    end
    assign _87 = { _34,
                   _86 };
    assign _88 = ~ _87;
    assign _89 = _48[15:12];
    always @* begin
        case (_89)
        0:
            _106 <= _50;
        1:
            _106 <= _51;
        2:
            _106 <= _52;
        3:
            _106 <= _53;
        4:
            _106 <= _54;
        5:
            _106 <= _55;
        6:
            _106 <= _56;
        7:
            _106 <= _57;
        8:
            _106 <= _58;
        9:
            _106 <= _59;
        10:
            _106 <= _60;
        11:
            _106 <= _61;
        12:
            _106 <= _62;
        13:
            _106 <= _63;
        14:
            _106 <= _64;
        default:
            _106 <= _65;
        endcase
    end
    assign _107 = { _34,
                    _106 };
    assign _108 = ~ _107;
    assign _109 = _48[11:8];
    always @* begin
        case (_109)
        0:
            _126 <= _50;
        1:
            _126 <= _51;
        2:
            _126 <= _52;
        3:
            _126 <= _53;
        4:
            _126 <= _54;
        5:
            _126 <= _55;
        6:
            _126 <= _56;
        7:
            _126 <= _57;
        8:
            _126 <= _58;
        9:
            _126 <= _59;
        10:
            _126 <= _60;
        11:
            _126 <= _61;
        12:
            _126 <= _62;
        13:
            _126 <= _63;
        14:
            _126 <= _64;
        default:
            _126 <= _65;
        endcase
    end
    assign _127 = { _34,
                    _126 };
    assign _128 = ~ _127;
    assign _129 = _48[7:4];
    always @* begin
        case (_129)
        0:
            _146 <= _50;
        1:
            _146 <= _51;
        2:
            _146 <= _52;
        3:
            _146 <= _53;
        4:
            _146 <= _54;
        5:
            _146 <= _55;
        6:
            _146 <= _56;
        7:
            _146 <= _57;
        8:
            _146 <= _58;
        9:
            _146 <= _59;
        10:
            _146 <= _60;
        11:
            _146 <= _61;
        12:
            _146 <= _62;
        13:
            _146 <= _63;
        14:
            _146 <= _64;
        default:
            _146 <= _65;
        endcase
    end
    assign _147 = { _34,
                    _146 };
    assign _148 = ~ _147;
    assign _48 = _47[23:0];
    assign _149 = _48[3:0];
    always @* begin
        case (_149)
        0:
            _166 <= _50;
        1:
            _166 <= _51;
        2:
            _166 <= _52;
        3:
            _166 <= _53;
        4:
            _166 <= _54;
        5:
            _166 <= _55;
        6:
            _166 <= _56;
        7:
            _166 <= _57;
        8:
            _166 <= _58;
        9:
            _166 <= _59;
        10:
            _166 <= _60;
        11:
            _166 <= _61;
        12:
            _166 <= _62;
        13:
            _166 <= _63;
        14:
            _166 <= _64;
        default:
            _166 <= _65;
        endcase
    end
    assign _167 = { _34,
                    _166 };
    assign _168 = ~ _167;
    assign _15 = sw;
    assign _45 = 22'b0000000000000000000000;
    assign _46 = { _45,
                   _15 };
    assign _33 = _31[0:0];
    assign _30 = 2'b11;
    assign _17 = key;
    assign _31 = _17 ^ _30;
    assign _32 = _31[1:1];
    assign _34 = _32 | _33;
    assign _43 = 32'b00000000000000000000000000000000;
    assign _40 = 8'b11111111;
    assign vdd = 1'b1;
    assign _37 = 8'b00000000;
    assign _171 = 8'b00000001;
    assign _172 = _39 + _171;
    assign _170 = _39 == _40;
    assign _173 = _170 ? _39 : _172;
    assign _18 = _173;
    always @(posedge _20) begin
        _39 <= _18;
    end
    assign _41 = _39 == _40;
    assign _42 = ~ _41;
    assign _20 = clock_50;
    assign _174 = 32'b00000000000000000000000000000001;
    assign _175 = _44 + _174;
    assign _21 = _175;
    always @(posedge _20) begin
        if (_42)
            _44 <= _43;
        else
            if (_34)
                _44 <= _21;
    end
    assign _47 = _44 ^ _46;
    assign _176 = _47[9:0];
    assign ledr = _176;
    assign hex0 = _168;
    assign hex1 = _148;
    assign hex2 = _128;
    assign hex3 = _108;
    assign hex4 = _88;
    assign hex5 = _68;
    assign gpio_o = _28;
    assign gpio_oe = _28;
    assign vga_r = _25;
    assign vga_g = _25;
    assign vga_b = _25;
    assign vga_hs = _23;
    assign vga_vs = _23;

endmodule
