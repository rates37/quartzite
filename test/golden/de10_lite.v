module de10_lite_top (
    sw,
    key,
    clock_50,
    arduino_io_i,
    arduino_reset_n,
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
    g_sensor_sdi,
    arduino_io_o,
    arduino_io_oe
);

    input [9:0] sw;
    input [1:0] key;
    input clock_50;
    input [15:0] arduino_io_i;
    input arduino_reset_n;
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
    output [15:0] arduino_io_o;
    output [15:0] arduino_io_oe;

    wire [15:0] _39;
    wire _41;
    wire [1:0] _46;
    wire [12:0] _54;
    wire [3:0] _57;
    wire [35:0] _60;
    wire [6:0] _97;
    wire [6:0] _96;
    wire [6:0] _95;
    wire [6:0] _94;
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
    wire [3:0] _81;
    reg [6:0] _98;
    wire [7:0] _99;
    wire [7:0] _100;
    wire [3:0] _101;
    reg [6:0] _118;
    wire [7:0] _119;
    wire [7:0] _120;
    wire [3:0] _121;
    reg [6:0] _138;
    wire [7:0] _139;
    wire [7:0] _140;
    wire [3:0] _141;
    reg [6:0] _158;
    wire [7:0] _159;
    wire [7:0] _160;
    wire [3:0] _161;
    reg [6:0] _178;
    wire [7:0] _179;
    wire [7:0] _180;
    wire [23:0] _80;
    wire [3:0] _181;
    reg [6:0] _198;
    wire [7:0] _199;
    wire [7:0] _200;
    wire [9:0] _31;
    wire [21:0] _77;
    wire [31:0] _78;
    wire _65;
    wire [1:0] _62;
    wire [1:0] _33;
    wire [1:0] _63;
    wire _64;
    wire _66;
    wire [31:0] _75;
    wire [7:0] _72;
    wire vdd;
    wire [7:0] _69;
    wire [7:0] _203;
    wire [7:0] _204;
    wire _202;
    wire [7:0] _205;
    wire [7:0] _34;
    reg [7:0] _71;
    wire _73;
    wire _74;
    wire _36;
    wire [31:0] _206;
    wire [31:0] _207;
    wire [31:0] _37;
    reg [31:0] _76;
    wire [31:0] _79;
    wire [9:0] _208;
    assign _39 = 16'b0000000000000000;
    assign _41 = 1'b0;
    assign _46 = 2'b00;
    assign _54 = 13'b0000000000000;
    assign _57 = 4'b0000;
    assign _60 = 36'b000000000000000000000000000000000000;
    assign _97 = 7'b1110001;
    assign _96 = 7'b1111001;
    assign _95 = 7'b1011110;
    assign _94 = 7'b0111001;
    assign _93 = 7'b1111100;
    assign _92 = 7'b1110111;
    assign _91 = 7'b1101111;
    assign _90 = 7'b1111111;
    assign _89 = 7'b0000111;
    assign _88 = 7'b1111101;
    assign _87 = 7'b1101101;
    assign _86 = 7'b1100110;
    assign _85 = 7'b1001111;
    assign _84 = 7'b1011011;
    assign _83 = 7'b0000110;
    assign _82 = 7'b0111111;
    assign _81 = _80[23:20];
    always @* begin
        case (_81)
        0:
            _98 <= _82;
        1:
            _98 <= _83;
        2:
            _98 <= _84;
        3:
            _98 <= _85;
        4:
            _98 <= _86;
        5:
            _98 <= _87;
        6:
            _98 <= _88;
        7:
            _98 <= _89;
        8:
            _98 <= _90;
        9:
            _98 <= _91;
        10:
            _98 <= _92;
        11:
            _98 <= _93;
        12:
            _98 <= _94;
        13:
            _98 <= _95;
        14:
            _98 <= _96;
        default:
            _98 <= _97;
        endcase
    end
    assign _99 = { _66,
                   _98 };
    assign _100 = ~ _99;
    assign _101 = _80[19:16];
    always @* begin
        case (_101)
        0:
            _118 <= _82;
        1:
            _118 <= _83;
        2:
            _118 <= _84;
        3:
            _118 <= _85;
        4:
            _118 <= _86;
        5:
            _118 <= _87;
        6:
            _118 <= _88;
        7:
            _118 <= _89;
        8:
            _118 <= _90;
        9:
            _118 <= _91;
        10:
            _118 <= _92;
        11:
            _118 <= _93;
        12:
            _118 <= _94;
        13:
            _118 <= _95;
        14:
            _118 <= _96;
        default:
            _118 <= _97;
        endcase
    end
    assign _119 = { _66,
                    _118 };
    assign _120 = ~ _119;
    assign _121 = _80[15:12];
    always @* begin
        case (_121)
        0:
            _138 <= _82;
        1:
            _138 <= _83;
        2:
            _138 <= _84;
        3:
            _138 <= _85;
        4:
            _138 <= _86;
        5:
            _138 <= _87;
        6:
            _138 <= _88;
        7:
            _138 <= _89;
        8:
            _138 <= _90;
        9:
            _138 <= _91;
        10:
            _138 <= _92;
        11:
            _138 <= _93;
        12:
            _138 <= _94;
        13:
            _138 <= _95;
        14:
            _138 <= _96;
        default:
            _138 <= _97;
        endcase
    end
    assign _139 = { _66,
                    _138 };
    assign _140 = ~ _139;
    assign _141 = _80[11:8];
    always @* begin
        case (_141)
        0:
            _158 <= _82;
        1:
            _158 <= _83;
        2:
            _158 <= _84;
        3:
            _158 <= _85;
        4:
            _158 <= _86;
        5:
            _158 <= _87;
        6:
            _158 <= _88;
        7:
            _158 <= _89;
        8:
            _158 <= _90;
        9:
            _158 <= _91;
        10:
            _158 <= _92;
        11:
            _158 <= _93;
        12:
            _158 <= _94;
        13:
            _158 <= _95;
        14:
            _158 <= _96;
        default:
            _158 <= _97;
        endcase
    end
    assign _159 = { _66,
                    _158 };
    assign _160 = ~ _159;
    assign _161 = _80[7:4];
    always @* begin
        case (_161)
        0:
            _178 <= _82;
        1:
            _178 <= _83;
        2:
            _178 <= _84;
        3:
            _178 <= _85;
        4:
            _178 <= _86;
        5:
            _178 <= _87;
        6:
            _178 <= _88;
        7:
            _178 <= _89;
        8:
            _178 <= _90;
        9:
            _178 <= _91;
        10:
            _178 <= _92;
        11:
            _178 <= _93;
        12:
            _178 <= _94;
        13:
            _178 <= _95;
        14:
            _178 <= _96;
        default:
            _178 <= _97;
        endcase
    end
    assign _179 = { _66,
                    _178 };
    assign _180 = ~ _179;
    assign _80 = _79[23:0];
    assign _181 = _80[3:0];
    always @* begin
        case (_181)
        0:
            _198 <= _82;
        1:
            _198 <= _83;
        2:
            _198 <= _84;
        3:
            _198 <= _85;
        4:
            _198 <= _86;
        5:
            _198 <= _87;
        6:
            _198 <= _88;
        7:
            _198 <= _89;
        8:
            _198 <= _90;
        9:
            _198 <= _91;
        10:
            _198 <= _92;
        11:
            _198 <= _93;
        12:
            _198 <= _94;
        13:
            _198 <= _95;
        14:
            _198 <= _96;
        default:
            _198 <= _97;
        endcase
    end
    assign _199 = { _66,
                    _198 };
    assign _200 = ~ _199;
    assign _31 = sw;
    assign _77 = 22'b0000000000000000000000;
    assign _78 = { _77,
                   _31 };
    assign _65 = _63[0:0];
    assign _62 = 2'b11;
    assign _33 = key;
    assign _63 = _33 ^ _62;
    assign _64 = _63[1:1];
    assign _66 = _64 | _65;
    assign _75 = 32'b00000000000000000000000000000000;
    assign _72 = 8'b11111111;
    assign vdd = 1'b1;
    assign _69 = 8'b00000000;
    assign _203 = 8'b00000001;
    assign _204 = _71 + _203;
    assign _202 = _71 == _72;
    assign _205 = _202 ? _71 : _204;
    assign _34 = _205;
    always @(posedge _36) begin
        _71 <= _34;
    end
    assign _73 = _71 == _72;
    assign _74 = ~ _73;
    assign _36 = clock_50;
    assign _206 = 32'b00000000000000000000000000000001;
    assign _207 = _76 + _206;
    assign _37 = _207;
    always @(posedge _36) begin
        if (_74)
            _76 <= _75;
        else
            if (_66)
                _76 <= _37;
    end
    assign _79 = _76 ^ _78;
    assign _208 = _79[9:0];
    assign ledr = _208;
    assign hex0 = _200;
    assign hex1 = _180;
    assign hex2 = _160;
    assign hex3 = _140;
    assign hex4 = _120;
    assign hex5 = _100;
    assign gpio_o = _60;
    assign gpio_oe = _60;
    assign vga_r = _57;
    assign vga_g = _57;
    assign vga_b = _57;
    assign vga_hs = _41;
    assign vga_vs = _41;
    assign dram_addr = _54;
    assign dram_ba = _46;
    assign dram_cas_n = _41;
    assign dram_cke = _41;
    assign dram_clk = _41;
    assign dram_cs_n = _41;
    assign dram_dq_o = _39;
    assign dram_dq_oe = _39;
    assign dram_dqm = _46;
    assign dram_ras_n = _41;
    assign dram_we_n = _41;
    assign g_sensor_cs_n = _41;
    assign g_sensor_sclk = _41;
    assign g_sensor_sdi = _41;
    assign arduino_io_o = _39;
    assign arduino_io_oe = _39;

endmodule
