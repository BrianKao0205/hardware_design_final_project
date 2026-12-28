`timescale 1ns / 1ps
// tile_rom.sv -- Lossless Split Tile Pixel ROM (5.0 BRAM, down from 6.0)
// Only tile IDs 0..12 exist in map_tiles.mem (13 x 1024 = 13312 entries):
//   - mem_8_rg [0:8191] (8b) + mem_8_b [0:8191] (4b) : tiles 0..7  = 3.0 BRAM
//   - mem_4_rg [0:4095] (8b) + mem_4_b [0:4095] (4b) : tiles 8..11 = 1.5 BRAM
//   - mem_1    [0:1023] (12b)                        : tile 12     = 0.5 BRAM
// Preserves exact 1-cycle synchronous read latency.
module tile_rom #(
    parameter int unsigned ADDR_BITS = 14,
    parameter string       FILE      = "tile_rom.mem"
)(
    input  wire                 clk,
    input  wire                 en,
    input  wire [ADDR_BITS-1:0] addr,
    output wire [11:0]          rgb
);
    (* ram_style = "block" *) reg [7:0]  mem_8_rg [0:8191];
    (* ram_style = "block" *) reg [3:0]  mem_8_b  [0:8191];
    (* ram_style = "block" *) reg [7:0]  mem_4_rg [0:4095];
    (* ram_style = "block" *) reg [3:0]  mem_4_b  [0:4095];
    (* ram_style = "block" *) reg [11:0] mem_1    [0:1023];

    initial begin
        $readmemh("tile_rom_8_rg.mem", mem_8_rg);
        $readmemh("tile_rom_8_b.mem",  mem_8_b);
        $readmemh("tile_rom_4_rg.mem", mem_4_rg);
        $readmemh("tile_rom_4_b.mem",  mem_4_b);
        $readmemh("tile_rom_1.mem",    mem_1);
    end

    reg [7:0]  d8_rg_r, d4_rg_r;
    reg [3:0]  d8_b_r,  d4_b_r;
    reg [11:0] d1_r;
    reg [1:0]  bank_r; // 0=tiles 0..7, 1=tiles 8..11, 2=tile 12, 3=unused (0)

    always @(posedge clk) if (en) begin
        d8_rg_r <= mem_8_rg[addr[12:0]];
        d8_b_r  <= mem_8_b [addr[12:0]];
        d4_rg_r <= mem_4_rg[addr[11:0]];
        d4_b_r  <= mem_4_b [addr[11:0]];
        d1_r    <= mem_1   [addr[9:0]];
        if (!addr[13])               bank_r <= 2'd0;
        else if (!addr[12])          bank_r <= 2'd1;
        else if (addr[11:10] == 2'd0) bank_r <= 2'd2;
        else                         bank_r <= 2'd3;
    end

    assign rgb = (bank_r == 2'd0) ? {d8_rg_r, d8_b_r} :
                 (bank_r == 2'd1) ? {d4_rg_r, d4_b_r} :
                 (bank_r == 2'd2) ? d1_r : 12'h000;
endmodule
