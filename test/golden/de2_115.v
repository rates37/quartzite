module de2_115_top (
    sw,
    key,
    clock_50,
    clock2_50,
    clock3_50,
    dram_dq_i,
    gpio_i,
    sram_dq_i,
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
    vga_sync_n,
    sram_addr,
    sram_dq_o,
    sram_dq_oe,
    sram_ce_n,
    sram_oe_n,
    sram_we_n,
    sram_ub_n,
    sram_lb_n,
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

    input [17:0] sw;
    input [3:0] key;
    input clock_50;
    input clock2_50;
    input clock3_50;
    input [31:0] dram_dq_i;
    input [35:0] gpio_i;
    input [15:0] sram_dq_i;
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
    output [19:0] sram_addr;
    output [15:0] sram_dq_o;
    output [15:0] sram_dq_oe;
    output sram_ce_n;
    output sram_oe_n;
    output sram_we_n;
    output sram_ub_n;
    output sram_lb_n;
    output [12:0] dram_addr;
    output [1:0] dram_ba;
    output dram_cas_n;
    output dram_cke;
    output dram_clk;
    output dram_cs_n;
    output [31:0] dram_dq_o;
    output [31:0] dram_dq_oe;
    output [3:0] dram_dqm;
    output dram_ras_n;
    output dram_we_n;

    wire _48;
    wire [3:0] _50;
    wire [31:0] _51;
    wire [1:0] _57;
    wire [12:0] _58;
    wire [15:0] _64;
    wire [19:0] _66;
    wire [7:0] _72;
    wire [35:0] _75;
    wire [8:0] _77;
    wire [6:0] _116;
    wire [6:0] _115;
    wire [6:0] _114;
    wire [6:0] _113;
    wire [6:0] _112;
    wire [6:0] _111;
    wire [6:0] _110;
    wire [6:0] _109;
    wire [6:0] _108;
    wire [6:0] _107;
    wire [6:0] _106;
    wire [6:0] _105;
    wire [6:0] _104;
    wire [6:0] _103;
    wire [6:0] _102;
    wire [6:0] _101;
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
    wire [3:0] _214;
    reg [6:0] _231;
    wire [6:0] _232;
    wire [3:0] _233;
    reg [6:0] _250;
    wire [6:0] _251;
    wire [17:0] _40;
    wire [13:0] _97;
    wire [31:0] _98;
    wire _94;
    wire _92;
    wire _90;
    wire [3:0] _87;
    wire [3:0] _42;
    wire [3:0] _88;
    wire _89;
    wire _91;
    wire _93;
    wire _95;
    wire [7:0] _83;
    wire vdd;
    wire [7:0] _254;
    wire [7:0] _255;
    wire _253;
    wire [7:0] _256;
    wire [7:0] _43;
    reg [7:0] _82;
    wire _84;
    wire _85;
    wire _45;
    wire [31:0] _257;
    wire [31:0] _258;
    wire [31:0] _46;
    reg [31:0] _96;
    wire [31:0] _99;
    wire [17:0] _259;
    assign _48 = 1'b0;
    assign _50 = 4'b0000;
    assign _51 = 32'b00000000000000000000000000000000;
    assign _57 = 2'b00;
    assign _58 = 13'b0000000000000;
    assign _64 = 16'b0000000000000000;
    assign _66 = 20'b00000000000000000000;
    assign _72 = 8'b00000000;
    assign _75 = 36'b000000000000000000000000000000000000;
    assign _77 = 9'b000000000;
    assign _116 = 7'b1110001;
    assign _115 = 7'b1111001;
    assign _114 = 7'b1011110;
    assign _113 = 7'b0111001;
    assign _112 = 7'b1111100;
    assign _111 = 7'b1110111;
    assign _110 = 7'b1101111;
    assign _109 = 7'b1111111;
    assign _108 = 7'b0000111;
    assign _107 = 7'b1111101;
    assign _106 = 7'b1101101;
    assign _105 = 7'b1100110;
    assign _104 = 7'b1001111;
    assign _103 = 7'b1011011;
    assign _102 = 7'b0000110;
    assign _101 = 7'b0111111;
    assign _100 = _99[31:28];
    always @* begin
        case (_100)
        0:
            _117 <= _101;
        1:
            _117 <= _102;
        2:
            _117 <= _103;
        3:
            _117 <= _104;
        4:
            _117 <= _105;
        5:
            _117 <= _106;
        6:
            _117 <= _107;
        7:
            _117 <= _108;
        8:
            _117 <= _109;
        9:
            _117 <= _110;
        10:
            _117 <= _111;
        11:
            _117 <= _112;
        12:
            _117 <= _113;
        13:
            _117 <= _114;
        14:
            _117 <= _115;
        default:
            _117 <= _116;
        endcase
    end
    assign _118 = ~ _117;
    assign _119 = _99[27:24];
    always @* begin
        case (_119)
        0:
            _136 <= _101;
        1:
            _136 <= _102;
        2:
            _136 <= _103;
        3:
            _136 <= _104;
        4:
            _136 <= _105;
        5:
            _136 <= _106;
        6:
            _136 <= _107;
        7:
            _136 <= _108;
        8:
            _136 <= _109;
        9:
            _136 <= _110;
        10:
            _136 <= _111;
        11:
            _136 <= _112;
        12:
            _136 <= _113;
        13:
            _136 <= _114;
        14:
            _136 <= _115;
        default:
            _136 <= _116;
        endcase
    end
    assign _137 = ~ _136;
    assign _138 = _99[23:20];
    always @* begin
        case (_138)
        0:
            _155 <= _101;
        1:
            _155 <= _102;
        2:
            _155 <= _103;
        3:
            _155 <= _104;
        4:
            _155 <= _105;
        5:
            _155 <= _106;
        6:
            _155 <= _107;
        7:
            _155 <= _108;
        8:
            _155 <= _109;
        9:
            _155 <= _110;
        10:
            _155 <= _111;
        11:
            _155 <= _112;
        12:
            _155 <= _113;
        13:
            _155 <= _114;
        14:
            _155 <= _115;
        default:
            _155 <= _116;
        endcase
    end
    assign _156 = ~ _155;
    assign _157 = _99[19:16];
    always @* begin
        case (_157)
        0:
            _174 <= _101;
        1:
            _174 <= _102;
        2:
            _174 <= _103;
        3:
            _174 <= _104;
        4:
            _174 <= _105;
        5:
            _174 <= _106;
        6:
            _174 <= _107;
        7:
            _174 <= _108;
        8:
            _174 <= _109;
        9:
            _174 <= _110;
        10:
            _174 <= _111;
        11:
            _174 <= _112;
        12:
            _174 <= _113;
        13:
            _174 <= _114;
        14:
            _174 <= _115;
        default:
            _174 <= _116;
        endcase
    end
    assign _175 = ~ _174;
    assign _176 = _99[15:12];
    always @* begin
        case (_176)
        0:
            _193 <= _101;
        1:
            _193 <= _102;
        2:
            _193 <= _103;
        3:
            _193 <= _104;
        4:
            _193 <= _105;
        5:
            _193 <= _106;
        6:
            _193 <= _107;
        7:
            _193 <= _108;
        8:
            _193 <= _109;
        9:
            _193 <= _110;
        10:
            _193 <= _111;
        11:
            _193 <= _112;
        12:
            _193 <= _113;
        13:
            _193 <= _114;
        14:
            _193 <= _115;
        default:
            _193 <= _116;
        endcase
    end
    assign _194 = ~ _193;
    assign _195 = _99[11:8];
    always @* begin
        case (_195)
        0:
            _212 <= _101;
        1:
            _212 <= _102;
        2:
            _212 <= _103;
        3:
            _212 <= _104;
        4:
            _212 <= _105;
        5:
            _212 <= _106;
        6:
            _212 <= _107;
        7:
            _212 <= _108;
        8:
            _212 <= _109;
        9:
            _212 <= _110;
        10:
            _212 <= _111;
        11:
            _212 <= _112;
        12:
            _212 <= _113;
        13:
            _212 <= _114;
        14:
            _212 <= _115;
        default:
            _212 <= _116;
        endcase
    end
    assign _213 = ~ _212;
    assign _214 = _99[7:4];
    always @* begin
        case (_214)
        0:
            _231 <= _101;
        1:
            _231 <= _102;
        2:
            _231 <= _103;
        3:
            _231 <= _104;
        4:
            _231 <= _105;
        5:
            _231 <= _106;
        6:
            _231 <= _107;
        7:
            _231 <= _108;
        8:
            _231 <= _109;
        9:
            _231 <= _110;
        10:
            _231 <= _111;
        11:
            _231 <= _112;
        12:
            _231 <= _113;
        13:
            _231 <= _114;
        14:
            _231 <= _115;
        default:
            _231 <= _116;
        endcase
    end
    assign _232 = ~ _231;
    assign _233 = _99[3:0];
    always @* begin
        case (_233)
        0:
            _250 <= _101;
        1:
            _250 <= _102;
        2:
            _250 <= _103;
        3:
            _250 <= _104;
        4:
            _250 <= _105;
        5:
            _250 <= _106;
        6:
            _250 <= _107;
        7:
            _250 <= _108;
        8:
            _250 <= _109;
        9:
            _250 <= _110;
        10:
            _250 <= _111;
        11:
            _250 <= _112;
        12:
            _250 <= _113;
        13:
            _250 <= _114;
        14:
            _250 <= _115;
        default:
            _250 <= _116;
        endcase
    end
    assign _251 = ~ _250;
    assign _40 = sw;
    assign _97 = 14'b00000000000000;
    assign _98 = { _97,
                   _40 };
    assign _94 = _88[0:0];
    assign _92 = _88[1:1];
    assign _90 = _88[2:2];
    assign _87 = 4'b1111;
    assign _42 = key;
    assign _88 = _42 ^ _87;
    assign _89 = _88[3:3];
    assign _91 = _89 | _90;
    assign _93 = _91 | _92;
    assign _95 = _93 | _94;
    assign _83 = 8'b11111111;
    assign vdd = 1'b1;
    assign _254 = 8'b00000001;
    assign _255 = _82 + _254;
    assign _253 = _82 == _83;
    assign _256 = _253 ? _82 : _255;
    assign _43 = _256;
    always @(posedge _45) begin
        _82 <= _43;
    end
    assign _84 = _82 == _83;
    assign _85 = ~ _84;
    assign _45 = clock_50;
    assign _257 = 32'b00000000000000000000000000000001;
    assign _258 = _96 + _257;
    assign _46 = _258;
    always @(posedge _45) begin
        if (_85)
            _96 <= _51;
        else
            if (_95)
                _96 <= _46;
    end
    assign _99 = _96 ^ _98;
    assign _259 = _99[17:0];
    assign ledr = _259;
    assign hex0 = _251;
    assign hex1 = _232;
    assign hex2 = _213;
    assign hex3 = _194;
    assign hex4 = _175;
    assign hex5 = _156;
    assign hex6 = _137;
    assign hex7 = _118;
    assign ledg = _77;
    assign gpio_o = _75;
    assign gpio_oe = _75;
    assign vga_r = _72;
    assign vga_g = _72;
    assign vga_b = _72;
    assign vga_hs = _48;
    assign vga_vs = _48;
    assign vga_clk = _48;
    assign vga_blank_n = _48;
    assign vga_sync_n = _48;
    assign sram_addr = _66;
    assign sram_dq_o = _64;
    assign sram_dq_oe = _64;
    assign sram_ce_n = _48;
    assign sram_oe_n = _48;
    assign sram_we_n = _48;
    assign sram_ub_n = _48;
    assign sram_lb_n = _48;
    assign dram_addr = _58;
    assign dram_ba = _57;
    assign dram_cas_n = _48;
    assign dram_cke = _48;
    assign dram_clk = _48;
    assign dram_cs_n = _48;
    assign dram_dq_o = _51;
    assign dram_dq_oe = _51;
    assign dram_dqm = _50;
    assign dram_ras_n = _48;
    assign dram_we_n = _48;

endmodule
