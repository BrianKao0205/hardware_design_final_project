// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : sprite_rom
// File    : final.srcs/sources_1/new/assets/sprite_rom.sv
// Author  : 蘇昱亘 (Group 13)
// Desc    : 2-Stage pix_en-Gated HD BRAM Sprite + BC1/DXT1 Photo ROM (35.0 BRAM):
//           - 16+4 = 20 slots of 64x64 8-bit indexed sprites (mode 0, 20.0 BRAM)
//             * 0..8   : 王廷基 (9 poses, pal 0)
//             * 9..17  : 楊舜仁 v3 (9 poses, pal 1)
//             * 18..19 : 防禦塔 (Idle/Atk, pal 2)
//           - 2 slots of 32x32 4-bit Calculus Boss/Vanguard (0.0 BRAM dist ROM)
//             * 20..21 : upscaled 2x via px_y_in[5:1], px_x_in[5:1] (pal 3)
//           - 4.0 RAMB36E1 128x128 4-bit Nexus Opt 3 (mode 3, pal 4)
//           - 7.5 BRAM Native 1:1 320x256 Hardware BC1/DXT1 Handover Photo (mode 3, pal 5)
//             * 80x64 = 5120 blocks of 4x4 px @ 54 bits/block (R4G4B3 endpoints + 16x2b sel)
//           - 0.5 BRAM (1 RAMB18E1) compact 1024x12b palette ROM
//           - 3.0 RAMB36E1 direct 12-bit RGB444 32x32 minions (mode 1)
//           - Procedural 16x16 Medpack & Projectile (mode 2, 0 BRAM)
//           Latency: exactly 2 `en` (pix_en) cycles -> aligns with tilemap S3!
// ============================================================================
`timescale 1ns / 1ps

module sprite_rom (
  input  logic            clk,
  input  logic            en,
  input  logic [1:0]      mode_in,    // 0=8b/4b Sprite, 1=12b Minion, 2=Proc 16x16, 3=4b Nexus / BC1 Photo
  input  logic [4:0]      slot_in,    // mode 0: 0..21; mode 1: 0..7; mode 2: 0/1; mode 3: nex 0..7
  input  logic [2:0]      pal_in,     // 0..3 (mode 0), 4=Nexus 4b / 5=BC1 Photo (mode 3)
  input  logic [1:0]      tint_in,    // 0=none, 1=1P blue tint, 2=2P red tint
  input  logic [5:0]      px_x_in,    // 0..63 (or 0..31 / 0..15)
  input  logic [5:0]      px_y_in,    // 0..63 (or 0..31 / 0..15)
  input  logic [8:0]      ph_x_in,    // 0..319 native 1:1 handover photo X
  input  logic [7:0]      ph_y_in,    // 0..255 native 1:1 handover photo Y
  input  game_pkg::team_e team_in,
  output logic            opaque,
  output logic [11:0]     rgb444
);
  import game_pkg::*;

  // --------------------------------------------------------------------------
  // Power-of-2 Block RAM Arrays (35.0 Block RAM Tiles: 34 RAMB36 + 2 RAMB18)
  // --------------------------------------------------------------------------
  (* ram_style = "block" *) logic [7:0]  rom_p16        [0:65535]; // 16.0 RAMB36E1
  (* ram_style = "block" *) logic [7:0]  rom_p4         [0:16383]; //  4.0 RAMB36E1
  (* ram_style = "block" *) logic [3:0]  rom_nex4       [0:32767]; //  4.0 RAMB36E1
  (* ram_style = "block" *) logic [35:0] rom_photo_hi_a [0:4095];  //  4.0 RAMB36E1
  (* ram_style = "block" *) logic [35:0] rom_photo_hi_b [0:1023];  //  1.0 RAMB36E1
  (* ram_style = "block" *) logic [17:0] rom_photo_lo_a [0:4095];  //  2.0 RAMB36E1
  (* ram_style = "block" *) logic [17:0] rom_photo_lo_b [0:1023];  //  0.5 RAMB18E1
  (* ram_style = "block" *) logic [11:0] rom_pal        [0:1023];  //  0.5 RAMB18E1
  (* ram_style = "block" *) logic [7:0]  rom_min_rg     [0:8191];  //  2.0 RAMB36E1
  (* ram_style = "block" *) logic [3:0]  rom_min_b      [0:8191];  //  1.0 RAMB36E1

  // Downgraded Calculus Boss / Vanguard (32x32 4-bit x 2 poses -> 0.0 BRAM!)
  (* rom_style = "distributed", ram_style = "distributed" *) logic [3:0] rom_boss4 [0:2047];

  initial begin
    $readmemh("spr_8b_p16.mem",       rom_p16);
    $readmemh("spr_8b_p4.mem",        rom_p4);
    $readmemh("spr_boss_4b.mem",      rom_boss4);
    $readmemh("spr_nex_4b.mem",       rom_nex4);
    $readmemh("intro_photo_hi_a.mem", rom_photo_hi_a);
    $readmemh("intro_photo_hi_b.mem", rom_photo_hi_b);
    $readmemh("intro_photo_lo_a.mem", rom_photo_lo_a);
    $readmemh("intro_photo_lo_b.mem", rom_photo_lo_b);
    $readmemh("spr_pal_12b.mem",      rom_pal);
    $readmemh("spr_min_rg.mem",       rom_min_rg);
    $readmemh("spr_min_b.mem",        rom_min_b);
  end

  // Exact HW BC1 /3 interpolation via 6-bit->4-bit LUT (0 multipliers!)
  // s = 2*a + b + 1 in [1..46] -> floor(s / 3) in [0..15]
  function automatic logic [3:0] bc_lerp3(input logic [3:0] a, input logic [3:0] b);
    logic [5:0] s;
    begin
      s = {1'b0, a, 1'b0} + {2'b0, b} + 6'd1;
      if      (s >= 6'd45) bc_lerp3 = 4'd15;
      else if (s >= 6'd42) bc_lerp3 = 4'd14;
      else if (s >= 6'd39) bc_lerp3 = 4'd13;
      else if (s >= 6'd36) bc_lerp3 = 4'd12;
      else if (s >= 6'd33) bc_lerp3 = 4'd11;
      else if (s >= 6'd30) bc_lerp3 = 4'd10;
      else if (s >= 6'd27) bc_lerp3 = 4'd9;
      else if (s >= 6'd24) bc_lerp3 = 4'd8;
      else if (s >= 6'd21) bc_lerp3 = 4'd7;
      else if (s >= 6'd18) bc_lerp3 = 4'd6;
      else if (s >= 6'd15) bc_lerp3 = 4'd5;
      else if (s >= 6'd12) bc_lerp3 = 4'd4;
      else if (s >= 6'd9)  bc_lerp3 = 4'd3;
      else if (s >= 6'd6)  bc_lerp3 = 4'd2;
      else if (s >= 6'd3)  bc_lerp3 = 4'd1;
      else                 bc_lerp3 = 4'd0;
    end
  endfunction

  // BC1 block address: ph_by * 80 + ph_bx = (ph_by << 6) + (ph_by << 4) + ph_bx
  logic [5:0]  ph_by_c;
  logic [6:0]  ph_bx_c;
  logic [12:0] ph_blk_addr_c;
  logic [3:0]  boss_4b_c;
  always_comb begin
    ph_by_c       = ph_y_in[7:2];
    ph_bx_c       = ph_x_in[8:2];
    ph_blk_addr_c = {1'b0, ph_by_c, 6'd0} + {3'b0, ph_by_c, 4'd0} + {6'd0, ph_bx_c};
    boss_4b_c     = rom_boss4[{slot_in[0], px_y_in[5:1], px_x_in[5:1]}];
  end

  // Procedural 16x16 Medpack & Projectile combinational helper (Stage 1, 0 multipliers!)
  logic [3:0]        pad_x, pad_y, pmx;
  logic [4:0]        psum;
  logic              proc_op_c;
  logic [11:0]       proc_rgb_c;

  always_comb begin
    pad_x      = (px_x_in[3:0] >= 4'd8) ? (px_x_in[3:0] - 4'd8) : (4'd8 - px_x_in[3:0]);
    pad_y      = (px_y_in[3:0] >= 4'd8) ? (px_y_in[3:0] - 4'd8) : (4'd8 - px_y_in[3:0]);
    pmx        = (pad_x >= pad_y) ? pad_x : pad_y;
    psum       = {1'b0, pad_x} + {1'b0, pad_y};
    proc_op_c  = 1'b0;
    proc_rgb_c = 12'h000;

    if (!slot_in[0]) begin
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
      if (pmx <= 4'd3 && psum <= 5'd4) begin
        proc_op_c  = 1'b1;
        proc_rgb_c = 12'hFFF;
      end else if (pmx <= 4'd4 && psum <= 5'd6) begin
        proc_op_c  = 1'b1;
        proc_rgb_c = (team_in == TEAM_1P) ? 12'h5DF : 12'hFD2;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Pipeline Stage A (S1 -> S2): Synchronous Pixel & BC1 Block Reads
  // --------------------------------------------------------------------------
  logic [7:0]  d_p16_s2, d_p4_s2, min_rg_s2;
  logic [3:0]  boss_4b_s2, nex_4b_s2, min_b_s2;
  logic [35:0] ph_hia_s2, ph_hib_s2;
  logic [17:0] ph_loa_s2, ph_lob_s2;
  logic        ph_hi_sel_s2;
  logic [3:0]  ph_sub_xy_s2;
  logic [1:0]  mode_s2, tint_s2;
  logic [4:0]  slot_s2;
  logic [2:0]  pal_s2;
  logic        proc_op_s2;
  logic [11:0] proc_rgb_s2;

  always_ff @(posedge clk) begin
    if (en) begin
      d_p16_s2     <= rom_p16       [{slot_in[3:0], px_y_in, px_x_in}];
      d_p4_s2      <= rom_p4        [{slot_in[1:0], px_y_in, px_x_in}];
      boss_4b_s2   <= boss_4b_c;
      nex_4b_s2    <= rom_nex4      [{slot_in[2:0], px_y_in, px_x_in}];
      ph_hia_s2    <= rom_photo_hi_a[ph_blk_addr_c[11:0]];
      ph_hib_s2    <= rom_photo_hi_b[ph_blk_addr_c[9:0]];
      ph_loa_s2    <= rom_photo_lo_a[ph_blk_addr_c[11:0]];
      ph_lob_s2    <= rom_photo_lo_b[ph_blk_addr_c[9:0]];
      ph_hi_sel_s2 <= ph_blk_addr_c[12];
      ph_sub_xy_s2 <= {ph_y_in[1:0], ph_x_in[1:0]};
      min_rg_s2    <= rom_min_rg    [{slot_in[2:0], px_y_in[4:0], px_x_in[4:0]}];
      min_b_s2     <= rom_min_b     [{slot_in[2:0], px_y_in[4:0], px_x_in[4:0]}];
      mode_s2      <= mode_in;
      slot_s2      <= slot_in;
      pal_s2       <= pal_in;
      tint_s2      <= tint_in;
      proc_op_s2   <= proc_op_c;
      proc_rgb_s2  <= proc_rgb_c;
    end
  end

  // Palette 10-bit address & BC1 block decoder (Stage S2 combinational)
  logic [9:0]  pal_addr_s2;
  logic        pal_op_s2;
  logic [35:0] ph_hi_s2;
  logic [17:0] ph_lo_s2;
  logic [3:0]  c0_r, c0_g, c0_b4, c1_r, c1_g, c1_b4;
  logic [3:0]  la_r, la_g, la_b4, lb_r, lb_g, lb_b4;
  logic [1:0]  ph_sel_c;
  logic [11:0] ph_rgb_s2;

  always_comb begin
    // Compact 1024-entry palette layout:
    //   0..255   Wang, 256..511 Yang, 512..767 Tower
    //   768..783 Boss 4b, 800..815 Nexus Normal, 816..831 Nexus Critical
    if (mode_s2 == 2'd3) begin
      pal_addr_s2 = {2'd3, 3'b001, slot_s2[2], nex_4b_s2};
      pal_op_s2   = (nex_4b_s2 != 4'd0);
    end else if (!slot_s2[4]) begin
      pal_addr_s2 = {pal_s2[1:0], d_p16_s2};
      pal_op_s2   = (d_p16_s2 != 8'd0);
    end else if (!slot_s2[2]) begin
      pal_addr_s2 = {pal_s2[1:0], d_p4_s2};
      pal_op_s2   = (d_p4_s2 != 8'd0);
    end else begin
      pal_addr_s2 = {2'd3, 4'd0, boss_4b_s2};
      pal_op_s2   = (boss_4b_s2 != 4'd0);
    end

    // BC1 / DXT1 decode
    ph_hi_s2 = ph_hi_sel_s2 ? ph_hib_s2 : ph_hia_s2;
    ph_lo_s2 = ph_hi_sel_s2 ? ph_lob_s2 : ph_loa_s2;
    c0_r     = ph_hi_s2[35:32];
    c0_g     = ph_lo_s2[17:14];
    c0_b4    = {ph_lo_s2[13:11], ph_lo_s2[13]};
    c1_r     = ph_lo_s2[10:7];
    c1_g     = ph_lo_s2[6:3];
    c1_b4    = {ph_lo_s2[2:0], ph_lo_s2[2]};
    ph_sel_c = ph_hi_s2[{ph_sub_xy_s2, 1'b0} +: 2];
    la_r     = ph_sel_c[1] ? c1_r  : c0_r;
    lb_r     = ph_sel_c[1] ? c0_r  : c1_r;
    la_g     = ph_sel_c[1] ? c1_g  : c0_g;
    lb_g     = ph_sel_c[1] ? c0_g  : c1_g;
    la_b4    = ph_sel_c[1] ? c1_b4 : c0_b4;
    lb_b4    = ph_sel_c[1] ? c0_b4 : c1_b4;

    // 3 shared bc_lerp3 instances (halved from 6!)
    unique case (ph_sel_c)
      2'd0:    ph_rgb_s2 = {c0_r, c0_g, c0_b4};
      2'd3:    ph_rgb_s2 = {c1_r, c1_g, c1_b4};
      default: ph_rgb_s2 = {bc_lerp3(la_r, lb_r), bc_lerp3(la_g, lb_g), bc_lerp3(la_b4, lb_b4)};
    endcase
  end

  // --------------------------------------------------------------------------
  // Pipeline Stage B (S2 -> S3): Palette ROM Lookup + BC1 Register + Alignment
  // --------------------------------------------------------------------------
  logic [11:0] pal_rgb_s3, ph_rgb_s3, min_rgb_s3, proc_rgb_s3;
  logic        idx_nz_s3, ph_en_s3, proc_op_s3;
  logic [1:0]  mode_s3, tint_s3;

  always_ff @(posedge clk) begin
    if (en) begin
      pal_rgb_s3  <= rom_pal[pal_addr_s2];
      idx_nz_s3   <= pal_op_s2;
      ph_rgb_s3   <= ph_rgb_s2;
      ph_en_s3    <= (mode_s2 == 2'd3 && pal_s2 == 3'd5);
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
      2'd3: begin
        opaque     = ph_en_s3 ? 1'b1 : idx_nz_s3;
        raw_rgb_s3 = ph_en_s3 ? ph_rgb_s3 : pal_rgb_s3;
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
      tint_r_c = {2'b0, raw_rgb_s3[11:9]};
      tint_g_c = {1'b0, raw_rgb_s3[7:4]} + 5'd2;
      tint_b_c = {1'b0, raw_rgb_s3[3:0]} + 5'd5;
    end else if (tint_s3 == 2'd2) begin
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
