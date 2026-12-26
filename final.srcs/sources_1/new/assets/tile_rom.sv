`timescale 1ns / 1ps
// tile_rom.sv -- Tile pixel ROM: 16 tile IDs x 32x32 seamless pixels (RGB444)
// Default ADDR_BITS=14 -> {tile_id[3:0], y[4:0], x[4:0]}, synchronous read.
module tile_rom #(
    parameter int unsigned ADDR_BITS = 14,
    parameter string       FILE      = "tile_rom.mem"
)(
    input  wire                 clk,
    input  wire                 en,
    input  wire [ADDR_BITS-1:0] addr,
    output reg  [11:0]          rgb
);
    (* ram_style = "block" *) reg [11:0] mem [0:(1<<ADDR_BITS)-1];
    initial $readmemh(FILE, mem);
    always @(posedge clk) if (en) rgb <= mem[addr];
endmodule
