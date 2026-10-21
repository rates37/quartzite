module de10_lite_top (
    sw,
    key,
    clock_50,
    clock2_50,
    clock_adc_10,
    dram_dq_i,
    g_sensor_int,
    g_sensor_sdo,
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
    dram_we_n,
    g_sensor_cs_n,
    g_sensor_sclk,
    g_sensor_sdi
);

    input [9:0] sw;
    input [1:0] key;
    input clock_50;
    input clock2_50;
    input clock_adc_10;
    input [15:0] dram_dq_i;
    input [1:0] g_sensor_int;
    input g_sensor_sdo;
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
    output g_sensor_cs_n;
    output g_sensor_sclk;
    output g_sensor_sdi;

    wire _37;
    wire [1:0] _42;
    wire [15:0] _43;
    wire [12:0] _50;
    wire [3:0] _53;
    wire [35:0] _56;
    wire [6:0] _93;
    wire [6:0] _92;
    wire [6:0] _91;
    wire [6:0] _90;
    wire [6:0] _89;
    wire [6:0] _88;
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
    wire [3:0] _77;
    reg [6:0] _94;
    wire [7:0] _95;
    wire [7:0] _96;
    wire [3:0] _97;
    reg [6:0] _114;
    wire [7:0] _115;
    wire [7:0] _116;
    wire [3:0] _117;
    reg [6:0] _134;
    wire [7:0] _135;
    wire [7:0] _136;
    wire [3:0] _137;
    reg [6:0] _154;
    wire [7:0] _155;
    wire [7:0] _156;
    wire [3:0] _157;
    reg [6:0] _174;
    wire [7:0] _175;
    wire [7:0] _176;
    wire [23:0] _76;
    wire [3:0] _177;
    reg [6:0] _194;
    wire [7:0] _195;
    wire [7:0] _196;
    wire [9:0] _29;
    wire [21:0] _73;
    wire [31:0] _74;
    wire _61;
    wire [1:0] _58;
    wire [1:0] _31;
    wire [1:0] _59;
    wire _60;
    wire _62;
    wire [31:0] _71;
    wire [7:0] _68;
    wire vdd;
    wire [7:0] _65;
    wire [7:0] _199;
    wire [7:0] _200;
    wire _198;
    wire [7:0] _201;
    wire [7:0] _32;
    reg [7:0] _67;
    wire _69;
    wire _70;
    wire _34;
    wire [31:0] _202;
    wire [31:0] _203;
    wire [31:0] _35;
    reg [31:0] _72;
    wire [31:0] _75;
    wire [9:0] _204;
    assign _37 = 1'b0;
    assign _42 = 2'b00;
    assign _43 = 16'b0000000000000000;
    assign _50 = 13'b0000000000000;
    assign _53 = 4'b0000;
    assign _56 = 36'b000000000000000000000000000000000000;
    assign _93 = 7'b1110001;
    assign _92 = 7'b1111001;
    assign _91 = 7'b1011110;
    assign _90 = 7'b0111001;
    assign _89 = 7'b1111100;
    assign _88 = 7'b1110111;
    assign _87 = 7'b1101111;
    assign _86 = 7'b1111111;
    assign _85 = 7'b0000111;
    assign _84 = 7'b1111101;
    assign _83 = 7'b1101101;
    assign _82 = 7'b1100110;
    assign _81 = 7'b1001111;
    assign _80 = 7'b1011011;
    assign _79 = 7'b0000110;
    assign _78 = 7'b0111111;
    assign _77 = _76[23:20];
    always @* begin
        case (_77)
        0:
            _94 <= _78;
        1:
            _94 <= _79;
        2:
            _94 <= _80;
        3:
            _94 <= _81;
        4:
            _94 <= _82;
        5:
            _94 <= _83;
        6:
            _94 <= _84;
        7:
            _94 <= _85;
        8:
            _94 <= _86;
        9:
            _94 <= _87;
        10:
            _94 <= _88;
        11:
            _94 <= _89;
        12:
            _94 <= _90;
        13:
            _94 <= _91;
        14:
            _94 <= _92;
        default:
            _94 <= _93;
        endcase
    end
    assign _95 = { _62,
                   _94 };
    assign _96 = ~ _95;
    assign _97 = _76[19:16];
    always @* begin
        case (_97)
        0:
            _114 <= _78;
        1:
            _114 <= _79;
        2:
            _114 <= _80;
        3:
            _114 <= _81;
        4:
            _114 <= _82;
        5:
            _114 <= _83;
        6:
            _114 <= _84;
        7:
            _114 <= _85;
        8:
            _114 <= _86;
        9:
            _114 <= _87;
        10:
            _114 <= _88;
        11:
            _114 <= _89;
        12:
            _114 <= _90;
        13:
            _114 <= _91;
        14:
            _114 <= _92;
        default:
            _114 <= _93;
        endcase
    end
    assign _115 = { _62,
                    _114 };
    assign _116 = ~ _115;
    assign _117 = _76[15:12];
    always @* begin
        case (_117)
        0:
            _134 <= _78;
        1:
            _134 <= _79;
        2:
            _134 <= _80;
        3:
            _134 <= _81;
        4:
            _134 <= _82;
        5:
            _134 <= _83;
        6:
            _134 <= _84;
        7:
            _134 <= _85;
        8:
            _134 <= _86;
        9:
            _134 <= _87;
        10:
            _134 <= _88;
        11:
            _134 <= _89;
        12:
            _134 <= _90;
        13:
            _134 <= _91;
        14:
            _134 <= _92;
        default:
            _134 <= _93;
        endcase
    end
    assign _135 = { _62,
                    _134 };
    assign _136 = ~ _135;
    assign _137 = _76[11:8];
    always @* begin
        case (_137)
        0:
            _154 <= _78;
        1:
            _154 <= _79;
        2:
            _154 <= _80;
        3:
            _154 <= _81;
        4:
            _154 <= _82;
        5:
            _154 <= _83;
        6:
            _154 <= _84;
        7:
            _154 <= _85;
        8:
            _154 <= _86;
        9:
            _154 <= _87;
        10:
            _154 <= _88;
        11:
            _154 <= _89;
        12:
            _154 <= _90;
        13:
            _154 <= _91;
        14:
            _154 <= _92;
        default:
            _154 <= _93;
        endcase
    end
    assign _155 = { _62,
                    _154 };
    assign _156 = ~ _155;
    assign _157 = _76[7:4];
    always @* begin
        case (_157)
        0:
            _174 <= _78;
        1:
            _174 <= _79;
        2:
            _174 <= _80;
        3:
            _174 <= _81;
        4:
            _174 <= _82;
        5:
            _174 <= _83;
        6:
            _174 <= _84;
        7:
            _174 <= _85;
        8:
            _174 <= _86;
        9:
            _174 <= _87;
        10:
            _174 <= _88;
        11:
            _174 <= _89;
        12:
            _174 <= _90;
        13:
            _174 <= _91;
        14:
            _174 <= _92;
        default:
            _174 <= _93;
        endcase
    end
    assign _175 = { _62,
                    _174 };
    assign _176 = ~ _175;
    assign _76 = _75[23:0];
    assign _177 = _76[3:0];
    always @* begin
        case (_177)
        0:
            _194 <= _78;
        1:
            _194 <= _79;
        2:
            _194 <= _80;
        3:
            _194 <= _81;
        4:
            _194 <= _82;
        5:
            _194 <= _83;
        6:
            _194 <= _84;
        7:
            _194 <= _85;
        8:
            _194 <= _86;
        9:
            _194 <= _87;
        10:
            _194 <= _88;
        11:
            _194 <= _89;
        12:
            _194 <= _90;
        13:
            _194 <= _91;
        14:
            _194 <= _92;
        default:
            _194 <= _93;
        endcase
    end
    assign _195 = { _62,
                    _194 };
    assign _196 = ~ _195;
    assign _29 = sw;
    assign _73 = 22'b0000000000000000000000;
    assign _74 = { _73,
                   _29 };
    assign _61 = _59[0:0];
    assign _58 = 2'b11;
    assign _31 = key;
    assign _59 = _31 ^ _58;
    assign _60 = _59[1:1];
    assign _62 = _60 | _61;
    assign _71 = 32'b00000000000000000000000000000000;
    assign _68 = 8'b11111111;
    assign vdd = 1'b1;
    assign _65 = 8'b00000000;
    assign _199 = 8'b00000001;
    assign _200 = _67 + _199;
    assign _198 = _67 == _68;
    assign _201 = _198 ? _67 : _200;
    assign _32 = _201;
    always @(posedge _34) begin
        _67 <= _32;
    end
    assign _69 = _67 == _68;
    assign _70 = ~ _69;
    assign _34 = clock_50;
    assign _202 = 32'b00000000000000000000000000000001;
    assign _203 = _72 + _202;
    assign _35 = _203;
    always @(posedge _34) begin
        if (_70)
            _72 <= _71;
        else
            if (_62)
                _72 <= _35;
    end
    assign _75 = _72 ^ _74;
    assign _204 = _75[9:0];
    assign ledr = _204;
    assign hex0 = _196;
    assign hex1 = _176;
    assign hex2 = _156;
    assign hex3 = _136;
    assign hex4 = _116;
    assign hex5 = _96;
    assign gpio_o = _56;
    assign gpio_oe = _56;
    assign vga_r = _53;
    assign vga_g = _53;
    assign vga_b = _53;
    assign vga_hs = _37;
    assign vga_vs = _37;
    assign dram_addr = _50;
    assign dram_ba = _42;
    assign dram_cas_n = _37;
    assign dram_cke = _37;
    assign dram_clk = _37;
    assign dram_cs_n = _37;
    assign dram_dq_o = _43;
    assign dram_dq_oe = _43;
    assign dram_dqm = _42;
    assign dram_ras_n = _37;
    assign dram_we_n = _37;
    assign g_sensor_cs_n = _37;
    assign g_sensor_sclk = _37;
    assign g_sensor_sdi = _37;

endmodule
