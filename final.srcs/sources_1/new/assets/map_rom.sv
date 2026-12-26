`timescale 1ns / 1ps
// map_rom.sv -- Lossless Split Dual-Port Map ROM (3.0 RAMB36E1, down from 4.0)
//   - mem_lo : 16384 x 4-bit (rows 0..127)   = 2 RAMB36E1
//   - mem_hi :  8192 x 4-bit (rows 128..191) = 1 RAMB36E1
// Rows 192..255 are strictly zero. Preserves exact 1-cycle latency.
module map_rom #(
    parameter ADDR_BITS = 15,
    parameter FILE      = "map_tiles.mem"
)(
    input  wire                 clk,
    input  wire                 en,
    input  wire [ADDR_BITS-1:0] addr,
    output wire [3:0]           tile_id,
    input  wire [ADDR_BITS-1:0] addr_b,
    output wire [3:0]           tile_id_b
);
    (* ram_style = "block" *) reg [3:0] mem_lo [0:16383];
    (* ram_style = "block" *) reg [3:0] mem_hi [0:8191];

    initial begin
        $readmemh("map_tiles_lo.mem", mem_lo);
        $readmemh("map_tiles_hi.mem", mem_hi);
    end

    reg [3:0] a_lo_r, a_hi_r, b_lo_r, b_hi_r;
    reg       a_hi_sel_r, b_hi_sel_r, a_zero_r, b_zero_r;

    always @(posedge clk) if (en) begin
        a_lo_r     <= mem_lo[addr[13:0]];
        a_hi_r     <= mem_hi[addr[12:0]];
        a_hi_sel_r <= addr[14];
        a_zero_r   <= addr[14] && addr[13];

        b_lo_r     <= mem_lo[addr_b[13:0]];
        b_hi_r     <= mem_hi[addr_b[12:0]];
        b_hi_sel_r <= addr_b[14];
        b_zero_r   <= addr_b[14] && addr_b[13];
    end

    assign tile_id   = a_zero_r ? 4'd0 : (a_hi_sel_r ? a_hi_r : a_lo_r);
    assign tile_id_b = b_zero_r ? 4'd0 : (b_hi_sel_r ? b_hi_r : b_lo_r);
endmodule
