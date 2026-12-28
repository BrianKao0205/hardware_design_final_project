// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : map_tile_rom
// File    : final.srcs/sources_1/new/assets/map_tile_rom.sv
// Author  : 高全懋 / 蘇昱亘 (Group 13)
// Desc    : Lossless Split Dual-Port Block RAM (3.0 RAMB36E1, down from 4.0):
//           - mem_lo : 16384 x 4-bit (rows 0..127)   = 2 RAMB36E1
//           - mem_hi :  8192 x 4-bit (rows 128..191) = 1 RAMB36E1
//           Rows 192..255 in map_tiles.mem are strictly zero (returns 4'd0).
//           Preserves exact 1-cycle synchronous latency on both ports.
// ============================================================================
`timescale 1ns / 1ps

module map_tile_rom #(
  parameter int unsigned ADDR_BITS = 15,
  parameter string       FILE      = "map_tiles.mem"
)(
  input  logic                 clk,
  input  logic                 ce,
  // Synchronous Port A
  input  logic [ADDR_BITS-1:0] addr_a,
  output logic [3:0]           tile_a,
  // Synchronous Port B
  input  logic [ADDR_BITS-1:0] addr_b,
  output logic [3:0]           tile_b
);

  (* ram_style = "block" *) logic [3:0] mem_lo [0:16383]; // 2.0 RAMB36E1
  (* ram_style = "block" *) logic [3:0] mem_hi [0:8191];  // 1.0 RAMB36E1

  initial begin
    $readmemh("map_tiles_lo.mem", mem_lo);
    $readmemh("map_tiles_hi.mem", mem_hi);
  end

  logic [3:0] a_lo_r, a_hi_r, b_lo_r, b_hi_r;
  logic       a_hi_sel_r, b_hi_sel_r, a_zero_r, b_zero_r;

  always_ff @(posedge clk) begin
    if (ce) begin
      a_lo_r     <= mem_lo[addr_a[13:0]];
      a_hi_r     <= mem_hi[addr_a[12:0]];
      a_hi_sel_r <= addr_a[14];
      a_zero_r   <= addr_a[14] && addr_a[13];

      b_lo_r     <= mem_lo[addr_b[13:0]];
      b_hi_r     <= mem_hi[addr_b[12:0]];
      b_hi_sel_r <= addr_b[14];
      b_zero_r   <= addr_b[14] && addr_b[13];
    end
  end

  assign tile_a = a_zero_r ? 4'd0 : (a_hi_sel_r ? a_hi_r : a_lo_r);
  assign tile_b = b_zero_r ? 4'd0 : (b_hi_sel_r ? b_hi_r : b_lo_r);

endmodule : map_tile_rom
