// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : sprite_rom
// File    : final.srcs/sources_1/new/assets/sprite_rom.sv
// Author  : 蘇昱亘 (Group 13)
// Desc    : 2-Stage pix_en-Gated HD BRAM Sprite ROM (34 RAMB36E1 total):
//           - 16+8+4+2 = 30 slots of 64x64 8-bit indexed sprites (mode 0)
//             * 0..8   : 王廷基 (9 poses, pal 0)
//             * 9..17  : 楊舜仁 v3 (9 poses, pal 1)
//             * 18..19 : 高為元防禦塔 (Idle/Atk, pal 2)
//             * 20..21 : 微積分導論凱薩 Boss / 先鋒 (Idle/Slam, pal 3)
//             * 22..25 : 主堡選項 3「辭呈護盾」水晶塔 128x128 Normal (pal 4)
//             * 26..29 : 主堡選項 3「辭呈護盾」水晶塔 128x128 Critical (pal 4)
//           - 1 RAMB36E1 shared palette ROM (5 x 256 RGB444, idx 0 = transp)
//           - 2+1 = 3 RAMB36E1 direct 12-bit RGB444 32x32 minions (mode 1)
//             * 0..3   : 王俊堯 1P (Idle/Walk/Ranged/Suit Cannon)
//             * 4..7   : 韓永楷 2P (Idle/Walk/Ranged/Suit Cannon)
//             * Chroma key 12'hF0F = transparent
//           - Procedural 16x16 Medpack & Projectile (mode 2, 0 BRAM)
//           Latency: exactly 2 `en` (pix_en) cycles -> aligns with tilemap S3!
// ============================================================================
`timescale 1ns / 1ps

module sprite_rom (
  input  logic            clk,
  input  logic            en,
  input  logic [1:0]      mode_in,    // 0=8b BRAM, 1=12b Minion BRAM, 2=Proc 16x16
  input  logic [4:0]      slot_in,    // 0..29 (8b), 0..7 (12b), 0=Medpack / 1=Proj (proc)
  input  logic [2:0]      pal_in,     // 0..4 (for mode 0)
  input  logic [1:0]      tint_in,    // 0=none, 1=1P blue tint, 2=2P red tint
  input  logic [5:0]      px_x_in,    // 0..63 (or 0..31 / 0..15)
  input  logic [5:0]      px_y_in,    // 0..63 (or 0..31 / 0..15)
  input  game_pkg::team_e team_in,
  output logic            opaque,
  output logic [11:0]     rgb444
);
  import game_pkg::*;

  // --------------------------------------------------------------------------
  // Power-of-2 Block RAM Arrays (exact 34 RAMB36E1 on xc7a35t)
  // --------------------------------------------------------------------------
  (* ram_style = "block" *) logic [7:0]  rom_p16    [0:65535]; // 16 RAMB36E1
  (* ram_style = "block" *) logic [7:0]  rom_p8     [0:32767]; //  8 RAMB36E1
  (* ram_style = "block" *) logic [7:0]  rom_p4     [0:16383]; //  4 RAMB36E1
  (* ram_style = "block" *) logic [7:0]  rom_p2     [0:8191];  //  2 RAMB36E1
  (* ram_style = "block" *) logic [11:0] rom_pal    [0:2047];  //  1 RAMB36E1
  (* ram_style = "block" *) logic [7:0]  rom_min_rg [0:8191];  //  2 RAMB36E1
  (* ram_style = "block" *) logic [3:0]  rom_min_b  [0:8191];  //  1 RAMB36E1

  initial begin
    $readmemh("spr_8b_p16.mem", rom_p16);
    $readmemh("spr_8b_p8.mem",  rom_p8);
    $readmemh("spr_8b_p4.mem",  rom_p4);
    $readmemh("spr_8b_p2.mem",  rom_p2);
    $readmemh("spr_pal_12b.mem", rom_pal);
    $readmemh("spr_min_rg.mem", rom_min_rg);
    $readmemh("spr_min_b.mem",  rom_min_b);
  end

  // Procedural 16x16 Medpack & Projectile combinational helper (Stage 1)
  logic signed [4:0] pdx, pdy;
  logic [7:0]        pr2;
  logic              proc_op_c;
  logic [11:0]       proc_rgb_c;

  always_comb begin
    pdx        = $signed({1'b0, px_x_in[3:0]}) - 5'sd8;
    pdy        = $signed({1'b0, px_y_in[3:0]}) - 5'sd8;
    pr2        = (pdx * pdx) + (pdy * pdy);
    proc_op_c  = 1'b0;
    proc_rgb_c = 12'h000;

    if (!slot_in[0]) begin
      // Medpack (white box with bright emerald green cross)
      if (px_x_in[3:0] >= 4'd3 && px_x_in[3:0] <= 4'd12 &&
          px_y_in[3:0] >= 4'd3 && px_y_in[3:0] <= 4'd12) begin
        proc_op_c = 1'b1;
        if ((px_x_in[3:0] >= 4'd7 && px_x_in[3:0] <= 4'd8 && px_y_in[3:0] >= 4'd5 && px_y_in[3:0] <= 4'd10) ||
            (px_y_in[3:0] >= 4'd7 && px_y_in[3:0] <= 4'd8 && px_x_in[3:0] >= 4'd5 && px_x_in[3:0] <= 4'd10))
          proc_rgb_c = 12'h2E5;
        else
          proc_rgb_c = 12'hFFF;
      end
    end else begin
      // Projectile (bright energy core with team/gold rim)
      if (pr2 <= 8'd9) begin
        proc_op_c  = 1'b1;
        proc_rgb_c = 12'hFFF;
      end else if (pr2 <= 8'd20) begin
        proc_op_c  = 1'b1;
        proc_rgb_c = (team_in == TEAM_1P) ? 12'h5DF : 12'hFD2;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Pipeline Stage A (S1 -> S2): Synchronous Pixel ROM Reads
  // --------------------------------------------------------------------------
  logic [7:0]  d_p16_s2, d_p8_s2, d_p4_s2, d_p2_s2, min_rg_s2;
  logic [3:0]  min_b_s2;
  logic [1:0]  mode_s2, tint_s2;
  logic [4:0]  slot_s2;
  logic [2:0]  pal_s2;
  logic        proc_op_s2;
  logic [11:0] proc_rgb_s2;

  always_ff @(posedge clk) begin
    if (en) begin
      d_p16_s2    <= rom_p16[{slot_in[3:0], px_y_in, px_x_in}];
      d_p8_s2     <= rom_p8 [{slot_in[2:0], px_y_in, px_x_in}];
      d_p4_s2     <= rom_p4 [{slot_in[1:0], px_y_in, px_x_in}];
      d_p2_s2     <= rom_p2 [{slot_in[0],   px_y_in, px_x_in}];
      min_rg_s2   <= rom_min_rg[{slot_in[2:0], px_y_in[4:0], px_x_in[4:0]}];
      min_b_s2    <= rom_min_b [{slot_in[2:0], px_y_in[4:0], px_x_in[4:0]}];
      mode_s2     <= mode_in;
      slot_s2     <= slot_in;
      pal_s2      <= pal_in;
      tint_s2     <= tint_in;
      proc_op_s2  <= proc_op_c;
      proc_rgb_s2 <= proc_rgb_c;
    end
  end

  // Select active 8-bit palette index based on slot_s2 (zero subtractors!)
  logic [7:0] pix_8b_s2;
  always_comb begin
    if (!slot_s2[4])                   pix_8b_s2 = d_p16_s2; // 0..15
    else if (!slot_s2[3])              pix_8b_s2 = d_p8_s2;  // 16..23
    else if (!slot_s2[2])              pix_8b_s2 = d_p4_s2;  // 24..27
    else                               pix_8b_s2 = d_p2_s2;  // 28..31 (28..29 used)
  end

  // --------------------------------------------------------------------------
  // Pipeline Stage B (S2 -> S3): Palette ROM Lookup + Alignment Registers
  // --------------------------------------------------------------------------
  logic [11:0] pal_rgb_s3, min_rgb_s3, proc_rgb_s3;
  logic        idx_nz_s3, proc_op_s3;
  logic [1:0]  mode_s3, tint_s3;

  always_ff @(posedge clk) begin
    if (en) begin
      pal_rgb_s3  <= rom_pal[{pal_s2, pix_8b_s2}];
      idx_nz_s3   <= (pix_8b_s2 != 8'd0);
      min_rgb_s3  <= {min_rg_s2, min_b_s2};
      proc_op_s3  <= proc_op_s2;
      proc_rgb_s3 <= proc_rgb_s2;
      mode_s3     <= mode_s2;
      tint_s3     <= tint_s2;
    end
  end

  // --------------------------------------------------------------------------
  // Stage 3 Combinational Output + Optional Vanguard Team Tint
  // --------------------------------------------------------------------------
  logic [11:0] raw_rgb_s3;
  logic [4:0]  tint_r_c, tint_g_c, tint_b_c;

  always_comb begin
    unique case (mode_s3)
      2'd0: begin
        opaque     = idx_nz_s3;
        raw_rgb_s3 = pal_rgb_s3;
      end
      2'd1: begin
        opaque     = (min_rgb_s3 != 12'hF0F);
        raw_rgb_s3 = min_rgb_s3;
      end
      default: begin
        opaque     = proc_op_s3;
        raw_rgb_s3 = proc_rgb_s3;
      end
    endcase

    tint_r_c = {1'b0, raw_rgb_s3[11:8]};
    tint_g_c = {1'b0, raw_rgb_s3[7:4]};
    tint_b_c = {1'b0, raw_rgb_s3[3:0]};

    if (tint_s3 == 2'd1) begin
      // 1P Blue Vanguard tint
      tint_r_c = {2'b0, raw_rgb_s3[11:9]};
      tint_g_c = {1'b0, raw_rgb_s3[7:4]} + 5'd2;
      tint_b_c = {1'b0, raw_rgb_s3[3:0]} + 5'd5;
    end else if (tint_s3 == 2'd2) begin
      // 2P Red Vanguard tint
      tint_r_c = {1'b0, raw_rgb_s3[11:8]} + 5'd5;
      tint_g_c = {2'b0, raw_rgb_s3[7:5]};
      tint_b_c = {2'b0, raw_rgb_s3[3:1]};
    end

    rgb444 = {
      (tint_r_c > 5'd15) ? 4'd15 : tint_r_c[3:0],
      (tint_g_c > 5'd15) ? 4'd15 : tint_g_c[3:0],
      (tint_b_c > 5'd15) ? 4'd15 : tint_b_c[3:0]
    };
  end

endmodule : sprite_rom
