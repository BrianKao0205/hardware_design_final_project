// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : vga_renderer
// File    : final.srcs/sources_1/new/vga/vga_renderer.sv
// Author  : 蘇昱亘 (Group 13)
// Desc    : 640x480 @ 60 Hz 3-Stage Pipelined MOBA Renderer (Master 1P & Slave 2P).
//           - map_toolkit BRAM TileMap (map_tiles.mem + tile_rom.mem)
//           - Exact cur_hp/max_hp HP bars for Heroes, Towers, Nexus, Minions, Boss
//           - Visible Hero Level badges (1..15) for both players + bottom HUD
//           - Attack/Skill animations, Bush stealth shimmer, Pulsing Aim Guide
//           - Floating Red Damage Numbers (-NNN) beside hit entities
//           - Top-Center Attacked Target Info Panel (name + bar + HP/MaxHP digits)
// ============================================================================
`timescale 1ns / 1ps

module vga_renderer #(
  parameter game_pkg::team_e VIEWER_TEAM = game_pkg::TEAM_1P
)(
  input  logic                      clk,
  input  logic                      rst_n,
  input  logic                      pix_en,
  input  logic                      hs_in,
  input  logic                      vs_in,
  input  logic                      active_video,
  input  logic [9:0]                h_cnt,
  input  logic [9:0]                v_cnt,
  input  game_pkg::game_state_pkt_t state,
  input  logic [9:0]                cursor_x,
  input  logic [8:0]                cursor_y,
  input  logic                      aim_l_hold = 1'b0,
  input  logic                      aim_r_hold = 1'b0,
  output logic [3:0]                vga_r,
  output logic [3:0]                vga_g,
  output logic [3:0]                vga_b,
  output logic                      vga_hsync,
  output logic                      vga_vsync
);
  import game_pkg::*;

  localparam logic VIEWER_IDX = (VIEWER_TEAM == TEAM_2P) ? 1'b1 : 1'b0;
  localparam logic ENEMY_IDX  = ~VIEWER_IDX;
  localparam bit   VIEW_FLIP  = (VIEWER_TEAM == TEAM_2P);

  // Perspective transform (2P sees 180-deg inverted map -> both players push UP!)
  // Constant-folded to zero LUTs for 1P Master (VIEW_FLIP == 0).
  function automatic px_t to_vx(input px_t wx_in);
    return VIEW_FLIP ? (12'd1023 - wx_in) : wx_in;
  endfunction

  function automatic px_t to_vy(input px_t wy_in);
    return VIEW_FLIP ? (12'd1535 - wy_in) : wy_in;
  endfunction

  // Hero max_hp is computed inline in VBlank (zero stat_lut instances -> saves ~150+ LUTs!)

  // --------------------------------------------------------------------------
  // Helper 1: 3x5 Micro Pixel Font (0-9, '/', '-', and Target Name Letters)
  // --------------------------------------------------------------------------
  localparam logic [4:0] CH_0     = 5'd0;
  localparam logic [4:0] CH_SLASH = 5'd10;
  localparam logic [4:0] CH_MINUS = 5'd11;
  localparam logic [4:0] CH_A     = 5'd12;
  localparam logic [4:0] CH_B     = 5'd13;
  localparam logic [4:0] CH_E     = 5'd14;
  localparam logic [4:0] CH_G     = 5'd15;
  localparam logic [4:0] CH_I     = 5'd16;
  localparam logic [4:0] CH_L     = 5'd17;
  localparam logic [4:0] CH_M     = 5'd18;
  localparam logic [4:0] CH_N     = 5'd19;
  localparam logic [4:0] CH_O     = 5'd20;
  localparam logic [4:0] CH_R     = 5'd21;
  localparam logic [4:0] CH_S     = 5'd22;
  localparam logic [4:0] CH_T     = 5'd23;
  localparam logic [4:0] CH_V     = 5'd24;
  localparam logic [4:0] CH_W     = 5'd25;
  localparam logic [4:0] CH_X     = 5'd26;
  localparam logic [4:0] CH_Y     = 5'd27;
  localparam logic [4:0] CH_P     = 5'd28;
  localparam logic [4:0] CH_C     = 5'd29;
  localparam logic [4:0] CH_D     = 5'd30;
  localparam logic [4:0] CH_SPACE = 5'd31;

  function automatic logic font_3x5_px(input logic [4:0] ch, input logic [2:0] row, input logic [1:0] col);
    logic [14:0] bits;
    if (row >= 3'd5 || col >= 2'd3) return 1'b0;
    case (ch)
      5'd0:     bits = 15'b111_101_101_101_111; // 0
      5'd1:     bits = 15'b010_110_010_010_111; // 1
      5'd2:     bits = 15'b111_001_111_100_111; // 2
      5'd3:     bits = 15'b111_001_111_001_111; // 3
      5'd4:     bits = 15'b101_101_111_001_001; // 4
      5'd5:     bits = 15'b111_100_111_001_111; // 5
      5'd6:     bits = 15'b111_100_111_101_111; // 6
      5'd7:     bits = 15'b111_001_001_010_010; // 7
      5'd8:     bits = 15'b111_101_111_101_111; // 8
      5'd9:     bits = 15'b111_101_111_001_111; // 9
      CH_SLASH: bits = 15'b001_001_010_100_100; // /
      CH_MINUS: bits = 15'b000_000_111_000_000; // -
      CH_A:     bits = 15'b010_101_111_101_101; // A
      CH_B:     bits = 15'b110_101_110_101_110; // B
      CH_E:     bits = 15'b111_100_110_100_111; // E
      CH_G:     bits = 15'b111_100_101_101_111; // G
      CH_I:     bits = 15'b111_010_010_010_111; // I
      CH_L:     bits = 15'b100_100_100_100_111; // L
      CH_M:     bits = 15'b101_111_111_101_101; // M
      CH_N:     bits = 15'b111_101_101_101_101; // N
      CH_O:     bits = 15'b111_101_101_101_111; // O
      CH_R:     bits = 15'b110_101_110_101_101; // R
      CH_S:     bits = 15'b111_100_111_001_111; // S
      CH_T:     bits = 15'b111_010_010_010_010; // T
      CH_V:     bits = 15'b101_101_101_101_010; // V
      CH_W:     bits = 15'b101_101_111_111_101; // W
      CH_X:     bits = 15'b101_101_010_101_101; // X
      CH_Y:     bits = 15'b101_101_010_010_010; // Y
      CH_P:     bits = 15'b110_101_110_100_100; // P
      CH_C:     bits = 15'b111_100_100_100_111; // C
      CH_D:     bits = 15'b110_101_101_101_110; // D
      default:  bits = 15'b000_000_000_000_000;
    endcase
    return bits[14 - (row * 3 + col)];
  endfunction

  // --------------------------------------------------------------------------
  // Helper 1b: 8x6 Pixel-Art Skill Icons upscaled 2x -> 16x12 (pure comb, 0 BRAM, 1/4 ROM LUTs!)
  //   locked=1: Padlock
  //   Wang (is_2p=0): 0=Dash Arrow (RAM), 1=Flame Shield (AOE), 2=EMP Bolt (EMP)
  //   Yang (is_2p=1): 0=Crosshair (SNIP), 1=Backhop Shot (SLOW), 2=Warp Star (WARP)
  // --------------------------------------------------------------------------
  function automatic logic skill_icon_px(
    input logic       is_2p,
    input logic [1:0] slot,
    input logic       locked,
    input logic [3:0] ix,
    input logic [3:0] iy
  );
    logic [2:0] sx, sy;
    logic [7:0] row_bits;
    if (iy >= 4'd12) return 1'b0;
    sx = ix[3:1];
    sy = iy[3:1];
    row_bits = 8'd0;
    if (locked) begin
      case (sy)
        3'd0: row_bits = 8'b00111100;
        3'd1: row_bits = 8'b01000010;
        3'd2: row_bits = 8'b11111111;
        3'd3: row_bits = 8'b11100111;
        3'd4: row_bits = 8'b11110111;
        3'd5: row_bits = 8'b01111110;
        default: row_bits = 8'd0;
      endcase
    end else if (!is_2p) begin
      case (slot)
        2'd0: begin // Wang LMB: RAM (forward dash arrow + speed lines)
          case (sy)
            3'd0: row_bits = 8'b00001000;
            3'd1: row_bits = 8'b01101100;
            3'd2: row_bits = 8'b11111111;
            3'd3: row_bits = 8'b11111111;
            3'd4: row_bits = 8'b01101100;
            3'd5: row_bits = 8'b00001000;
            default: row_bits = 8'd0;
          endcase
        end
        2'd1: begin // Wang RMB: AOE (shield + flame core)
          case (sy)
            3'd0: row_bits = 8'b01111110;
            3'd1: row_bits = 8'b10011001;
            3'd2: row_bits = 8'b10111101;
            3'd3: row_bits = 8'b01011010;
            3'd4: row_bits = 8'b00100100;
            3'd5: row_bits = 8'b00011000;
            default: row_bits = 8'd0;
          endcase
        end
        default: begin // Wang Pmod: EMP (ring + lightning bolt)
          case (sy)
            3'd0: row_bits = 8'b01111110;
            3'd1: row_bits = 8'b10011001;
            3'd2: row_bits = 8'b10111001;
            3'd3: row_bits = 8'b10011001;
            3'd4: row_bits = 8'b10110001;
            3'd5: row_bits = 8'b01111110;
            default: row_bits = 8'd0;
          endcase
        end
      endcase
    end else begin
      case (slot)
        2'd0: begin // Yang LMB: SNIP (sniper scope crosshair)
          case (sy)
            3'd0: row_bits = 8'b00111100;
            3'd1: row_bits = 8'b01011010;
            3'd2: row_bits = 8'b11100111;
            3'd3: row_bits = 8'b11100111;
            3'd4: row_bits = 8'b01011010;
            3'd5: row_bits = 8'b00111100;
            default: row_bits = 8'd0;
          endcase
        end
        2'd1: begin // Yang RMB: SLOW (backhop chevrons + shot)
          case (sy)
            3'd0: row_bits = 8'b00101000;
            3'd1: row_bits = 8'b01101000;
            3'd2: row_bits = 8'b11000111;
            3'd3: row_bits = 8'b11000111;
            3'd4: row_bits = 8'b01101000;
            3'd5: row_bits = 8'b00101000;
            default: row_bits = 8'd0;
          endcase
        end
        default: begin // Yang Pmod: WARP (blink teleport starburst)
          case (sy)
            3'd0: row_bits = 8'b00011000;
            3'd1: row_bits = 8'b01011010;
            3'd2: row_bits = 8'b11111111;
            3'd3: row_bits = 8'b11111111;
            3'd4: row_bits = 8'b01011010;
            3'd5: row_bits = 8'b00011000;
            default: row_bits = 8'd0;
          endcase
        end
      endcase
    end
    return row_bits[3'd7 - sx];
  endfunction

  // --------------------------------------------------------------------------
  // Helper 2: Single Shared VBlank BCD Converter (14-bit -> 5 BCD digits)
  // Runs once per frame during VBlank (v_cnt 481..485) -> saves >1,200 LUTs!
  // --------------------------------------------------------------------------
  function automatic logic [19:0] bin14_to_bcd5(input logic [13:0] bin_in);
    logic [19:0] bcd;
    bcd = 20'd0;
    for (int i = 13; i >= 0; i--) begin
      if (bcd[3:0]   >= 4'd5) bcd[3:0]   = bcd[3:0]   + 4'd3;
      if (bcd[7:4]   >= 4'd5) bcd[7:4]   = bcd[7:4]   + 4'd3;
      if (bcd[11:8]  >= 4'd5) bcd[11:8]  = bcd[11:8]  + 4'd3;
      if (bcd[15:12] >= 4'd5) bcd[15:12] = bcd[15:12] + 4'd3;
      if (bcd[19:16] >= 4'd5) bcd[19:16] = bcd[19:16] + 4'd3;
      bcd = {bcd[18:0], bin_in[i]};
    end
    return bcd;
  endfunction

  // Pure shift-add 2-bit alpha blend helper (0 DSP, ~40 LUTs):
  //   0 = OPAQUE, 1 = ALPHA 50%, 2 = ALPHA 25% (75% base + 25% fx), 3 = ADDITIVE GLOW
  function automatic logic [11:0] blend_rgb(
    input logic [11:0] base,
    input logic [11:0] fx,
    input logic [1:0]  mode
  );
    logic [3:0] br, bg, bb, fr, fg, fb;
    logic [4:0] r5, g5, b5;
    logic [5:0] r6, g6, b6;
    br = base[11:8]; bg = base[7:4]; bb = base[3:0];
    fr = fx[11:8];   fg = fx[7:4];   fb = fx[3:0];
    case (mode)
      2'd0: return fx;
      2'd1: begin
        r5 = {1'b0, br} + {1'b0, fr};
        g5 = {1'b0, bg} + {1'b0, fg};
        b5 = {1'b0, bb} + {1'b0, fb};
        return {r5[4:1], g5[4:1], b5[4:1]};
      end
      2'd2: begin
        r6 = {2'b0, br} + {1'b0, br, 1'b0} + {2'b0, fr};
        g6 = {2'b0, bg} + {1'b0, bg, 1'b0} + {2'b0, fg};
        b6 = {2'b0, bb} + {1'b0, bb, 1'b0} + {2'b0, fb};
        return {r6[5:2], g6[5:2], b6[5:2]};
      end
      default: begin
        r5 = {1'b0, br} + {1'b0, fr};
        g5 = {1'b0, bg} + {1'b0, fg};
        b5 = {1'b0, bb} + {1'b0, fb};
        return {(r5 > 5'd15) ? 4'd15 : r5[3:0],
                (g5 > 5'd15) ? 4'd15 : g5[3:0],
                (b5 > 5'd15) ? 4'd15 : b5[3:0]};
      end
    endcase
  endfunction

  logic [13:0] bcd_in_w;
  logic [19:0] bcd_out_w;
  logic [19:0] thud_hp_bcd_r, thud_max_bcd_r;
  logic [15:0] pop_bcd_r [MAX_DMG_POPUPS];
  logic [15:0] gsec_bcd_r;

  always_comb begin
    case (v_cnt[2:0])
      3'd1:    bcd_in_w = state.target_hud[VIEWER_IDX].hp;
      3'd2:    bcd_in_w = state.target_hud[VIEWER_IDX].max_hp;
      3'd3:    bcd_in_w = {2'd0, state.dmg_popups[0].dmg};
      3'd4:    bcd_in_w = {2'd0, state.dmg_popups[1].dmg};
      3'd5:    bcd_in_w = {2'd0, state.dmg_popups[2].dmg};
      default: bcd_in_w = {2'd0, state.game_sec};
    endcase
    bcd_out_w = bin14_to_bcd5(bcd_in_w);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      thud_hp_bcd_r  <= 20'd0;
      thud_max_bcd_r <= 20'd0;
      gsec_bcd_r     <= 16'd0;
      for (int k = 0; k < MAX_DMG_POPUPS; k++) pop_bcd_r[k] <= 16'd0;
    end else if (pix_en && h_cnt == 10'd0) begin
      if (v_cnt == 10'd481)      thud_hp_bcd_r  <= bcd_out_w;
      else if (v_cnt == 10'd482) thud_max_bcd_r <= bcd_out_w;
      else if (v_cnt == 10'd483) pop_bcd_r[0]   <= bcd_out_w[15:0];
      else if (v_cnt == 10'd484) pop_bcd_r[1]   <= bcd_out_w[15:0];
      else if (v_cnt == 10'd485) pop_bcd_r[2]   <= bcd_out_w[15:0];
      else if (v_cnt == 10'd486) gsec_bcd_r     <= bcd_out_w[15:0];
    end
  end

  // --------------------------------------------------------------------------
  // Stage 0: Camera Follow + LoL Death Spectator Mouse-Drag / Minimap Pan
  // --------------------------------------------------------------------------
  logic signed [13:0] cam_cx_s, cam_cy_s;
  logic [9:0]         hero_cam_x_w, dead_cam_x_r, prev_cur_x_r, cam_x;
  logic [10:0]        hero_cam_y_w, dead_cam_y_r, cam_y;
  logic [8:0]         prev_cur_y_r;
  logic               prev_alive_r, viewer_dead_w;
  logic signed [13:0] pan_nx_s, pan_ny_s, pan_dx_s, pan_dy_s;
  logic [9:0]         pan_mx_w;
  logic [8:0]         pan_my_w;

  always_comb begin
    cam_cx_s = $signed({2'b0, to_vx(state.heroes[VIEWER_IDX].x)}) - 14'sd320;
    cam_cy_s = $signed({2'b0, to_vy(state.heroes[VIEWER_IDX].y)}) - 14'sd240;

    if (cam_cx_s < 14'sd0)                         hero_cam_x_w = 10'd0;
    else if (cam_cx_s > $signed(MAP_W_PX - VGA_W)) hero_cam_x_w = 10'd384;
    else                                           hero_cam_x_w = cam_cx_s[9:0];

    if (cam_cy_s < 14'sd0)                         hero_cam_y_w = 11'd0;
    else if (cam_cy_s > $signed(MAP_H_PX - VGA_H)) hero_cam_y_w = 11'd1056;
    else                                           hero_cam_y_w = cam_cy_s[10:0];

    viewer_dead_w = !state.heroes[VIEWER_IDX].alive && (state.phase == PHASE_PLAY);
    cam_x         = viewer_dead_w ? dead_cam_x_r : hero_cam_x_w;
    cam_y         = viewer_dead_w ? dead_cam_y_r : hero_cam_y_w;

    pan_dx_s = $signed({4'b0, cursor_x}) - $signed({4'b0, prev_cur_x_r});
    pan_dy_s = $signed({5'b0, cursor_y}) - $signed({5'b0, prev_cur_y_r});
    pan_mx_w = cursor_x - 10'd8;
    pan_my_w = cursor_y - 9'd24;
    if (cursor_x >= 10'd8 && cursor_x < 10'd72 && cursor_y >= 9'd24 && cursor_y < 9'd120) begin
      pan_nx_s = $signed({4'b0, pan_mx_w[5:0], 4'd0}) - 14'sd320;
      pan_ny_s = $signed({3'b0, pan_my_w[6:0], 4'd0}) - 14'sd240;
    end else begin
      pan_nx_s = $signed({4'b0, dead_cam_x_r}) - pan_dx_s;
      pan_ny_s = $signed({3'b0, dead_cam_y_r}) - pan_dy_s;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      dead_cam_x_r <= 10'd192;
      dead_cam_y_r <= 11'd528;
      prev_cur_x_r <= 10'd320;
      prev_cur_y_r <= 9'd240;
      prev_alive_r <= 1'b1;
    end else if (pix_en && h_cnt == 10'd0 && v_cnt == 10'd480) begin
      prev_alive_r <= state.heroes[VIEWER_IDX].alive;
      prev_cur_x_r <= cursor_x;
      prev_cur_y_r <= cursor_y;
      if (!viewer_dead_w || prev_alive_r) begin
        dead_cam_x_r <= hero_cam_x_w;
        dead_cam_y_r <= hero_cam_y_w;
      end else if (aim_l_hold) begin
        if (pan_nx_s < 14'sd0)        dead_cam_x_r <= 10'd0;
        else if (pan_nx_s > 14'sd384) dead_cam_x_r <= 10'd384;
        else                          dead_cam_x_r <= pan_nx_s[9:0];

        if (pan_ny_s < 14'sd0)         dead_cam_y_r <= 11'd0;
        else if (pan_ny_s > 14'sd1056) dead_cam_y_r <= 11'd1056;
        else                           dead_cam_y_r <= pan_ny_s[10:0];
      end
    end
  end

  // Background HD TileMap BRAM Pipeline (128x192 @ 8px, 32x32 seamless textures, 180-deg flip for 2P)
  // Port B is time-multiplexed across: (1) VBlank entity vision scan, (2) Minimap box, (3) Main-screen Fog of War!
  logic [11:0] bg_rgb_s3;
  logic        de_s3, hs_s3, vs_s3;
  logic [9:0]  mm_x0_w, mm_y0_w;
  logic [5:0]  mm_xw_s0;
  logic [6:0]  mm_yw_s0;
  logic [12:0] mm_addr_s0, mm_fb_addr_mux_s0;
  logic [14:0] mm_map_addr_s0, mm_map_addr_mux_s0;
  logic [3:0]  mm_tile_s1;
  logic        in_mm_box_s0;
  logic [11:0] wx_scr_s0, wy_scr_s0, wx_w_s0, wy_w_s0;
  logic        ent_scan_pending_r, ent_scan_busy_r, ent_scan_d1_r;
  logic [4:0]  ent_scan_idx_r, ent_scan_idx_d1_r;
  logic [11:0] ent_x_s0, ent_y_s0;
  logic [5:0]  ent_x_d1_r;
  logic [6:0]  ent_y_d1_r;
  logic [18:0] ent_vis_r;

  assign in_mm_box_s0   = (h_cnt >= 10'd8 && h_cnt < 10'd72 && v_cnt >= 10'd24 && v_cnt < 10'd120);
  assign wx_scr_s0      = {2'b0, cam_x} + {2'b0, h_cnt};
  assign wy_scr_s0      = {1'b0, cam_y} + {2'b0, v_cnt};
  assign wx_w_s0        = VIEW_FLIP ? (12'd1023 - wx_scr_s0) : wx_scr_s0;
  assign wy_w_s0        = VIEW_FLIP ? (12'd1535 - wy_scr_s0) : wy_scr_s0;
  assign mm_x0_w        = h_cnt - 10'd8;
  assign mm_y0_w        = v_cnt - 10'd24;
  assign mm_xw_s0       = VIEW_FLIP ? (6'd63 - mm_x0_w[5:0]) : mm_x0_w[5:0];
  assign mm_yw_s0       = VIEW_FLIP ? (7'd95 - mm_y0_w[6:0]) : mm_y0_w[6:0];
  assign mm_addr_s0     = {mm_yw_s0, mm_xw_s0};
  assign mm_map_addr_s0 = {mm_yw_s0, 1'b0, mm_xw_s0, 1'b0};

  always_comb begin
    if (!ent_scan_idx_r[4]) begin
      ent_x_s0 = state.minions[ent_scan_idx_r[3:0]].x;
      ent_y_s0 = state.minions[ent_scan_idx_r[3:0]].y;
    end else if (ent_scan_idx_r == 5'd16) begin
      ent_x_s0 = state.boss.x;
      ent_y_s0 = state.boss.y;
    end else if (ent_scan_idx_r == 5'd17) begin
      ent_x_s0 = state.vanguard.x;
      ent_y_s0 = state.vanguard.y;
    end else begin
      ent_x_s0 = state.heroes[ENEMY_IDX].x;
      ent_y_s0 = state.heroes[ENEMY_IDX].y;
    end

    if (ent_scan_busy_r) begin
      mm_fb_addr_mux_s0  = {ent_y_s0[10:4], ent_x_s0[9:4]};
      mm_map_addr_mux_s0 = {ent_y_s0[10:3], ent_x_s0[9:3]};
    end else if (in_mm_box_s0) begin
      mm_fb_addr_mux_s0  = mm_addr_s0;
      mm_map_addr_mux_s0 = mm_map_addr_s0;
    end else begin
      mm_fb_addr_mux_s0  = {wy_w_s0[10:4], wx_w_s0[9:4]};
      mm_map_addr_mux_s0 = {wy_w_s0[10:3], wx_w_s0[9:3]};
    end
  end

  tilemap_renderer #(
    .MAP_W_LOG2   (7),
    .MAP_H_LOG2   (8),
    .TILE_PX_LOG2 (3),
    .TEX_PX_LOG2  (5),
    .FLIP_180     (VIEW_FLIP),
    .MAP_FILE     ("map_tiles.mem"),
    .TILE_FILE    ("tile_rom.mem")
  ) u_tilemap_bg (
    .clk         (clk),
    .ce          (pix_en),
    .pix_x       (h_cnt),
    .pix_y       (v_cnt),
    .de_in       (active_video),
    .hs_in       (hs_in),
    .vs_in       (vs_in),
    .cam_x       (cam_x),
    .cam_y       (cam_y),
    .mm_addr_in  (mm_map_addr_mux_s0),
    .mm_tile_out (mm_tile_s1),
    .rgb_out     (bg_rgb_s3),
    .de_out      (de_s3),
    .hs_out      (hs_s3),
    .vs_out      (vs_s3)
  );

  // --------------------------------------------------------------------------
  // Stage 0: Intro Comic Cutscene, Tutorial Cards & 12x15 Evangelion Text ROM (S0->S3)
  // Registered horizontal/vertical text scanners -> zero dividers/multipliers!
  // --------------------------------------------------------------------------
  logic [11:0] intro_tick_s0;
  logic [6:0]  spawn_cnt_s0;
  logic        intro_cover_s0, intro_ui_s0, spawn_flash_s0;
  logic        self_skip_s0, self_done_s0, opp_done_s0, in_comic_s0;
  logic [2:0]  self_tut_s0;
  logic [1:0]  comic_scene_s0;
  logic [2:0]  it_page_s0;
  logic [3:0]  it_row_s0, it_gx_s0, it_gy_s0;
  logic [4:0]  it_col_s0;
  logic        it_en_s0, it_wait_ov_s0, it_use_tut_col_s0;
  logic [1:0]  it_wait_idx_s0;
  logic [11:0] it_fg_s0;

  // Shared registered text grid scanner
  logic [5:0]  it_col_r, it_max_cols_w;
  logic [4:0]  it_subx_r, it_pitch_m1_w, it_active_w;
  logic [3:0]  it_trow_r;
  logic [4:0]  it_tsuby_r;
  logic [9:0]  it_x0_w, it_dy_tmp_c;
  logic        it_band_title_w, it_band_cbody_w, it_band_tbody_w, it_band_btn_w;
  logic        it_cov_title_w, it_cov_sub_w, it_cov_cta_w, it_cov_note_w;

  always_comb begin
    intro_tick_s0   = state.game_sec;
    spawn_cnt_s0    = state.boss.respawn_sec;
    intro_cover_s0  = (state.phase == PHASE_WAIT) && (spawn_cnt_s0 == 7'd127);
    intro_ui_s0     = (state.phase == PHASE_WAIT) && (spawn_cnt_s0 == 7'd0 || spawn_cnt_s0 == 7'd127);
    spawn_flash_s0  = (state.phase == PHASE_WAIT) && (spawn_cnt_s0 != 7'd0) && (spawn_cnt_s0 != 7'd127);
    self_skip_s0    = state.heroes[VIEWER_IDX].respawn_sec[4];
    self_done_s0    = state.heroes[VIEWER_IDX].respawn_sec[3];
    self_tut_s0     = state.heroes[VIEWER_IDX].respawn_sec[2:0];
    opp_done_s0     = state.heroes[ENEMY_IDX].respawn_sec[3];
    in_comic_s0     = !intro_cover_s0 && !self_skip_s0 && (intro_tick_s0 < 12'd960);
    comic_scene_s0  = (intro_tick_s0 < 12'd240) ? 2'd0 :
                      (intro_tick_s0 < 12'd480) ? 2'd1 :
                      (intro_tick_s0 < 12'd720) ? 2'd2 : 2'd3;
    it_page_s0      = intro_cover_s0 ? 3'd0 : (in_comic_s0 ? {1'b0, comic_scene_s0} : {1'b1, self_tut_s0[1:0]});

    it_cov_title_w  = intro_cover_s0 && (v_cnt >= 10'd24  && v_cnt < 10'd54);
    it_cov_sub_w    = intro_cover_s0 && (v_cnt >= 10'd76  && v_cnt < 10'd91);
    it_cov_cta_w    = intro_cover_s0 && (v_cnt >= 10'd364 && v_cnt < 10'd379);
    it_cov_note_w   = intro_cover_s0 && (v_cnt >= 10'd414 && v_cnt < 10'd429);

    it_band_title_w = !intro_cover_s0 && (v_cnt >= 10'd14 && v_cnt < 10'd44);
    it_band_cbody_w = in_comic_s0 &&
                      ((v_cnt >= 10'd348 && v_cnt < 10'd363) ||
                       (v_cnt >= 10'd370 && v_cnt < 10'd385) ||
                       (v_cnt >= 10'd392 && v_cnt < 10'd407));
    it_band_tbody_w = !intro_cover_s0 && !in_comic_s0 && (v_cnt >= 10'd96 && v_cnt < 10'd408) && (it_tsuby_r < 5'd15);
    it_band_btn_w   = !intro_cover_s0 && (v_cnt >= 10'd443 && v_cnt < 10'd458);

    it_x0_w       = 10'd60;
    it_pitch_m1_w = 5'd12;
    it_active_w   = 5'd12;
    it_max_cols_w = 6'd32;
    if (it_cov_title_w || it_band_title_w) begin
      it_x0_w = 10'd60; it_pitch_m1_w = 5'd25; it_active_w = 5'd24; it_max_cols_w = 6'd20;
    end else if (it_cov_sub_w || it_cov_cta_w || it_cov_note_w || it_band_cbody_w) begin
      it_x0_w = 10'd112; it_pitch_m1_w = 5'd12; it_active_w = 5'd12; it_max_cols_w = 6'd32;
    end else if (it_band_tbody_w) begin
      it_x0_w = 10'd26; it_pitch_m1_w = 5'd12; it_active_w = 5'd12; it_max_cols_w = 6'd32;
    end else if (it_band_btn_w) begin
      it_x0_w       = in_comic_s0 ? 10'd523 : 10'd520;
      it_pitch_m1_w = 5'd12;
      it_active_w   = 5'd12;
      it_max_cols_w = in_comic_s0 ? 6'd6 : 6'd4;
    end

    it_en_s0          = 1'b0;
    it_row_s0         = 4'd0;
    it_col_s0         = 5'd0;
    it_gx_s0          = 4'd0;
    it_gy_s0          = 4'd0;
    it_wait_ov_s0     = 1'b0;
    it_use_tut_col_s0 = 1'b0;
    it_wait_idx_s0    = 2'd0;
    it_fg_s0          = 12'hFFF;
    it_dy_tmp_c       = 10'd0;

    if (intro_ui_s0 && h_cnt >= it_x0_w && it_col_r < it_max_cols_w && it_subx_r < it_active_w) begin
      if (it_cov_title_w) begin
        it_dy_tmp_c = v_cnt - 10'd24;
        it_en_s0    = 1'b1;
        it_row_s0   = 4'd5;
        it_col_s0   = it_col_r[4:0];
        it_gx_s0    = it_subx_r[4:1];
        it_gy_s0    = it_dy_tmp_c[4:1];
        it_fg_s0    = 12'hFD4;
      end else if (it_cov_sub_w) begin
        it_en_s0  = 1'b1;
        it_row_s0 = 4'd6;
        it_col_s0 = it_col_r[4:0];
        it_gx_s0  = it_subx_r[3:0];
        it_gy_s0  = v_cnt - 10'd76;
        it_fg_s0  = 12'h6EF;
      end else if (it_cov_cta_w) begin
        it_en_s0  = 1'b1;
        it_row_s0 = 4'd7;
        it_col_s0 = it_col_r[4:0];
        it_gx_s0  = it_subx_r[3:0];
        it_gy_s0  = v_cnt - 10'd364;
        it_fg_s0  = intro_tick_s0[4] ? 12'hFF4 : 12'hFFF;
      end else if (it_cov_note_w) begin
        it_en_s0  = 1'b1;
        it_row_s0 = 4'd8;
        it_col_s0 = it_col_r[4:0];
        it_gx_s0  = it_subx_r[3:0];
        it_gy_s0  = v_cnt - 10'd414;
        it_fg_s0  = 12'hBCD;
      end else if (it_band_title_w) begin
        // 1. Giant 2x Evangelion Title (row 0, 20 cols x 26 px pitch -> x=60..579, y=14..43)
        it_dy_tmp_c = v_cnt - 10'd14;
        it_en_s0    = 1'b1;
        it_row_s0   = 4'd0;
        it_col_s0   = it_col_r[4:0];
        it_gx_s0    = it_subx_r[4:1];
        it_gy_s0    = it_dy_tmp_c[4:1];
        if (in_comic_s0) begin
          unique case (comic_scene_s0)
            2'd0:    it_fg_s0 = 12'hFFF;
            2'd1:    it_fg_s0 = 12'hF64;
            2'd2:    it_fg_s0 = 12'hFD3;
            default: it_fg_s0 = 12'hF54;
          endcase
        end else begin
          unique case (self_tut_s0[1:0])
            2'd0:    it_fg_s0 = 12'h6EF;
            2'd1:    it_fg_s0 = 12'hFD4;
            2'd2:    it_fg_s0 = 12'hF79;
            default: it_fg_s0 = 12'h5F9;
          endcase
        end
      end else if (it_band_cbody_w) begin
        // 2. Comic Narration (3 rows x 32 cols, 13 px pitch, centered x=112..527)
        it_en_s0  = 1'b1;
        it_col_s0 = it_col_r[4:0];
        it_gx_s0  = it_subx_r[3:0];
        if (v_cnt < 10'd363) begin
          it_row_s0 = 4'd1; it_gy_s0 = v_cnt - 10'd348; it_fg_s0 = 12'hFFE;
        end else if (v_cnt < 10'd385) begin
          it_row_s0 = 4'd2; it_gy_s0 = v_cnt - 10'd370; it_fg_s0 = 12'hFFE;
        end else begin
          it_row_s0 = 4'd3; it_gy_s0 = v_cnt - 10'd392; it_fg_s0 = 12'hFC5;
        end
      end else if (it_band_tbody_w) begin
        // 3. Tutorial Card Body (13 rows x 32 cols, per-character semantic colors from distributed ROM!)
        it_en_s0          = 1'b1;
        it_row_s0         = it_trow_r;
        it_col_s0         = it_col_r[4:0];
        it_gx_s0          = it_subx_r[3:0];
        it_gy_s0          = it_tsuby_r[3:0];
        it_use_tut_col_s0 = 1'b1;
        it_fg_s0          = 12'hEEF;
      end else if (it_band_btn_w) begin
        // 4. Bottom-right button label (row 15, cols 26..31)
        it_en_s0  = 1'b1;
        it_row_s0 = 4'd15;
        it_col_s0 = 5'd26 + it_col_r[4:0];
        it_gx_s0  = it_subx_r[3:0];
        it_gy_s0  = v_cnt - 10'd443;
        if (!in_comic_s0 && self_done_s0) begin
          it_wait_ov_s0  = 1'b1;
          it_wait_idx_s0 = it_col_r[1:0];
          it_fg_s0       = 12'h6FB;
        end else begin
          it_fg_s0 = in_comic_s0 ? 12'hFD4 : ((self_tut_s0[1:0] == 2'd3) ? 12'hFF5 : 12'h7EF);
        end
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      it_col_r   <= 6'd0;
      it_subx_r  <= 5'd0;
      it_trow_r  <= 4'd1;
      it_tsuby_r <= 5'd0;
    end else if (pix_en) begin
      // Horizontal text grid step
      if (h_cnt + 10'd1 == it_x0_w) begin
        it_col_r  <= 6'd0;
        it_subx_r <= 5'd0;
      end else if (h_cnt >= it_x0_w && it_col_r < it_max_cols_w) begin
        if (it_subx_r == it_pitch_m1_w) begin
          it_subx_r <= 5'd0;
          it_col_r  <= it_col_r + 6'd1;
        end else begin
          it_subx_r <= it_subx_r + 5'd1;
        end
      end
      // Vertical tutorial row step (resets on last pixel of line 95 -> row 1 ready at line 96)
      if (h_cnt == 10'd799) begin
        if (v_cnt == 10'd95) begin
          it_trow_r  <= 4'd1;
          it_tsuby_r <= 5'd0;
        end else if (v_cnt >= 10'd96 && v_cnt < 10'd407) begin
          if (it_tsuby_r == 5'd23) begin
            it_tsuby_r <= 5'd0;
            it_trow_r  <= it_trow_r + 4'd1;
          end else begin
            it_tsuby_r <= it_tsuby_r + 5'd1;
          end
        end
      end
    end
  end

  logic        it_op_s3;
  logic [11:0] it_rgb_s3;

  intro_text_rom u_intro_txt (
    .clk               (clk),
    .en                (pix_en),
    .page_en           (it_en_s0),
    .page_id           (it_page_s0),
    .cell_row          (it_row_s0),
    .cell_col          (it_col_s0),
    .gly_x             (it_gx_s0),
    .gly_y             (it_gy_s0),
    .use_wait_override (it_wait_ov_s0),
    .wait_char_idx     (it_wait_idx_s0),
    .use_tut_col       (it_use_tut_col_s0),
    .fg_rgb_in         (it_fg_s0),
    .opaque_s3         (it_op_s3),
    .rgb_s3            (it_rgb_s3)
  );

  // --------------------------------------------------------------------------
  // Stage 1 (pix_en): Latch World & Screen Coordinates + Single Shared VBlank calc_ratio_q4
  // --------------------------------------------------------------------------
  px_t        wx_s1, wy_s1;
  logic [9:0] hc_s1, vc_s1;
  logic       intro_cover_s1, intro_ui_s1, spawn_flash_s1, in_comic_s1, self_done_s1, opp_done_s1, dead_s1;
  logic [1:0] comic_scene_s1;
  logic [2:0] self_tut_s1;
  logic [11:0] intro_tick_s1;
  logic [6:0] spawn_cnt_s1;
  logic [3:0] h_hp_q4_r [NUM_HEROES];
  logic [3:0] t_hp_q4_r [NUM_TOWERS];
  logic [3:0] n_hp_q4_r [NUM_NEXUS];
  logic [9:0] self_sx_r, self_sy_r;
  logic signed [6:0] aim_ux_r, aim_uy_r;
  logic signed [6:0] aim_uwx_r, aim_uwy_r;
  logic signed [6:0] ychg_ux_r, ychg_uy_r;
  logic [9:0]        ywarp_len_r;

  logic [4:0] aim_dir32_w, ychg_dir_w, wang_vdir_w, vblank_dir_w;
  logic signed [6:0] vblank_cos_w, vblank_sin_w;
  spx_t       vdir_dx_w, vdir_dy_w;
  logic [12:0] ywarp_d_w;
  hp_t        vga_q4_num_w, vga_q4_den_w;
  logic [3:0] vga_q4_out_w, vga_lvl_d_w;
  px_t        self_vx_w, self_vy_w;
  px_t        y_cur_vx_w, y_cur_vy_w, y_src_vx_w, y_src_vy_w;

  always_comb begin
    self_vx_w  = to_vx(state.heroes[VIEWER_IDX].x);
    self_vy_w  = to_vy(state.heroes[VIEWER_IDX].y);
    y_cur_vx_w = to_vx(state.heroes[1].x);
    y_cur_vy_w = to_vy(state.heroes[1].y);
    y_src_vx_w = to_vx(state.heroes[1].aim_x);
    y_src_vy_w = to_vy(state.heroes[1].aim_y);

    // Single shared vec_to_dir32 muxed across v_cnt 481 (cursor) & 482 (Yang warp)
    if (v_cnt == 10'd482) begin
      vdir_dx_w = $signed({1'b0, y_cur_vx_w}) - $signed({1'b0, y_src_vx_w});
      vdir_dy_w = $signed({1'b0, y_cur_vy_w}) - $signed({1'b0, y_src_vy_w});
    end else begin
      vdir_dx_w = $signed({3'b0, cursor_x}) - $signed({3'b0, self_sx_r});
      vdir_dy_w = $signed({4'b0, cursor_y}) - $signed({3'b0, self_sy_r});
    end
    aim_dir32_w = vec_to_dir32(vdir_dx_w, vdir_dy_w);
    ywarp_d_w   = oct_dist(y_src_vx_w, y_src_vy_w, y_cur_vx_w, y_cur_vy_w);
    ychg_dir_w  = (state.heroes[1].anim_state == ANIM_LMB_CHARGE)
                  ? (VIEW_FLIP ? (state.heroes[1].aim_x[4:0] ^ 5'd16) : state.heroes[1].aim_x[4:0])
                  : aim_dir32_w;
    wang_vdir_w  = VIEW_FLIP ? (state.heroes[0].aim_x[4:0] ^ 5'd16) : state.heroes[0].aim_x[4:0];
    vblank_dir_w = (v_cnt == 10'd481) ? aim_dir32_w :
                   (v_cnt == 10'd482) ? ychg_dir_w  : wang_vdir_w;
    vblank_cos_w = dir32_cos_q5(vblank_dir_w);
    vblank_sin_w = dir32_sin_q5(vblank_dir_w);
    vga_lvl_d_w  = (v_cnt[3:0] == 4'd6)
                   ? ((state.heroes[0].level > 4'd1) ? (state.heroes[0].level - 4'd1) : 4'd0)
                   : ((state.heroes[1].level > 4'd1) ? (state.heroes[1].level - 4'd1) : 4'd0);

    case (v_cnt[3:0])
      4'd6:    begin vga_q4_num_w = state.heroes[0].hp;                        vga_q4_den_w = 14'd2600 + {2'd0, vga_lvl_d_w, 8'd0} + {8'd0, vga_lvl_d_w, 2'd0}; end
      4'd7:    begin vga_q4_num_w = state.heroes[1].hp;                        vga_q4_den_w = 14'd2000 + {3'd0, vga_lvl_d_w, 7'd0} + {4'd0, vga_lvl_d_w, 6'd0} + {7'd0, vga_lvl_d_w, 3'd0}; end
      4'd8:    begin vga_q4_num_w = {1'b0, state.towers[0].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd9:    begin vga_q4_num_w = {1'b0, state.towers[1].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd10:   begin vga_q4_num_w = {1'b0, state.towers[2].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd11:   begin vga_q4_num_w = {1'b0, state.towers[3].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd12:   begin vga_q4_num_w = {1'b0, state.nexus_hp[0], 1'b0};           vga_q4_den_w = NEXUS_MAX_HP; end
      default: begin vga_q4_num_w = {1'b0, state.nexus_hp[1], 1'b0};           vga_q4_den_w = NEXUS_MAX_HP; end
    endcase
    vga_q4_out_w = calc_ratio_q4(vga_q4_num_w, vga_q4_den_w);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wx_s1 <= 12'd0;
      wy_s1 <= 12'd0;
      hc_s1 <= 10'd0;
      vc_s1 <= 10'd0;
      intro_cover_s1 <= 1'b0;
      intro_ui_s1    <= 1'b0;
      spawn_flash_s1 <= 1'b0;
      in_comic_s1    <= 1'b0;
      self_done_s1   <= 1'b0;
      opp_done_s1    <= 1'b0;
      comic_scene_s1 <= 2'd0;
      self_tut_s1    <= 3'd0;
      intro_tick_s1  <= 12'd0;
      spawn_cnt_s1   <= 7'd0;
      dead_s1        <= 1'b0;
      h_hp_q4_r[0] <= 4'd15; h_hp_q4_r[1] <= 4'd15;
      t_hp_q4_r[0] <= 4'd15; t_hp_q4_r[1] <= 4'd15;
      t_hp_q4_r[2] <= 4'd15; t_hp_q4_r[3] <= 4'd15;
      n_hp_q4_r[0] <= 4'd15; n_hp_q4_r[1] <= 4'd15;
      self_sx_r <= 10'd320;
      self_sy_r <= 10'd240;
      aim_ux_r    <= 7'sd0;
      aim_uy_r    <= -7'sd32;
      aim_uwx_r   <= 7'sd0;
      aim_uwy_r   <= -7'sd32;
      ychg_ux_r   <= 7'sd0;
      ychg_uy_r   <= -7'sd32;
      ywarp_len_r <= 10'd0;
    end else if (pix_en) begin
      wx_s1 <= {2'b0, cam_x} + {2'b0, h_cnt};
      wy_s1 <= {1'b0, cam_y} + {2'b0, v_cnt};
      hc_s1 <= h_cnt;
      vc_s1 <= v_cnt;
      intro_cover_s1 <= intro_cover_s0;
      intro_ui_s1    <= intro_ui_s0;
      spawn_flash_s1 <= spawn_flash_s0;
      in_comic_s1    <= in_comic_s0;
      self_done_s1   <= self_done_s0;
      opp_done_s1    <= opp_done_s0;
      comic_scene_s1 <= comic_scene_s0;
      self_tut_s1    <= self_tut_s0;
      intro_tick_s1  <= intro_tick_s0;
      spawn_cnt_s1   <= spawn_cnt_s0;
      dead_s1        <= viewer_dead_w;

      if (h_cnt == 10'd0) begin
        if (v_cnt == 10'd480) begin
          self_sx_r <= self_vx_w[9:0] - cam_x;
          self_sy_r <= self_vy_w[9:0] - cam_y[9:0];
        end else if (v_cnt == 10'd481) begin
          aim_ux_r  <= vblank_cos_w;
          aim_uy_r  <= vblank_sin_w;
        end else if (v_cnt == 10'd482) begin
          ychg_ux_r   <= vblank_cos_w;
          ychg_uy_r   <= vblank_sin_w;
          ywarp_len_r <= (state.heroes[1].anim_state == ANIM_LMB_CHARGE) ? 10'd0 :
                         ((ywarp_d_w > 13'd200) ? 10'd200 : ywarp_d_w[9:0]);
        end else if (v_cnt == 10'd483) begin
          aim_uwx_r <= vblank_cos_w;
          aim_uwy_r <= vblank_sin_w;
        end else if (v_cnt == 10'd486) h_hp_q4_r[0] <= vga_q4_out_w;
        else if (v_cnt == 10'd487)     h_hp_q4_r[1] <= vga_q4_out_w;
        else if (v_cnt == 10'd488)     t_hp_q4_r[0] <= vga_q4_out_w;
        else if (v_cnt == 10'd489)     t_hp_q4_r[1] <= vga_q4_out_w;
        else if (v_cnt == 10'd490)     t_hp_q4_r[2] <= vga_q4_out_w;
        else if (v_cnt == 10'd491)     t_hp_q4_r[3] <= vga_q4_out_w;
        else if (v_cnt == 10'd492)     n_hp_q4_r[0] <= vga_q4_out_w;
        else if (v_cnt == 10'd493)     n_hp_q4_r[1] <= vga_q4_out_w;
      end
    end
  end

  // --------------------------------------------------------------------------
  // Stage 2: Combinational Hit-Tests, Animations, Damage Popups & HUD
  // --------------------------------------------------------------------------
  logic               spr_hit_c, spr_stealth_c;
  logic [1:0]         spr_mode_c, spr_tint_c;
  logic [4:0]         spr_slot_c;
  logic [2:0]         spr_pal_c;
  logic [5:0]         spr_px_x_c, spr_px_y_c;
  team_e              spr_team_c;
  // v7 Two-Layer Alpha-Blended VFX Pipeline:
  //   gfx_* = ground VFX (over tilemap, under sprites)
  //   ffx_* = foreground VFX (over sprites, under HP bars / popups / HUD)
  //   blind_lvl_c = 2-bit circular tunnel vignette (0=clear, 1=50%, 2=25%+red rim, 3=pitch black)
  logic               hpbar_hit_c, cursor_c, hud_hit_c, pop_hit_c;
  logic               gfx_hit_c, ffx_hit_c;
  logic [1:0]         gfx_blend_c, ffx_blend_c, blind_lvl_c;
  logic [11:0]        hpbar_rgb_c, gfx_rgb_c, ffx_rgb_c, hud_rgb_c, pop_rgb_c;

  logic [5:0]         hx_c, hy_c, hbx_c;
  logic [4:0]         mbx_c, mr_x_c, mr_y_c;
  logic [6:0]         nex_rx_c, nex_ry_c;
  logic [2:0]         vdir_c;
  logic [3:0]         h_row_c;
  logic [1:0]         h_col_c;
  px_t                by_draw_c;
  logic               hvis_c, h_is_stealthed_c;
  px_t                laser_sx, laser_sy, ysrc_vx_c, ysrc_vy_c, nex_x_c, nex_y_c;
  logic [3:0]         bq_c, bar_q_c, lp_c;
  logic [9:0]         rel_x_c, rel_l_c, rx_c;
  logic [2:0]         pip_c;
  logic               viewer_won_c;

  // DSP Unit 1: Self-centered true Euclidean circle (aim ring + circular 56px blind tunnel)
  logic signed [12:0] self_dx_s, self_dy_s;
  logic               self_in_r2_c;
  logic signed [8:0]  self_dx9_s, self_dy9_s;
  logic [16:0]        self_r2_w, self_r2_c, blind_bp_c;

  // DSP Unit 2: Shared AoE + Spawn double-flash true Euclidean circle
  logic               aoe_sel_hit_c, aoe_is_spawn_c;
  aoe_type_e          aoe_sel_type_c;
  px_t                aoe_sel_x_c, aoe_sel_y_c, sp1_vx_c, sp1_vy_c, sp2_vx_c, sp2_vy_c;
  logic [7:0]         aoe_sel_rad_c, spawn_rad_c;
  logic [2:0]         aoe_sel_age_c;
  logic signed [12:0] aoe_cand_dx_s, aoe_cand_dy_s, aoe_dx_s, aoe_dy_s;
  logic signed [8:0]  aoe_dx9_s, aoe_dy9_s;
  logic [7:0]         aoe_rad_in_c, aoe_wave_r_c;
  logic [15:0]        spawn_r2_w, aoe_rad2_c;
  logic [16:0]        aoe_r2_w, aoe_r2_c, aoe_wave_r2_c;
  logic [7:0]         aoe_adx_c, aoe_ady_c, aoe_amx_c, aoe_amn_c, aoe_adiff_c;
  logic [2:0]         aoe_jig_c;
  logic [4:0]         aoe_emb_c;
  logic               aoe_bolt_c, aoe_dash_c;
  logic [12:0]        sp1_adx_c, sp1_ady_c, sp2_adx_c, sp2_ady_c;
  logic               use_sp1_c;

  // DSP Unit 3: Shared Hero VFX circle (Wang / Yang / Yang departure) + Wang 32-dir projector
  logic [1:0]         hfx_sel_c; // 0=none, 1=wang, 2=yang, 3=yang_src
  px_t                hfx_ox_c, hfx_oy_c, wang_vx_c, wang_vy_c, yang_vx_c, yang_vy_c;
  logic               wang_vis_c, yang_vis_c, ywarp_active_c, wang_has_fx_c, yang_has_fx_c;
  logic [2:0]         w_anim_rem_c;
  logic [4:0]         y_anim_rem_c, y_reload_rem_c;
  logic [7:0]         hfx_rad_c, hfx_rc_c;
  logic [15:0]        hfx_rad2_w, hfx_rc_lo2_c, hfx_rc_hi2_c;
  logic signed [12:0] hfx_cand_dx_s, hfx_cand_dy_s, hfx_dx_s, hfx_dy_s;
  logic signed [7:0]  hfx_dx8_s, hfx_dy8_s;
  logic [14:0]        hfx_r2_w;
  logic [14:0]        hfx_r2_c;
  logic [7:0]         hfx_adx_c, hfx_ady_c;
  logic [10:0]        hfx_a7_c, hfx_a4_c, hfx_sdiff_c;
  logic [2:0]         y_rel_sec_c, y_rel_fill_c;
  logic               y_rel_gap_c;
  logic [6:0]         hfx_r1_c, hfx_r2_rad_c;
  logic [14:0]        hfx_r1_lo2_c, hfx_r1_hi2_c, hfx_r2_lo2_c, hfx_r2_hi2_c;
  logic [7:0]         stun_off_c, stun_dx_c;
  logic [12:0]        stun_dy_c;

  logic signed [15:0] wdir_along_w, wdir_perp_w;
  logic signed [15:0] wdir_along_s, wdir_perp_s;
  logic [15:0]        wdir_perp_abs_c;
  logic signed [8:0]  w_along_px;
  logic [7:0]         w_perp_px;
  logic signed [15:0] w_cres_lhs_s;
  logic               w_sweep_ok_c;
  logic signed [8:0]  w_sweep_lim_s;
  logic [7:0]         w_dash_w_c;

  // Aim animation & AoV directional skillshot arrow + Yang 死亡綻放 / warp ribbon projector
  logic [9:0]         cur_dx_c, cur_dy_c;
  logic [2:0]         cur_gap_c;
  logic               aim_in_box_c, ychg_active_c, ychg_in_box_c;
  px_t                ychg_ox_c, ychg_oy_c;
  logic [4:0]         ychg_rem_c;
  logic [9:0]         ychg_rail_w_c, ychg_rail_d_c;
  logic signed [12:0] aim_dx_s, aim_dy_s, ychg_dx_s, ychg_dy_s;
  logic signed [16:0] aim_along_w, aim_perp_w;
  logic signed [18:0] ychg_along_w, ychg_perp_w;
  logic signed [16:0] aim_along_s, aim_perp_s;
  logic signed [17:0] ychg_along_s, ychg_perp_s;
  logic [16:0]        aim_perp_abs_c;
  logic [17:0]        ychg_perp_abs_c;
  logic [9:0]         ychg_l_px, ychg_p_px;
  logic [7:0]         aim_l_px, aim_p_px, aim_dia_dl, aim_tip_rem, aim_tip_w;

  // DSP Unit 4: Universal directional projectile renderer (ALL 6 projectile types!)
  logic               pbeam_hit_c;
  proj_type_e         pbeam_type_c;
  team_e              pbeam_team_c;
  logic signed [7:0]  pbeam_dx_s, pbeam_dy_s;
  logic signed [6:0]  pbeam_ux_s, pbeam_uy_s;
  logic [4:0]         pbeam_dir_c;
  logic signed [15:0] pbeam_along_w, pbeam_perp_w;
  logic signed [15:0] pbeam_along_s, pbeam_perp_s;
  logic [15:0]        pbeam_perp_abs_c;
  logic signed [8:0]  pbeam_l_px;
  logic [7:0]         pbeam_p_px;
  px_t                wx_p64_c, wy_p64_c, p_dx_c, p_dy_c;
  logic [2:0]         p_win_idx_c;
  logic [6:0]         p_win_dx_c, p_win_dy_c;
  logic               p_in_box_c;

  // Top-Left Vision-Aware Minimap VBlank BRAM Composer (64x96 -> 1 RAMB36, ~220 LUTs!)
  // Updates all 6,144 pixels every 60 Hz frame during VBlank (13 clks/px = 79,872 < 144,000 clks)
  // Format per pixel: [3] = mm_vis_raw, [2:0] = entity code (0=terrain, 1=ally hero, 2=enemy hero,
  //                   3=ally tower/nexus, 4=enemy tower/nexus, 5=ally min/vang, 6=enemy min/vang, 7=boss)
  (* ram_style = "block" *) logic [3:0] mm_fb_ram [0:8191];
  logic [3:0]  mm_fb_s1;
  logic        mm_busy_r;
  logic [5:0]  mm_wx_r;
  logic [6:0]  mm_wy_r;
  logic [3:0]  mm_step_r;
  logic        mm_acc_vis_r;
  logic [2:0]  mm_acc_ent_r;

  // Two shared 6-bit/7-bit comparators time-multiplexed across all 26 world entities
  // 3-stage 100 MHz pipeline:
  //   Stage A: entity mux -> *_r
  //   Stage B: 6/7-bit abs-diff + add + range check -> *_hit_r
  //   Stage C: priority accumulator + BRAM commit (7.2ns / 2.3ns split -> +2.5ns slack!)
  logic [5:0]  mma_ex, mmb_ex, mma_ex_r, mmb_ex_r, mma_dx, mmb_dx, mm_wx_d1, mm_wx_d2;
  logic [6:0]  mma_ey, mmb_ey, mma_ey_r, mmb_ey_r, mma_dy, mmb_dy, mm_wy_d1, mm_wy_d2;
  logic [7:0]  mma_sum, mmb_sum;
  logic [3:0]  mma_mr, mmb_mr, mma_mr_r, mmb_mr_r;
  logic [4:0]  mma_md, mmb_md, mma_md_r, mmb_md_r;
  logic [3:0]  mm_step_d1, mm_step_d2;
  logic        ent_same_bush_w;
  logic        world_in_vis_c, w_same_bush_c, w_self_circ_c;
  logic [11:0] w_xw_s1, w_yw_s1;
  logic        aim_l_ready_c, aim_r_ready_c, can_aim_c, show_aim_arrow_c, wang_rmb_prev_c, yang_lmb_prev_c;
  logic [4:0]  rs_val_c;
  logic [3:0]  rs_tens_c, rs_ones_c;
  logic [9:0]  rs_bar_w_c;
  logic        mma_act, mma_ally, mmb_act, mmb_ally;
  logic        mma_act_r, mma_ally_r, mmb_act_r, mmb_ally_r, mm_busy_d1, mm_busy_d2;
  logic        mma_vis_hit, mma_dot_hit, mmb_vis_hit, mmb_dot_hit;
  logic        mma_vis_hit_r, mma_dot_hit_r, mma_ally_d2;
  logic        mmb_vis_hit_r, mmb_dot_hit_r, mmb_ally_d2;
  logic        mm_nxt_vis_w;
  logic [2:0]  mm_nxt_ent_w;
  minion_net_t mma_min_w, mmb_min_w;

  // Stage A combinational entity selector (registered before comparator!)
  always_comb begin
    mma_min_w   = state.minions[{mm_step_r[2:0], 1'b0}];
    mmb_min_w   = state.minions[{mm_step_r[2:0], 1'b1}];
    mma_act     = 1'b0; mma_ally = 1'b0; mma_ex = 6'd0; mma_ey = 7'd0; mma_mr = 4'd0; mma_md = 5'd0;
    mmb_act     = 1'b0; mmb_ally = 1'b0; mmb_ex = 6'd0; mmb_ey = 7'd0; mmb_mr = 4'd0; mmb_md = 5'd0;

    if (!mm_step_r[3]) begin
      // Steps 0..7: 2 Minions per clock (all 16 minions in 8 clocks!)
      mma_act  = mma_min_w.active;
      mma_ally = (mma_min_w.team == VIEWER_TEAM);
      mma_ex   = mma_min_w.x[9:4];
      mma_ey   = mma_min_w.y[10:4];
      mma_mr   = (mma_min_w.mtype == MINION_MELEE) ? 4'd5 : (mma_min_w.mtype == MINION_RANGED) ? 4'd6 : 4'd7;
      mma_md   = (mma_min_w.mtype == MINION_MELEE) ? 5'd7 : (mma_min_w.mtype == MINION_RANGED) ? 5'd9 : 5'd10;

      mmb_act  = mmb_min_w.active;
      mmb_ally = (mmb_min_w.team == VIEWER_TEAM);
      mmb_ex   = mmb_min_w.x[9:4];
      mmb_ey   = mmb_min_w.y[10:4];
      mmb_mr   = (mmb_min_w.mtype == MINION_MELEE) ? 4'd5 : (mmb_min_w.mtype == MINION_RANGED) ? 4'd6 : 4'd7;
      mmb_md   = (mmb_min_w.mtype == MINION_MELEE) ? 5'd7 : (mmb_min_w.mtype == MINION_RANGED) ? 5'd9 : 5'd10;
    end else begin
      case (mm_step_r)
        4'd8: begin // Boss + Vanguard
          mma_act  = state.boss.alive;
          mma_ex   = state.boss.x[9:4];
          mma_ey   = state.boss.y[10:4];

          mmb_act  = state.vanguard.active;
          mmb_ally = (state.vanguard.team == VIEWER_TEAM);
          mmb_ex   = state.vanguard.x[9:4];
          mmb_ey   = state.vanguard.y[10:4];
          mmb_mr   = 4'd7; mmb_md = 5'd10;
        end
        4'd9: begin // 1P Towers 0 & 1 (9-cell = 144 px vision for 1P)
          mma_act  = state.towers[0].alive; mma_ally = (VIEWER_TEAM == TEAM_1P);
          mma_ex   = TOWER_X[0][9:4];       mma_ey   = TOWER_Y[0][10:4];
          mma_mr   = 4'd9;                  mma_md   = 5'd13;

          mmb_act  = state.towers[1].alive; mmb_ally = (VIEWER_TEAM == TEAM_1P);
          mmb_ex   = TOWER_X[1][9:4];       mmb_ey   = TOWER_Y[1][10:4];
          mmb_mr   = 4'd9;                  mmb_md   = 5'd13;
        end
        4'd10: begin // 2P Towers 2 & 3 (9-cell = 144 px vision for 2P)
          mma_act  = state.towers[2].alive; mma_ally = (VIEWER_TEAM == TEAM_2P);
          mma_ex   = TOWER_X[2][9:4];       mma_ey   = TOWER_Y[2][10:4];
          mma_mr   = 4'd9;                  mma_md   = 5'd13;

          mmb_act  = state.towers[3].alive; mmb_ally = (VIEWER_TEAM == TEAM_2P);
          mmb_ex   = TOWER_X[3][9:4];       mmb_ey   = TOWER_Y[3][10:4];
          mmb_mr   = 4'd9;                  mmb_md   = 5'd13;
        end
        4'd11: begin // 1P & 2P Nexuses (10-cell = 160 px vision for allied nexus)
          mma_act  = (state.nexus_hp[0] > 12'd0); mma_ally = (VIEWER_TEAM == TEAM_1P);
          mma_ex   = NEXUS_1P_X[9:4];             mma_ey   = NEXUS_1P_Y[10:4];
          mma_mr   = 4'd10;                       mma_md   = 5'd14;

          mmb_act  = (state.nexus_hp[1] > 12'd0); mmb_ally = (VIEWER_TEAM == TEAM_2P);
          mmb_ex   = NEXUS_2P_X[9:4];             mmb_ey   = NEXUS_2P_Y[10:4];
          mmb_mr   = 4'd10;                       mmb_md   = 5'd14;
        end
        default: begin // Step 12: Allied Hero (9-cell = 144 px vision) + Enemy Hero
          mma_act  = state.heroes[VIEWER_IDX].alive; mma_ally = 1'b1;
          mma_ex   = state.heroes[VIEWER_IDX].x[9:4];
          mma_ey   = state.heroes[VIEWER_IDX].y[10:4];
          mma_mr   = 4'd9; mma_md = 5'd13;

          mmb_act  = state.heroes[ENEMY_IDX].alive && state.heroes[ENEMY_IDX].revealed;
          mmb_ally = 1'b0;
          mmb_ex   = state.heroes[ENEMY_IDX].x[9:4];
          mmb_ey   = state.heroes[ENEMY_IDX].y[10:4];
        end
      endcase
    end
  end

  // Stage B combinational distance comparator (registered into *_hit_r!)
  always_comb begin
    mma_dx      = (mm_wx_d1 >= mma_ex_r) ? (mm_wx_d1 - mma_ex_r) : (mma_ex_r - mm_wx_d1);
    mma_dy      = (mm_wy_d1 >= mma_ey_r) ? (mm_wy_d1 - mma_ey_r) : (mma_ey_r - mm_wy_d1);
    mma_sum     = {2'b0, mma_dx} + {1'b0, mma_dy};
    mma_vis_hit = mma_act_r && mma_ally_r && (mma_dx <= {2'd0, mma_mr_r}) && (mma_dy <= {3'd0, mma_mr_r}) && (mma_sum <= {3'd0, mma_md_r});
    mma_dot_hit = mma_act_r && ((!mm_step_d1[3]) ? (mma_sum <= 8'd1) : (mma_dx <= 6'd1 && mma_dy <= 7'd1));

    mmb_dx      = (mm_wx_d1 >= mmb_ex_r) ? (mm_wx_d1 - mmb_ex_r) : (mmb_ex_r - mm_wx_d1);
    mmb_dy      = (mm_wy_d1 >= mmb_ey_r) ? (mm_wy_d1 - mmb_ey_r) : (mmb_ey_r - mm_wy_d1);
    mmb_sum     = {2'b0, mmb_dx} + {1'b0, mmb_dy};
    mmb_vis_hit = mmb_act_r && mmb_ally_r && (mmb_dx <= {2'd0, mmb_mr_r}) && (mmb_dy <= {3'd0, mmb_mr_r}) && (mmb_sum <= {3'd0, mmb_md_r});
    mmb_dot_hit = mmb_act_r && ((!mm_step_d1[3]) ? (mmb_sum <= 8'd1) : (mmb_dx <= 6'd1 && mmb_dy <= 7'd1));
  end

  // Stage C combinational priority accumulator -> BRAM commit (tiny ~2.3 ns path!)
  always_comb begin
    mm_nxt_vis_w = mm_acc_vis_r || mma_vis_hit_r || mmb_vis_hit_r;
    mm_nxt_ent_w = mm_acc_ent_r;

    if (!mm_step_d2[3]) begin
      if (mma_dot_hit_r)      mm_nxt_ent_w = mma_ally_d2 ? 3'd5 : ((mm_nxt_ent_w == 3'd5) ? 3'd5 : 3'd6);
      if (mmb_dot_hit_r)      mm_nxt_ent_w = mmb_ally_d2 ? 3'd5 : ((mm_nxt_ent_w == 3'd5) ? 3'd5 : 3'd6);
    end else if (mm_step_d2 == 4'd8) begin
      if (mmb_dot_hit_r)      mm_nxt_ent_w = mmb_ally_d2 ? 3'd5 : 3'd6;
      if (mma_dot_hit_r)      mm_nxt_ent_w = 3'd7; // Boss
    end else if (mm_step_d2 == 4'd9 || mm_step_d2 == 4'd10 || mm_step_d2 == 4'd11) begin
      if (mma_dot_hit_r)      mm_nxt_ent_w = mma_ally_d2 ? 3'd3 : 3'd4;
      if (mmb_dot_hit_r)      mm_nxt_ent_w = mmb_ally_d2 ? 3'd3 : 3'd4;
    end else begin
      if (mmb_dot_hit_r) mm_nxt_ent_w = 3'd2; // Enemy Hero (already team-vision + bush + attack-reveal gated!)
      if (mma_dot_hit_r) mm_nxt_ent_w = 3'd1; // Allied Hero (highest priority!)
    end
  end

  assign ent_same_bush_w = state.heroes[VIEWER_IDX].alive &&
                           (state.heroes[VIEWER_IDX].bush_id != 3'd0) &&
                           (mm_tile_s1 == T_BUSH) &&
                           (calc_bush_id(T_BUSH, ent_x_d1_r, ent_y_d1_r) == state.heroes[VIEWER_IDX].bush_id);

  always_ff @(posedge clk) begin
    if (mm_busy_d2 && mm_step_d2 == 4'd12)
      mm_fb_ram[{mm_wy_d2, mm_wx_d2}] <= {mm_nxt_vis_w, mm_nxt_ent_w};
    if (pix_en)
      mm_fb_s1 <= mm_fb_ram[mm_fb_addr_mux_s0];
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      mm_busy_r     <= 1'b0;
      mm_wx_r       <= 6'd0;
      mm_wy_r       <= 7'd0;
      mm_step_r     <= 4'd0;
      mm_busy_d1    <= 1'b0;
      mm_wx_d1      <= 6'd0;
      mm_wy_d1      <= 7'd0;
      mm_step_d1    <= 4'd0;
      mma_act_r     <= 1'b0; mma_ally_r <= 1'b0; mma_ex_r <= 6'd0; mma_ey_r <= 7'd0; mma_mr_r <= 4'd0; mma_md_r <= 5'd0;
      mmb_act_r     <= 1'b0; mmb_ally_r <= 1'b0; mmb_ex_r <= 6'd0; mmb_ey_r <= 7'd0; mmb_mr_r <= 4'd0; mmb_md_r <= 5'd0;
      mm_busy_d2    <= 1'b0;
      mm_wx_d2      <= 6'd0;
      mm_wy_d2      <= 7'd0;
      mm_step_d2    <= 4'd0;
      mma_vis_hit_r <= 1'b0; mma_dot_hit_r <= 1'b0; mma_ally_d2 <= 1'b0;
      mmb_vis_hit_r <= 1'b0; mmb_dot_hit_r <= 1'b0; mmb_ally_d2 <= 1'b0;
      mm_acc_vis_r  <= 1'b0;
      mm_acc_ent_r  <= 3'd0;
      ent_scan_pending_r <= 1'b0;
      ent_scan_busy_r    <= 1'b0;
      ent_scan_d1_r      <= 1'b0;
      ent_scan_idx_r     <= 5'd0;
      ent_scan_idx_d1_r  <= 5'd0;
      ent_x_d1_r         <= 6'd0;
      ent_y_d1_r         <= 7'd0;
      ent_vis_r          <= 19'd0;
    end else if (pix_en && h_cnt == 10'd0 && v_cnt == 10'd480) begin
      mm_busy_r          <= 1'b1;
      mm_wx_r            <= 6'd0;
      mm_wy_r            <= 7'd0;
      mm_step_r          <= 4'd0;
      mm_busy_d1         <= 1'b0;
      mm_busy_d2         <= 1'b0;
      mm_acc_vis_r       <= 1'b0;
      mm_acc_ent_r       <= 3'd0;
      ent_scan_pending_r <= 1'b0;
      ent_scan_busy_r    <= 1'b0;
      ent_scan_d1_r      <= 1'b0;
    end else begin
      // Stage A -> Stage B register transfer
      mm_busy_d1 <= mm_busy_r;
      mm_wx_d1   <= mm_wx_r;
      mm_wy_d1   <= mm_wy_r;
      mm_step_d1 <= mm_step_r;
      mma_act_r  <= mma_act;  mma_ally_r <= mma_ally; mma_ex_r <= mma_ex; mma_ey_r <= mma_ey; mma_mr_r <= mma_mr; mma_md_r <= mma_md;
      mmb_act_r  <= mmb_act;  mmb_ally_r <= mmb_ally; mmb_ex_r <= mmb_ex; mmb_ey_r <= mmb_ey; mmb_mr_r <= mmb_mr; mmb_md_r <= mmb_md;

      // Stage B -> Stage C register transfer
      mm_busy_d2    <= mm_busy_d1;
      mm_wx_d2      <= mm_wx_d1;
      mm_wy_d2      <= mm_wy_d1;
      mm_step_d2    <= mm_step_d1;
      mma_vis_hit_r <= mma_vis_hit; mma_dot_hit_r <= mma_dot_hit; mma_ally_d2 <= mma_ally_r;
      mmb_vis_hit_r <= mmb_vis_hit; mmb_dot_hit_r <= mmb_dot_hit; mmb_ally_d2 <= mmb_ally_r;

      // Stage A pixel/step generator
      if (mm_busy_r) begin
        if (mm_step_r == 4'd12) begin
          mm_step_r <= 4'd0;
          if (mm_wx_r == 6'd63) begin
            mm_wx_r <= 6'd0;
            if (mm_wy_r == 7'd95) mm_busy_r <= 1'b0;
            else                  mm_wy_r   <= mm_wy_r + 7'd1;
          end else begin
            mm_wx_r <= mm_wx_r + 6'd1;
          end
        end else begin
          mm_step_r <= mm_step_r + 4'd1;
        end
      end

      // Stage C accumulator update / clear on BRAM commit
      if (mm_busy_d2) begin
        if (mm_step_d2 == 4'd12) begin
          mm_acc_vis_r <= 1'b0;
          mm_acc_ent_r <= 3'd0;
          if (mm_wx_d2 == 6'd63 && mm_wy_d2 == 7'd95)
            ent_scan_pending_r <= 1'b1;
        end else begin
          mm_acc_vis_r <= mm_nxt_vis_w;
          mm_acc_ent_r <= mm_nxt_ent_w;
        end
      end

      // Post-minimap VBlank 19-entity vision scan (16 minions + boss + vanguard + enemy hero)
      if (pix_en) begin
        if (ent_scan_d1_r)
          ent_vis_r[ent_scan_idx_d1_r] <= mm_fb_s1[3] && ((mm_tile_s1 != T_BUSH) || ent_same_bush_w);

        if (ent_scan_pending_r) begin
          ent_scan_pending_r <= 1'b0;
          ent_scan_busy_r    <= 1'b1;
          ent_scan_idx_r     <= 5'd0;
          ent_scan_d1_r      <= 1'b0;
        end else if (ent_scan_busy_r) begin
          ent_scan_d1_r     <= 1'b1;
          ent_scan_idx_d1_r <= ent_scan_idx_r;
          ent_x_d1_r        <= ent_x_s0[9:4];
          ent_y_d1_r        <= ent_y_s0[10:4];
          if (ent_scan_idx_r == 5'd18)
            ent_scan_busy_r <= 1'b0;
          else
            ent_scan_idx_r  <= ent_scan_idx_r + 5'd1;
        end else begin
          ent_scan_d1_r <= 1'b0;
        end
      end
    end
  end

  // Minimap active-display temps (tiny 1-cycle lookup from mm_fb_s1 + mm_tile_s1!)
  logic [5:0]         mm_x_c, mm_xw_c, bush_col_c;
  logic [6:0]         mm_y_c, mm_yw_c, bush_row_c;
  logic               mm_same_bush_c, mm_vis_c, in_mm_box_c, disp_same_bush_c;

  // Structure attack-range circle temps (single shared 9-bit DSP r2 -> zero overlap!)
  logic               str_rng_hit_c, str_rng_is_nex_c, str_rng_ally_c;
  logic signed [12:0] str_dx_s, str_dy_s;
  logic signed [8:0]  str_dx9_s, str_dy9_s;
  logic [16:0]        str_r2_w;
  px_t                str_cx_v, str_cy_v;

  // Level badge & text rendering temps
  logic [3:0]         lv_dx_c, lv_dy_c, lv_val_c, lv_ones_c;
  logic               lv_tens_c, lv_px_c;
  px_t                wx_p16_c, wy_p16_c, m_dx_c, m_dy_c;
  logic               m_hp_hit_c, m_sp_hit_c;
  logic [3:0]         m_hp_idx_c, m_sp_idx_c;
  px_t                wx_p32_c, wy_p32_c, t_dx_c, t_dy_c;
  logic               t_hp_hit_c, t_sp_hit_c;
  logic [1:0]         t_hp_idx_c, t_sp_idx_c;
  logic [4:0]         t_hbx_c;
  logic [5:0]         t_sx_c, t_sy_c;
  px_t                wx_m10_c, wy_p18_c, pop_dx_c, pop_dy_c;
  logic               pop_win_hit_c;
  logic [1:0]         pop_win_idx_c;
  logic [4:0]         pop_win_rx_c;
  logic [2:0]         pop_win_ry_c;
  px_t                pop_bx_c, pop_by_c;
  logic [4:0]         pop_rx_c, pop_ry_c;
  logic [2:0]         pop_ci_c;
  logic [4:0]         pop_ch_c;
  logic [15:0]        pop_bcd_c;
  logic               pop_has3_c, pop_has2_c, pop_has1_c;

  // Target Info HUD temps
  target_hud_t        thud_c;
  logic [8:0]         tx_rel_c;
  logic [4:0]         ty_rel_c;
  logic [4:0]         t_ch_c;
  logic [3:0]         t_char_slot_c;
  logic [1:0]         t_col_c;
  logic [2:0]         t_row_c;
  logic [3:0]         t_bar_q_c;
  logic               t_hp_has4_c, t_hp_has3_c, t_hp_has2_c, t_hp_has1_c;
  logic               t_mx_has4_c, t_mx_has3_c, t_mx_has2_c, t_mx_has1_c;
  logic               thud_god_c, pop_god_c;
  // Bottom HUD skill card & ammo label temps
  logic [1:0]         sk_slot_c;
  logic [5:0]         sk_x_c;
  logic [4:0]         sk_y_c;
  logic               sk_hit_c, sk_locked_c, sk_rdy_c, sk_no_ammo_c, sk_usable_c;
  logic [11:0]        sk_accent_c, sk_border_c, sk_icon_c;
  logic [2:0]         sk_ci_c;
  logic [1:0]         sk_cx_c;
  logic [4:0]         sk_ch_c;
  logic [5:0]         sk_tx_x0_c, sk_tx_off_c, sk_cd_sec_c, sk_cd_disp_c;
  logic [2:0]         sk_cd_tens_c;
  logic [3:0]         sk_cd_ones_c;
  logic [5:0]         tm_x_c;
  logic [4:0]         tm_y_c;
  logic               tm_has3_c, tm_has2_c, tm_has1_c;
  logic [5:0]         am_x_c, am_tx_x0_c, am_tx_off_c;
  logic [2:0]         am_ci_c;
  logic [1:0]         am_cx_c;
  logic [4:0]         am_ch_c;

  // Attack slash direction helper + single shared glyph request (1 font_3x5_px total!)
  logic               slash_side_c;
  logic               g_req_c, g_is_pop_c, g_is_hud_c, g_px_c;
  logic [4:0]         g_ch_c;
  logic [2:0]         g_row_c;
  logic [1:0]         g_col_c;
  logic [11:0]        g_fg_c;
  logic               yang_laser_box_c;
  px_t                ln_px, ln_py, ln_sx, ln_sy, ln_ex, ln_ey;
  px_t                hx_v, hy_v, self_x_v, self_y_v, ax_v, ay_v, px_v, py_v;
  px_t                bx_v, by_v, vx_v, vy_v, tx_v, ty_v, nx_v, ny_v, mx_v, my_v, mpx_v, mpy_v;
  px_t                pop_x_v, pop_y_v;

  // Stage 2A: Anchor/input selector feeding shared DSP48E1 blocks (zero comb loops!)
  always_comb begin
    self_x_v       = to_vx(state.heroes[VIEWER_IDX].x);
    self_y_v       = to_vy(state.heroes[VIEWER_IDX].y);
    wang_vx_c      = to_vx(state.heroes[0].x);
    wang_vy_c      = to_vy(state.heroes[0].y);
    yang_vx_c      = to_vx(state.heroes[1].x);
    yang_vy_c      = to_vy(state.heroes[1].y);
    ysrc_vx_c      = to_vx(state.heroes[1].aim_x);
    ysrc_vy_c      = to_vy(state.heroes[1].aim_y);
    laser_sx       = yang_vx_c;
    laser_sy       = yang_vy_c;
    sp1_vx_c       = to_vx(HERO_1P_SPAWN_X);
    sp1_vy_c       = to_vy(HERO_1P_SPAWN_Y);
    sp2_vx_c       = to_vx(HERO_2P_SPAWN_X);
    sp2_vy_c       = to_vy(HERO_2P_SPAWN_Y);
    sp1_adx_c      = (wx_s1 >= sp1_vx_c) ? (wx_s1 - sp1_vx_c) : (sp1_vx_c - wx_s1);
    sp1_ady_c      = (wy_s1 >= sp1_vy_c) ? (wy_s1 - sp1_vy_c) : (sp1_vy_c - wy_s1);
    sp2_adx_c      = (wx_s1 >= sp2_vx_c) ? (wx_s1 - sp2_vx_c) : (sp2_vx_c - wx_s1);
    sp2_ady_c      = (wy_s1 >= sp2_vy_c) ? (wy_s1 - sp2_vy_c) : (sp2_vy_c - wy_s1);
    use_sp1_c      = 1'b0;

    self_dx_s      = $signed({1'b0, wx_s1}) - $signed({1'b0, self_x_v});
    self_dy_s      = $signed({1'b0, wy_s1}) - $signed({1'b0, self_y_v});
    self_in_r2_c   = (self_dx_s >= -13'sd208 && self_dx_s <= 13'sd208 &&
                      self_dy_s >= -13'sd208 && self_dy_s <= 13'sd208);
    self_dx9_s     = self_in_r2_c ? self_dx_s[8:0] : 9'sd0;
    self_dy9_s     = self_in_r2_c ? self_dy_s[8:0] : 9'sd0;
    aim_dx_s       = self_dx_s;
    aim_dy_s       = self_dy_s;

    // AoE / Spawn anchor selection
    aoe_sel_hit_c  = 1'b0;
    aoe_is_spawn_c = 1'b0;
    aoe_sel_type_c = AOE_NONE;
    aoe_sel_x_c    = 12'd0;
    aoe_sel_y_c    = 12'd0;
    aoe_sel_rad_c  = 8'd0;
    aoe_sel_age_c  = 3'd0;
    ax_v           = 12'd0;
    ay_v           = 12'd0;
    aoe_cand_dx_s  = 13'sd0;
    aoe_cand_dy_s  = 13'sd0;
    spawn_rad_c    = {spawn_cnt_s1, 1'b0};

    if (spawn_flash_s1) begin
      use_sp1_c = (sp1_adx_c <= 13'd132 && sp1_ady_c <= 13'd132);
      if (use_sp1_c || (sp2_adx_c <= 13'd132 && sp2_ady_c <= 13'd132)) begin
        aoe_sel_hit_c  = 1'b1;
        aoe_is_spawn_c = 1'b1;
        aoe_sel_x_c    = use_sp1_c ? sp1_vx_c : sp2_vx_c;
        aoe_sel_y_c    = use_sp1_c ? sp1_vy_c : sp2_vy_c;
        aoe_sel_rad_c  = spawn_rad_c;
      end
    end else begin
      for (int a = 0; a < MAX_AOE; a++) begin
        if ((!aoe_sel_hit_c || (aoe_sel_type_c == AOE_WANG_RMB_BURN && state.aoes[a].atype == AOE_WANG_MMB_HALT)) && state.aoes[a].active) begin
          // Keep Wang RMB burn aura glued to live hero position!
          if (state.aoes[a].atype == AOE_WANG_RMB_BURN) begin
            ax_v = wang_vx_c; ay_v = wang_vy_c;
          end else begin
            ax_v = to_vx(state.aoes[a].x); ay_v = to_vy(state.aoes[a].y);
          end
          aoe_cand_dx_s = $signed({1'b0, wx_s1}) - $signed({1'b0, ax_v});
          aoe_cand_dy_s = $signed({1'b0, wy_s1}) - $signed({1'b0, ay_v});
          if (aoe_cand_dx_s >= -13'sd132 && aoe_cand_dx_s <= 13'sd132 &&
              aoe_cand_dy_s >= -13'sd132 && aoe_cand_dy_s <= 13'sd132) begin
            aoe_sel_hit_c  = 1'b1;
            aoe_is_spawn_c = 1'b0;
            aoe_sel_type_c = state.aoes[a].atype;
            aoe_sel_x_c    = ax_v;
            aoe_sel_y_c    = ay_v;
            aoe_sel_rad_c  = state.aoes[a].radius_px;
            aoe_sel_age_c  = state.aoes[a].rsvd;
          end
        end
      end
    end
    aoe_dx_s  = aoe_sel_hit_c ? ($signed({1'b0, wx_s1}) - $signed({1'b0, aoe_sel_x_c})) : 13'sd0;
    aoe_dy_s  = aoe_sel_hit_c ? ($signed({1'b0, wy_s1}) - $signed({1'b0, aoe_sel_y_c})) : 13'sd0;
    aoe_dx9_s = aoe_dx_s[8:0];
    aoe_dy9_s = aoe_dy_s[8:0];

    // Hero VFX anchor & single shared radius selector
    wang_vis_c     = state.heroes[0].alive && ((VIEWER_IDX == 1'b0) || state.heroes[0].revealed);
    yang_vis_c     = state.heroes[1].alive && ((VIEWER_IDX == 1'b1) || state.heroes[1].revealed);
    wang_has_fx_c  = wang_vis_c && (state.heroes[0].shield > 12'd0 || state.heroes[0].stunned ||
                                    state.heroes[0].reloading ||
                                    state.heroes[0].anim_state == ANIM_AA ||
                                    state.heroes[0].anim_state == ANIM_LMB_CAST ||
                                    state.heroes[0].anim_state == ANIM_MMB_CAST ||
                                    state.heroes[0].respawn_sec[1:0] == 2'd2);
    yang_has_fx_c  = yang_vis_c && (state.heroes[1].shield > 12'd0 || state.heroes[1].stunned ||
                                    state.heroes[1].reloading || state.heroes[1].hasted ||
                                    state.heroes[1].anim_state == ANIM_LMB_CHARGE ||
                                    state.heroes[1].anim_state == ANIM_MMB_CAST ||
                                    state.heroes[1].anim_state == ANIM_LMB_CAST ||
                                    state.heroes[1].anim_state == ANIM_RMB_CAST ||
                                    state.heroes[1].anim_state == ANIM_AA);
    w_anim_rem_c   = state.heroes[0].respawn_sec[4:2];
    y_anim_rem_c   = state.heroes[1].respawn_sec;
    y_reload_rem_c = state.heroes[1].respawn_sec;
    ychg_rem_c     = state.heroes[1].respawn_sec;
    ywarp_active_c = yang_vis_c &&
                     (state.heroes[1].anim_state == ANIM_MMB_CAST || state.heroes[1].anim_state == ANIM_RMB_CAST) &&
                     (y_anim_rem_c > 5'd0) && (ywarp_len_r >= 10'd20);

    hfx_sel_c      = 2'd0;
    hfx_ox_c       = 12'd0;
    hfx_oy_c       = 12'd0;
    // Select ONE centered hero/departure anchor ONLY if it actually has active FX (so idle hero never swallows opponent's skill!)
    if (yang_has_fx_c && (state.heroes[1].anim_state == ANIM_MMB_CAST || state.heroes[1].anim_state == ANIM_LMB_CHARGE) &&
        wx_s1 + 12'd48 >= yang_vx_c && wx_s1 <= yang_vx_c + 12'd48 &&
        wy_s1 + 12'd48 >= yang_vy_c && wy_s1 <= yang_vy_c + 12'd48) begin
      hfx_sel_c = 2'd2; hfx_ox_c = yang_vx_c; hfx_oy_c = yang_vy_c;
    end else if (wang_has_fx_c &&
                 wx_s1 + 12'd112 >= wang_vx_c && wx_s1 <= wang_vx_c + 12'd112 &&
                 wy_s1 + 12'd112 >= wang_vy_c && wy_s1 <= wang_vy_c + 12'd112) begin
      hfx_sel_c = 2'd1; hfx_ox_c = wang_vx_c; hfx_oy_c = wang_vy_c;
    end else if (yang_has_fx_c &&
                 wx_s1 + 12'd64 >= yang_vx_c && wx_s1 <= yang_vx_c + 12'd64 &&
                 wy_s1 + 12'd64 >= yang_vy_c && wy_s1 <= yang_vy_c + 12'd64) begin
      hfx_sel_c = 2'd2; hfx_ox_c = yang_vx_c; hfx_oy_c = yang_vy_c;
    end else if (ywarp_active_c &&
                 wx_s1 + 12'd42 >= ysrc_vx_c && wx_s1 <= ysrc_vx_c + 12'd42 &&
                 wy_s1 + 12'd42 >= ysrc_vy_c && wy_s1 <= ysrc_vy_c + 12'd42) begin
      hfx_sel_c = 2'd3; hfx_ox_c = ysrc_vx_c; hfx_oy_c = ysrc_vy_c;
    end

    hfx_dx_s  = (hfx_sel_c != 2'd0) ? ($signed({1'b0, wx_s1}) - $signed({1'b0, hfx_ox_c})) : 13'sd0;
    hfx_dy_s  = (hfx_sel_c != 2'd0) ? ($signed({1'b0, wy_s1}) - $signed({1'b0, hfx_oy_c})) : 13'sd0;
    hfx_dx8_s = hfx_dx_s[7:0];
    hfx_dy8_s = hfx_dy_s[7:0];

    hfx_rad_c = 8'd20;
    if (hfx_sel_c == 2'd1) begin
      if (state.heroes[0].anim_state == ANIM_AA)
        hfx_rad_c = 8'd32 + {2'd0, (3'd7 - w_anim_rem_c), 3'd0}; // 32..88 px expanding AA wave (matches 88 px range!)
      else
        hfx_rad_c = {1'b0, 7'd24 + {2'd0, (3'd7 - w_anim_rem_c), 2'd0}};
    end else if (hfx_sel_c == 2'd2) begin
      if (state.heroes[1].anim_state == ANIM_LMB_CHARGE)
        hfx_rad_c = 8'd20 + {3'd0, ychg_rem_c};
      else if (state.heroes[1].anim_state == ANIM_MMB_CAST)
        hfx_rad_c = {1'b0, 7'd18 + {1'b0, (5'd15 - y_anim_rem_c), 1'b0}};
      else if (state.heroes[1].anim_state == ANIM_LMB_CAST)
        hfx_rad_c = {1'b0, 7'd20 + {1'b0, (5'd15 - y_anim_rem_c), 1'b0}};
      else if (state.heroes[1].anim_state == ANIM_RMB_CAST)
        hfx_rad_c = {1'b0, 7'd20 + {2'd0, (5'd15 - y_anim_rem_c)}};
    end else if (hfx_sel_c == 2'd3) begin
      if (state.heroes[1].anim_state == ANIM_MMB_CAST)
        hfx_rad_c = {1'b0, 7'd10 + {2'd0, y_anim_rem_c}};
      else
        hfx_rad_c = {1'b0, 7'd10 + {1'b0, (5'd15 - y_anim_rem_c), 1'b0}};
    end

    // Structure attack-range circle selector (4 alive towers R=128, 2 alive nexuses R=144; zero overlap!)
    str_rng_hit_c    = 1'b0;
    str_rng_is_nex_c = 1'b0;
    str_rng_ally_c   = 1'b0;
    str_dx_s         = 13'sd0;
    str_dy_s         = 13'sd0;
    str_dx9_s        = 9'sd0;
    str_dy9_s        = 9'sd0;
    str_cx_v         = 12'd0;
    str_cy_v         = 12'd0;
    if (state.phase == PHASE_PLAY) begin
      for (int st = 0; st < NUM_TOWERS; st++) begin
        if (!str_rng_hit_c && state.towers[st].alive) begin
          str_cx_v = to_vx(TOWER_X[st]);
          str_cy_v = to_vy(TOWER_Y[st]);
          str_dx_s = $signed({1'b0, wx_s1}) - $signed({1'b0, str_cx_v});
          str_dy_s = $signed({1'b0, wy_s1}) - $signed({1'b0, str_cy_v});
          if (str_dx_s >= -13'sd132 && str_dx_s <= 13'sd132 &&
              str_dy_s >= -13'sd132 && str_dy_s <= 13'sd132) begin
            str_rng_hit_c    = 1'b1;
            str_rng_is_nex_c = 1'b0;
            str_rng_ally_c   = ((st < 2) ? TEAM_1P : TEAM_2P) == VIEWER_TEAM;
            str_dx9_s        = str_dx_s[8:0];
            str_dy9_s        = str_dy_s[8:0];
          end
        end
      end
      for (int sn = 0; sn < NUM_NEXUS; sn++) begin
        if (!str_rng_hit_c && (state.nexus_hp[sn] > 12'd0)) begin
          str_cx_v = to_vx((sn == 0) ? NEXUS_1P_X : NEXUS_2P_X);
          str_cy_v = to_vy((sn == 0) ? NEXUS_1P_Y : NEXUS_2P_Y);
          str_dx_s = $signed({1'b0, wx_s1}) - $signed({1'b0, str_cx_v});
          str_dy_s = $signed({1'b0, wy_s1}) - $signed({1'b0, str_cy_v});
          if (str_dx_s >= -13'sd148 && str_dx_s <= 13'sd148 &&
              str_dy_s >= -13'sd148 && str_dy_s <= 13'sd148) begin
            str_rng_hit_c    = 1'b1;
            str_rng_is_nex_c = 1'b1;
            str_rng_ally_c   = ((sn == 0) ? TEAM_1P : TEAM_2P) == VIEWER_TEAM;
            str_dx9_s        = str_dx_s[8:0];
            str_dy9_s        = str_dy_s[8:0];
          end
        end
      end
    end

    // Yang LMB "森圖爾特的死亡綻放" 320px Sniper Corridor / Hold-LMB Preview Sightline / MMB+RMB Warp Ribbon inputs
    aim_l_ready_c    = (VIEWER_IDX == 1'b0) ? (state.heroes[0].skill_ready_mask[0] && !state.heroes[0].reloading &&
                                               state.heroes[0].ammo > 3'd0)
                                            : (state.heroes[1].skill_ready_mask[0] && !state.heroes[1].reloading &&
                                               state.heroes[1].ammo > 3'd0 && state.heroes[1].anim_state != ANIM_LMB_CHARGE);
    aim_r_ready_c    = state.heroes[VIEWER_IDX].skill_ready_mask[1];
    can_aim_c        = (state.phase == PHASE_PLAY) && state.heroes[VIEWER_IDX].alive && !state.heroes[VIEWER_IDX].stunned;
    show_aim_arrow_c = can_aim_c && ((aim_l_hold && aim_l_ready_c) || (VIEWER_IDX == 1'b1 && aim_r_hold && aim_r_ready_c));
    wang_rmb_prev_c  = can_aim_c && (VIEWER_IDX == 1'b0) && aim_r_hold && aim_r_ready_c;
    yang_lmb_prev_c  = can_aim_c && (VIEWER_IDX == 1'b1) && aim_l_hold && aim_l_ready_c;

    ychg_active_c = yang_vis_c && (state.heroes[1].anim_state == ANIM_LMB_CHARGE);
    ychg_ox_c     = (ychg_active_c || yang_lmb_prev_c) ? laser_sx : ysrc_vx_c;
    ychg_oy_c     = (ychg_active_c || yang_lmb_prev_c) ? laser_sy : ysrc_vy_c;
    ychg_dx_s     = $signed({1'b0, wx_s1}) - $signed({1'b0, ychg_ox_c});
    ychg_dy_s     = $signed({1'b0, wy_s1}) - $signed({1'b0, ychg_oy_c});
    ychg_in_box_c = ((ychg_active_c || yang_lmb_prev_c) && (ychg_dx_s >= -13'sd360 && ychg_dx_s <= 13'sd360) &&
                                                          (ychg_dy_s >= -13'sd360 && ychg_dy_s <= 13'sd360)) ||
                    (ywarp_active_c && (ychg_dx_s >= -13'sd220 && ychg_dx_s <= 13'sd220) &&
                                       (ychg_dy_s >= -13'sd220 && ychg_dy_s <= 13'sd220));

    // Universal projectile selector feeding DSP projector (two-phase: minimal loop + 1 post-decode)
    wx_p64_c    = wx_s1 + 12'd64;
    wy_p64_c    = wy_s1 + 12'd64;
    pbeam_hit_c = 1'b0;
    p_win_idx_c = 3'd0;
    p_win_dx_c  = 7'd64;
    p_win_dy_c  = 7'd64;
    p_dx_c      = 12'd0;
    p_dy_c      = 12'd0;
    p_in_box_c  = 1'b0;
    px_v        = 12'd0;
    py_v        = 12'd0;
    for (int p = 0; p < MAX_PROJECTILES; p++) begin
      if (!pbeam_hit_c && state.projs[p].active) begin
        p_dx_c = wx_p64_c - to_vx(state.projs[p].x);
        p_dy_c = wy_p64_c - to_vy(state.projs[p].y);
        if (p_dx_c[11:7] == 5'd0 && p_dy_c[11:7] == 5'd0) begin
          if (state.projs[p].ptype == PROJ_YANG_LMB)
            p_in_box_c = (p_dx_c[6:4] != 3'd0 && p_dx_c[6:4] != 3'd7 &&
                          p_dy_c[6:4] != 3'd0 && p_dy_c[6:4] != 3'd7); // [-48..+47]
          else if (state.projs[p].ptype == PROJ_YANG_RMB ||
                   state.projs[p].ptype == PROJ_TOWER ||
                   state.projs[p].ptype == PROJ_YANG_AA)
            p_in_box_c = (p_dx_c[6] ^ p_dx_c[5]) && (p_dy_c[6] ^ p_dy_c[5]); // [-32..+31]
          else
            p_in_box_c = ((p_dx_c[6:4] == 3'd3 || p_dx_c[6:4] == 3'd4) &&
                          (p_dy_c[6:4] == 3'd3 || p_dy_c[6:4] == 3'd4)); // [-16..+15]
          if (p_in_box_c) begin
            pbeam_hit_c = 1'b1;
            p_win_idx_c = p[2:0];
            p_win_dx_c  = p_dx_c[6:0];
            p_win_dy_c  = p_dy_c[6:0];
          end
        end
      end
    end
    pbeam_type_c = pbeam_hit_c ? state.projs[p_win_idx_c].ptype : PROJ_NONE;
    pbeam_team_c = state.projs[p_win_idx_c].owner_team;
    pbeam_dx_s   = pbeam_hit_c ? $signed({~p_win_dx_c[6], ~p_win_dx_c[6], p_win_dx_c[5:0]}) : 8'sd0;
    pbeam_dy_s   = pbeam_hit_c ? $signed({~p_win_dy_c[6], ~p_win_dy_c[6], p_win_dy_c[5:0]}) : 8'sd0;
    pbeam_dir_c  = VIEW_FLIP ? (state.projs[p_win_idx_c].dir_angle ^ 5'd16) : state.projs[p_win_idx_c].dir_angle;
    pbeam_ux_s   = dir32_cos_q5(pbeam_dir_c);
    pbeam_uy_s   = dir32_sin_q5(pbeam_dir_c);
  end

  // --------------------------------------------------------------------------
  // 10 Explicit Shared DSP48E1 Units (zero LUT multiplier bloat!)
  // --------------------------------------------------------------------------
  vfx_dsp_r2   #(.W(9))  u_dsp_self_r2  (.dx(self_dx9_s),      .dy(self_dy9_s),      .r2(self_r2_w));
  vfx_dsp_r2   #(.W(9))  u_dsp_str_r2   (.dx(str_dx9_s),       .dy(str_dy9_s),       .r2(str_r2_w));
  vfx_dsp_r2   #(.W(9))  u_dsp_aoe_r2   (.dx(aoe_dx9_s),       .dy(aoe_dy9_s),       .r2(aoe_r2_w));
  vfx_dsp_r2   #(.W(8))  u_dsp_hfx_r2   (.dx(hfx_dx8_s),       .dy(hfx_dy8_s),       .r2(hfx_r2_w));
  vfx_dsp_proj #(.W(8))  u_dsp_wdir     (.dx(hfx_dx8_s),       .dy(hfx_dy8_s),       .ux(aim_uwx_r),  .uy(aim_uwy_r),  .along(wdir_along_w),  .perp(wdir_perp_w));
  vfx_dsp_proj #(.W(9))  u_dsp_aim      (.dx(aim_dx_s[8:0]),   .dy(aim_dy_s[8:0]),   .ux(aim_ux_r),   .uy(aim_uy_r),   .along(aim_along_w),   .perp(aim_perp_w));
  vfx_dsp_proj #(.W(11)) u_dsp_ychg     (.dx(ychg_dx_s[10:0]), .dy(ychg_dy_s[10:0]), .ux(yang_lmb_prev_c ? aim_ux_r : ychg_ux_r), .uy(yang_lmb_prev_c ? aim_uy_r : ychg_uy_r), .along(ychg_along_w), .perp(ychg_perp_w));
  vfx_dsp_proj #(.W(8))  u_dsp_pbeam    (.dx(pbeam_dx_s),      .dy(pbeam_dy_s),      .ux(pbeam_ux_s), .uy(pbeam_uy_s), .along(pbeam_along_w), .perp(pbeam_perp_w));
  vfx_dsp_sq8            u_dsp_hfx_rad2 (.r(hfx_rad_c),        .r2(hfx_rad2_w));
  vfx_dsp_sq8            u_dsp_spawn_r2 (.r(spawn_rad_c),      .r2(spawn_r2_w));

  // Stage 2B: Combinational Hit-Tests, VFX Shading, Sprites, Popups, Blind & HUD
  always_comb begin
    spr_hit_c      = 1'b0;
    spr_stealth_c  = 1'b0;
    spr_mode_c     = 2'd0;
    spr_slot_c     = 5'd0;
    spr_pal_c      = 3'd0;
    spr_tint_c     = 2'd0;
    spr_px_x_c     = 6'd0;
    spr_px_y_c     = 6'd0;
    spr_team_c     = TEAM_1P;
    hpbar_hit_c    = 1'b0;
    hpbar_rgb_c    = 12'h000;
    gfx_hit_c      = 1'b0;
    gfx_rgb_c      = 12'h000;
    gfx_blend_c    = 2'd0;
    ffx_hit_c      = 1'b0;
    ffx_rgb_c      = 12'h000;
    ffx_blend_c    = 2'd0;
    blind_lvl_c    = 2'd0;
    pop_hit_c      = 1'b0;
    pop_rgb_c      = 12'hF22;
    hx_c           = 6'd0;
    hy_c           = 6'd0;
    hbx_c          = 6'd0;
    mbx_c          = 5'd0;
    mr_x_c         = 5'd0;
    mr_y_c         = 5'd0;
    nex_rx_c       = 7'd0;
    nex_ry_c       = 7'd0;
    vdir_c         = 3'd0;
    h_row_c        = 4'd0;
    h_col_c        = 2'd0;
    by_draw_c      = 12'd0;
    hvis_c         = 1'b0;
    h_is_stealthed_c = 1'b0;
    hx_v           = 12'd0; hy_v = 12'd0;
    bx_v           = to_vx(state.boss.x);
    by_v           = to_vy(state.boss.y);
    vx_v           = to_vx(state.vanguard.x);
    vy_v           = to_vy(state.vanguard.y);
    tx_v           = 12'd0; ty_v = 12'd0;
    nx_v           = 12'd0; ny_v = 12'd0;
    mx_v           = 12'd0; my_v = 12'd0;
    mpx_v          = 12'd0; mpy_v = 12'd0;
    pop_x_v        = 12'd0; pop_y_v = 12'd0;

    self_r2_c      = self_r2_w;
    blind_bp_c     = state.frame_seq[4] ? 17'd160 : 17'd0;

    aoe_rad_in_c   = spawn_rad_c;
    aoe_wave_r_c   = 8'd0;
    aoe_rad2_c     = spawn_r2_w;
    aoe_r2_c       = aoe_r2_w;
    aoe_wave_r2_c  = 17'd0;
    aoe_adx_c      = 8'd0;
    aoe_ady_c      = 8'd0;
    aoe_amx_c      = 8'd0;
    aoe_amn_c      = 8'd0;
    aoe_adiff_c    = 8'd0;
    aoe_jig_c      = 3'd0;
    aoe_emb_c      = 5'd0;
    aoe_bolt_c     = 1'b0;
    aoe_dash_c     = 1'b0;

    hfx_rc_c       = hfx_rad_c;
    hfx_rc_lo2_c   = 16'd0;
    hfx_rc_hi2_c   = 16'd0;
    hfx_cand_dx_s  = 13'sd0;
    hfx_cand_dy_s  = 13'sd0;
    hfx_r2_c       = hfx_r2_w;
    hfx_adx_c      = 8'd0;
    hfx_ady_c      = 8'd0;
    hfx_a7_c       = 11'd0;
    hfx_a4_c       = 11'd0;
    hfx_sdiff_c    = 11'd0;
    y_rel_sec_c    = 3'd0;
    y_rel_fill_c   = 3'd0;
    y_rel_gap_c    = 1'b0;
    hfx_r1_c       = hfx_rad_c[6:0];
    hfx_r2_rad_c   = 7'd30;
    hfx_r1_lo2_c   = 15'd0;
    hfx_r1_hi2_c   = 15'd0;
    hfx_r2_lo2_c   = 15'd0;
    hfx_r2_hi2_c   = 15'd0;
    stun_off_c     = 8'd0;
    stun_dx_c      = 8'd0;
    stun_dy_c      = 13'd0;

    wdir_along_s   = wdir_along_w;
    wdir_perp_s    = wdir_perp_w;
    wdir_perp_abs_c = 16'd0;
    w_along_px     = 9'sd0;
    w_perp_px      = 8'd0;
    w_cres_lhs_s   = 16'sd0;
    w_sweep_ok_c   = 1'b0;
    w_sweep_lim_s  = 9'sd0;
    w_dash_w_c     = 8'd0;

    aim_along_s    = aim_along_w;
    aim_perp_s     = aim_perp_w;
    aim_perp_abs_c = 17'd0;
    aim_l_px       = 8'd0;
    aim_p_px       = 8'd0;
    aim_dia_dl     = 8'd0;
    aim_tip_rem    = 8'd0;
    aim_tip_w      = 8'd0;
    ychg_rail_w_c  = 10'd7 + {5'd0, ychg_rem_c};
    ychg_rail_d_c  = 10'd0;
    ychg_along_s   = ychg_along_w[17:0];
    ychg_perp_s    = ychg_perp_w[17:0];
    ychg_perp_abs_c = 18'd0;
    ychg_l_px      = 10'd0;
    ychg_p_px      = 10'd0;

    pbeam_along_s  = pbeam_along_w;
    pbeam_perp_s   = pbeam_perp_w;
    pbeam_perp_abs_c = 16'd0;
    pbeam_l_px     = 9'sd0;
    pbeam_p_px     = 8'd0;

    mm_x_c         = 6'd0;
    mm_xw_c        = 6'd0;
    mm_y_c         = 7'd0;
    mm_yw_c        = 7'd0;
    mm_same_bush_c = 1'b0;
    mm_vis_c       = 1'b0;
    nex_x_c        = 12'd0;
    nex_y_c        = 12'd0;
    bq_c           = 4'd0;
    bar_q_c        = 4'd0;
    rel_x_c        = 10'd0;
    pip_c          = 3'd0;
    rel_l_c        = 10'd0;
    lp_c           = 4'd0;
    rx_c           = 10'd0;
    lv_dx_c        = 4'd0;
    lv_dy_c        = 4'd0;
    lv_val_c       = 4'd1;
    lv_tens_c      = 1'b0;
    lv_ones_c      = 4'd1;
    lv_px_c        = 1'b0;
    wx_p16_c       = wx_s1 + 12'd16;
    wy_p16_c       = wy_s1 + 12'd16;
    m_dx_c         = 12'd0;
    m_dy_c         = 12'd0;
    m_hp_hit_c     = 1'b0;
    m_sp_hit_c     = 1'b0;
    m_hp_idx_c     = 4'd0;
    m_sp_idx_c     = 4'd0;
    wx_p32_c       = wx_s1 + 12'd32;
    wy_p32_c       = wy_s1 + 12'd32;
    t_dx_c         = 12'd0;
    t_dy_c         = 12'd0;
    t_hp_hit_c     = 1'b0;
    t_sp_hit_c     = 1'b0;
    t_hp_idx_c     = 2'd0;
    t_sp_idx_c     = 2'd0;
    t_hbx_c        = 5'd0;
    t_sx_c         = 6'd0;
    t_sy_c         = 6'd0;
    wx_m10_c       = wx_s1 - 12'd10;
    wy_p18_c       = wy_s1 + 12'd18;
    pop_dx_c       = 12'd0;
    pop_dy_c       = 12'd0;
    pop_win_hit_c  = 1'b0;
    pop_win_idx_c  = 2'd0;
    pop_win_rx_c   = 5'd0;
    pop_win_ry_c   = 3'd0;
    pop_bx_c       = 12'd0;
    pop_by_c       = 12'd0;
    pop_rx_c       = 5'd0;
    pop_ry_c       = 5'd0;
    pop_ci_c       = 3'd0;
    pop_ch_c       = CH_SPACE;
    pop_bcd_c      = 16'd0;
    pop_has3_c     = 1'b0;
    pop_has2_c     = 1'b0;
    pop_has1_c     = 1'b0;
    thud_c         = state.target_hud[VIEWER_IDX];
    tx_rel_c       = 9'd0;
    ty_rel_c       = 5'd0;
    t_ch_c         = CH_SPACE;
    t_char_slot_c  = 4'd0;
    t_col_c        = 2'd0;
    t_row_c        = 3'd0;
    t_bar_q_c      = 4'd0;
    t_hp_has4_c    = (thud_hp_bcd_r[19:16] != 4'd0);
    t_hp_has3_c    = t_hp_has4_c || (thud_hp_bcd_r[15:12] != 4'd0);
    t_hp_has2_c    = t_hp_has3_c || (thud_hp_bcd_r[11:8]  != 4'd0);
    t_hp_has1_c    = t_hp_has2_c || (thud_hp_bcd_r[7:4]   != 4'd0);
    t_mx_has4_c    = (thud_max_bcd_r[19:16] != 4'd0);
    t_mx_has3_c    = t_mx_has4_c || (thud_max_bcd_r[15:12] != 4'd0);
    t_mx_has2_c    = t_mx_has3_c || (thud_max_bcd_r[11:8]  != 4'd0);
    t_mx_has1_c    = t_mx_has2_c || (thud_max_bcd_r[7:4]   != 4'd0);
    thud_god_c     = (thud_c.kind == TGT_HERO_1P && state.heroes[0].god_mode) ||
                     (thud_c.kind == TGT_HERO_2P && state.heroes[1].god_mode);
    pop_god_c      = 1'b0;
    sk_slot_c      = 2'd0;
    sk_x_c         = 6'd0;
    sk_y_c         = 5'd0;
    sk_hit_c       = 1'b0;
    sk_locked_c    = 1'b0;
    sk_rdy_c       = 1'b0;
    sk_no_ammo_c   = 1'b0;
    sk_usable_c    = 1'b0;
    sk_accent_c    = 12'h444;
    sk_border_c    = 12'h444;
    sk_icon_c      = 12'h888;
    sk_ci_c        = 3'd0;
    sk_cx_c        = 2'd0;
    sk_ch_c        = CH_SPACE;
    sk_tx_x0_c     = 6'd11;
    sk_tx_off_c    = 6'd0;
    sk_cd_sec_c    = 6'd0;
    sk_cd_disp_c   = 6'd1;
    sk_cd_tens_c   = 3'd0;
    sk_cd_ones_c   = 4'd1;
    tm_x_c         = 6'd0;
    tm_y_c         = 5'd0;
    tm_has3_c      = (gsec_bcd_r[15:12] != 4'd0);
    tm_has2_c      = tm_has3_c || (gsec_bcd_r[11:8] != 4'd0);
    tm_has1_c      = tm_has2_c || (gsec_bcd_r[7:4]  != 4'd0);
    am_x_c         = 6'd0;
    am_tx_x0_c     = 6'd16;
    am_tx_off_c    = 6'd0;
    am_ci_c        = 3'd0;
    am_cx_c        = 2'd0;
    am_ch_c        = CH_SPACE;
    viewer_won_c   = (state.phase == PHASE_WIN_1P && VIEWER_TEAM == TEAM_1P) ||
                     (state.phase == PHASE_WIN_2P && VIEWER_TEAM == TEAM_2P);
    g_req_c        = 1'b0;
    g_is_pop_c     = 1'b0;
    g_is_hud_c     = 1'b0;
    g_px_c         = 1'b0;
    g_ch_c         = CH_SPACE;
    g_row_c        = 3'd0;
    g_col_c        = 2'd0;
    g_fg_c         = 12'hFFF;

    // ------------------------------------------------------------------------
    // A. DSP Unit 2: True-Circle Alpha-Blended AoE Zones + EMP Lightning + Spawn Rings
    // ------------------------------------------------------------------------
    if (aoe_sel_hit_c) begin
      aoe_adx_c   = aoe_dx_s[12] ? (-aoe_dx_s[7:0]) : aoe_dx_s[7:0];
      aoe_ady_c   = aoe_dy_s[12] ? (-aoe_dy_s[7:0]) : aoe_dy_s[7:0];
      aoe_amx_c   = (aoe_adx_c >= aoe_ady_c) ? aoe_adx_c : aoe_ady_c;
      aoe_amn_c   = (aoe_adx_c >= aoe_ady_c) ? aoe_ady_c : aoe_adx_c;
      aoe_adiff_c = aoe_amx_c - aoe_amn_c;

      if (aoe_is_spawn_c) begin
        // Expanding true-circle spawn teleport double-flash rings!
        if (aoe_r2_c >= {1'b0, aoe_rad2_c} && aoe_r2_c <= ({1'b0, aoe_rad2_c} + {5'd0, aoe_rad_in_c, 3'd0} + 17'd64)) begin
          ffx_hit_c   = 1'b1;
          ffx_rgb_c   = spawn_cnt_s1[4] ? 12'hFF7 : 12'h4FF;
          ffx_blend_c = 2'd3; // ADDITIVE glow
        end
      end else begin
        unique case (aoe_sel_type_c)
          AOE_WANG_RMB_BURN: begin
            // 計算機解構: 85 px magma burn zone + expanding heatwave + flickering fire rim + embers
            case (aoe_sel_age_c[1:0])
              2'd3:    aoe_wave_r2_c = 17'd625;  // 25 px
              2'd2:    aoe_wave_r2_c = 17'd2025; // 45 px
              2'd1:    aoe_wave_r2_c = 17'd4225; // 65 px
              default: aoe_wave_r2_c = 17'd6724; // 82 px
            endcase
            aoe_emb_c = (aoe_adx_c[4:0] + aoe_ady_c[4:0] + state.frame_seq[5:1]);
            if (aoe_r2_c <= 17'd7225) begin
              if (aoe_r2_c >= 17'd6241) begin
                // Bright flickering molten rim (79..85 px)
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = (aoe_adx_c[2] ^ aoe_ady_c[2] ^ state.frame_seq[2]) ? 12'hFD3 : 12'hF51;
                gfx_blend_c = 2'd3; // ADDITIVE
              end else if (aoe_r2_c >= aoe_wave_r2_c && aoe_r2_c <= aoe_wave_r2_c + 17'd680) begin
                // Expanding 0.5s heatwave pulse ring
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'hF92;
                gfx_blend_c = 2'd3; // ADDITIVE
              end else begin
                // Rich translucent magma burn floor (ALPHA 50% pops clearly on bright stone!)
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = (aoe_r2_c < 17'd2500) ? 12'hB10 : 12'hE30;
                gfx_blend_c = 2'd1; // ALPHA 50%
              end
              // Floating orbiting golden embers on foreground
              if (aoe_r2_c >= 17'd900 && aoe_r2_c <= 17'd6724 &&
                  ((aoe_emb_c & 5'h1F) == 5'd0) && (aoe_adx_c[1:0] == 2'd1)) begin
                ffx_hit_c   = 1'b1;
                ffx_rgb_c   = state.frame_seq[2] ? 12'hFF7 : 12'hF92;
                ffx_blend_c = 2'd3; // ADDITIVE
              end
            end
          end

          AOE_WANG_MMB_HALT: begin
            // 停機: 120 px cyber-cyan EMP field + expanding double shockwave + 8-spoke lightning!
            case (aoe_sel_age_c)
              3'd5:    aoe_wave_r2_c = 17'd784;   // 28 px
              3'd4:    aoe_wave_r2_c = 17'd2304;  // 48 px
              3'd3:    aoe_wave_r2_c = 17'd4624;  // 68 px
              3'd2:    aoe_wave_r2_c = 17'd7744;  // 88 px
              3'd1:    aoe_wave_r2_c = 17'd11664; // 108 px
              default: aoe_wave_r2_c = 17'd13924; // 118 px
            endcase
            aoe_dash_c = ((aoe_dx_s[3] ^ aoe_dy_s[3] ^ state.frame_seq[2]) == 1'b0);
            aoe_jig_c  = (aoe_amx_c[4:2] ^ state.frame_seq[3:1]);
            aoe_bolt_c = (aoe_sel_age_c >= 3'd1) && (aoe_r2_c >= 17'd900) && (aoe_r2_c <= 17'd13456) &&
                         (((aoe_amn_c >= {5'd0, aoe_jig_c[1:0]}) && (aoe_amn_c <= {5'd0, aoe_jig_c[1:0]} + 8'd1)) ||
                          ((aoe_adiff_c >= {5'd0, aoe_jig_c[1:0]}) && (aoe_adiff_c <= {5'd0, aoe_jig_c[1:0]} + 8'd1)));
            if (aoe_r2_c <= 17'd14400) begin
              if (aoe_r2_c >= 17'd13225) begin
                // Rotating dashed cyber outer ring (115..120 px)
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = aoe_dash_c ? 12'h5FF : 12'h19F;
                gfx_blend_c = aoe_dash_c ? 2'd3 : 2'd1;
              end else if (aoe_r2_c >= (aoe_wave_r2_c >> 1) && aoe_r2_c <= (aoe_wave_r2_c >> 1) + 17'd480) begin
                // Trailing violet harmonic EMP echo ring
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'h84F;
                gfx_blend_c = 2'd1; // ALPHA 50%
              end else begin
                // Deep translucent cyber-cyan field
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'h18E;
                gfx_blend_c = 2'd2; // ALPHA 25%
              end
              // Primary blazing expanding shockwave on foreground
              if (aoe_r2_c >= aoe_wave_r2_c && aoe_r2_c <= aoe_wave_r2_c + 17'd1050) begin
                ffx_hit_c   = 1'b1;
                ffx_rgb_c   = (aoe_r2_c >= aoe_wave_r2_c + 17'd520) ? 12'hFFF : 12'h4FF;
                ffx_blend_c = 2'd3; // ADDITIVE
              end else if (aoe_bolt_c) begin
                // Crackling 8-spoke electric EMP arcs!
                ffx_hit_c   = 1'b1;
                ffx_rgb_c   = state.frame_seq[1] ? 12'hFFF : 12'h6FF;
                ffx_blend_c = 2'd3; // ADDITIVE
              end
            end
          end

          AOE_BOSS_SLAM: begin
            // 凱薩拍地: 100 px violet-magenta shock circle
            if (aoe_r2_c <= 17'd10000) begin
              if (aoe_r2_c >= 17'd8836) begin
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'hE4F;
                gfx_blend_c = 2'd3;
              end else begin
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'h92D;
                gfx_blend_c = 2'd2;
              end
            end
          end

          AOE_VANGUARD_CLEAVE: begin
            // 先鋒震地: 50 px amber cleave ring
            if (aoe_r2_c <= 17'd2500) begin
              if (aoe_r2_c >= 17'd1936) begin
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'hFC3;
                gfx_blend_c = 2'd3;
              end else begin
                gfx_hit_c   = 1'b1;
                gfx_rgb_c   = 12'hC61;
                gfx_blend_c = 2'd2;
              end
            end
          end
          default: ;
        endcase
      end
    end

    // ------------------------------------------------------------------------
    // B. DSP Unit 1: Conditional Hold-to-Aim Range Circle + Wang RMB Preview
    //    (NO permanent blue arrow during idle/walk/AA!)
    // ------------------------------------------------------------------------
    if (!gfx_hit_c && show_aim_arrow_c && self_in_r2_c) begin
      if (self_r2_c >= 17'd19321 && self_r2_c <= 17'd19881) begin
        gfx_hit_c   = 1'b1;
        gfx_rgb_c   = 12'h8EF;
        gfx_blend_c = 2'd1; // ALPHA 50% crisp sky-blue circle
      end else if (self_r2_c >= 17'd18496 && self_r2_c < 17'd19321) begin
        gfx_hit_c   = 1'b1;
        gfx_rgb_c   = 12'h37B;
        gfx_blend_c = 2'd2; // ALPHA 25% soft inner feather
      end
    end else if (!gfx_hit_c && wang_rmb_prev_c && self_in_r2_c &&
                 self_r2_c >= 17'd6724 && self_r2_c <= 17'd7225) begin
      gfx_hit_c   = 1'b1;
      gfx_rgb_c   = 12'h6DF;
      gfx_blend_c = 2'd3; // 85 px preview ring when holding Wang RMB
    end else if (!gfx_hit_c && state.phase == PHASE_PLAY && state.heroes[VIEWER_IDX].alive &&
                 !state.heroes[VIEWER_IDX].blinded && self_in_r2_c &&
                 ((VIEWER_IDX == 1'b0) ? (self_r2_c >= 17'd7569 && self_r2_c <= 17'd7921)
                                       : (self_r2_c >= 17'd39601 && self_r2_c <= 17'd40401))) begin
      gfx_hit_c   = 1'b1;
      gfx_rgb_c   = 12'h99A;
      gfx_blend_c = 2'd1; // Permanent thin gray AA-range ring (88 px Wang / 200 px Yang)
    end else if (!gfx_hit_c && str_rng_hit_c &&
                 (str_rng_is_nex_c ? (str_r2_w >= 17'd20449 && str_r2_w <= 17'd21025)
                                   : (str_r2_w >= 17'd16129 && str_r2_w <= 17'd16641))) begin
      gfx_hit_c   = 1'b1;
      gfx_rgb_c   = str_rng_ally_c ? 12'h3BF : 12'hF22;
      gfx_blend_c = 2'd1; // Blue (ally) / Red (enemy) Tower 128px & Nexus 144px attack-range ring
    end

    // ------------------------------------------------------------------------
    // C. DSP Unit 3: Hero VFX (Wang Crescent Slash/Bus Ram/Shield, Yang Focus/Reload/Blink/Backhop)
    // ------------------------------------------------------------------------
    if (hfx_sel_c != 2'd0) begin
      hfx_adx_c    = hfx_dx_s[12] ? (-hfx_dx_s[7:0]) : hfx_dx_s[7:0];
      hfx_ady_c    = hfx_dy_s[12] ? (-hfx_dy_s[7:0]) : hfx_dy_s[7:0];
      // Single shared DSP squarer -> exact shift-add algebraic identities for all ring bands!
      hfx_r1_hi2_c = hfx_rad2_w[14:0];
      hfx_r1_lo2_c = hfx_rad2_w[14:0] - {5'd0, hfx_rad_c, 2'd0} - {6'd0, hfx_rad_c, 1'b0} + 15'd9;   // (R-3)^2
      hfx_rc_lo2_c = hfx_rad2_w       - {6'd0, hfx_rad_c, 2'd0} + 16'd4;                            // (R-2)^2
      hfx_rc_hi2_c = hfx_rad2_w       + {7'd0, hfx_rad_c, 1'b0} + 16'd1;                            // (R+1)^2
      hfx_r2_hi2_c = hfx_rad2_w[14:0] - {3'd0, hfx_rad_c, 4'd0} - {5'd0, hfx_rad_c, 2'd0} + 15'd100; // (R-10)^2
      hfx_r2_lo2_c = hfx_rad2_w[14:0] - {3'd0, hfx_rad_c, 4'd0} - {4'd0, hfx_rad_c, 3'd0} + 15'd144; // (R-12)^2

      // Common hero overlays: crystal energy bubble shield & orbiting stunned stars
      if (hfx_sel_c == 2'd1 || hfx_sel_c == 2'd2) begin
        if (state.heroes[hfx_sel_c - 2'd1].shield > 12'd0 && hfx_r2_c <= 15'd900) begin
          if (hfx_r2_c >= 15'd729) begin
            // Glowing crystal barrier rim (27..30 px)
            ffx_hit_c   = 1'b1;
            ffx_rgb_c   = (hfx_r2_c >= 15'd841) ? 12'hEFF : 12'h5EF;
            ffx_blend_c = 2'd3; // ADDITIVE
          end else if (((hfx_dx_s[5:0] + hfx_dy_s[5:0] + state.frame_seq[5:0]) & 6'h1F) < 6'd4) begin
            // Scrolling diagonal specular sheen across dome
            ffx_hit_c   = 1'b1;
            ffx_rgb_c   = 12'h6DF;
            ffx_blend_c = 2'd3; // ADDITIVE
          end else if (!ffx_hit_c) begin
            // Translucent cyan bubble interior
            ffx_hit_c   = 1'b1;
            ffx_rgb_c   = 12'h28F;
            ffx_blend_c = 2'd2; // ALPHA 25%
          end
        end

        // Orbiting 3-star golden halo above stunned hero head
        if (state.heroes[hfx_sel_c - 2'd1].stunned) begin
          stun_dy_c = hfx_oy_c - wy_s1; // positive above hero
          if (hfx_oy_c >= wy_s1 + 12'd38 && hfx_oy_c <= wy_s1 + 12'd45 && hfx_adx_c <= 8'd18) begin
            stun_off_c = {3'd0, state.frame_seq[4:0]};
            stun_dx_c  = (hfx_dx_s[7:0] + 8'd16);
            if (((stun_dx_c + stun_off_c) & 8'h0F) < 8'd3 && stun_dy_c >= 13'd40 && stun_dy_c <= 13'd43) begin
              ffx_hit_c   = 1'b1;
              ffx_rgb_c   = (((stun_dx_c + stun_off_c) & 8'h0F) == 8'd1) ? 12'hFFF : 12'hFD2;
              ffx_blend_c = 2'd0; // Crisp star core
            end
          end
        end
      end

      if (hfx_sel_c == 2'd1) begin
        // --- 1P Wang Ting-Chi Directional Projector (4 DSPs) ---
        wdir_perp_abs_c = (wdir_perp_s < 16'sd0) ? (-wdir_perp_s) : wdir_perp_s;
        w_along_px      = wdir_along_s[13:5];
        w_perp_px       = wdir_perp_abs_c[12:5];

        if (state.heroes[0].anim_state == ANIM_AA) begin
          // Expanding full-range 360-deg AA melee shockwave ring (32..88 px)
          if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c   = 1'b1;
            ffx_rgb_c   = (state.heroes[0].respawn_sec[1:0] == 2'd0) ? 12'hFFA : 12'h7FF;
            ffx_blend_c = 2'd3;
          end
          // Wide Crescent Moon Blade Sweep reaching Wang's full 88 px AA range
          w_cres_lhs_s = $signed({1'b0, hfx_r2_c}) + ($signed({{7{w_along_px[8]}}, w_along_px}) <<< 5);
          if (state.heroes[0].respawn_sec[1:0] == 2'd0) begin
            // Empowered 3rd-Hit Solar-Gold Cleave (R_out=88 px)
            if (w_along_px >= -9'sd8 && hfx_r2_c <= 15'd7744 && w_cres_lhs_s >= 16'sd4864) begin
              if (hfx_r2_c >= 15'd6400) begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFA; ffx_blend_c = 2'd3;
              end else if (w_cres_lhs_s >= 16'sd5600) begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFA1; ffx_blend_c = 2'd3;
              end else begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'hF41; ffx_blend_c = 2'd1;
              end
              if (!gfx_hit_c) begin
                gfx_hit_c = 1'b1; gfx_rgb_c = 12'hE81; gfx_blend_c = 2'd2;
              end
            end
          end else begin
            // Normal AA 1-2 Ice-Cyan Crescent Slash (R_out=84 px)
            if (w_along_px >= -9'sd8 && hfx_r2_c <= 15'd7056 && w_cres_lhs_s >= 16'sd4352) begin
              if (hfx_r2_c >= 15'd5776) begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'hEFF; ffx_blend_c = 2'd3;
              end else begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'h3DF; ffx_blend_c = 2'd1;
              end
            end
          end
        end else if (state.heroes[0].anim_state == ANIM_LMB_CAST) begin
          // 匯流排衝撞: Golden V-shaped Ramming Shock-Prow + Parallel Bus Data Streaks + DR Halo
          if (w_along_px >= 9'sd6 && w_along_px <= 9'sd42) begin
            w_dash_w_c = 8'd42 - w_along_px[7:0];
            if (w_perp_px <= w_dash_w_c) begin
              if (w_perp_px + 8'd4 >= w_dash_w_c) begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFE; ffx_blend_c = 2'd3; // Blazing golden prow tip
              end else if (w_perp_px + 8'd10 >= w_dash_w_c) begin
                ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFB1; ffx_blend_c = 2'd3; // Inner solar cone
              end else if (!gfx_hit_c) begin
                gfx_hit_c = 1'b1; gfx_rgb_c = 12'hF81; gfx_blend_c = 2'd1; // Translucent amber forcefield
              end
            end
          end else if (w_along_px >= -9'sd56 && w_along_px < 9'sd6 && w_perp_px <= 8'd22) begin
            // 3 parallel high-speed bus data trails behind Wang!
            if (w_perp_px <= 8'd2 || (w_perp_px >= 8'd11 && w_perp_px <= 8'd13) || (w_perp_px >= 8'd19 && w_perp_px <= 8'd21)) begin
              if ((((-w_along_px[7:0]) + {state.frame_seq[3:0], 2'b0}) & 8'h0F) < 8'd9) begin
                ffx_hit_c   = 1'b1;
                ffx_rgb_c   = (w_perp_px <= 8'd2) ? 12'hFD3 : 12'h5EF;
                ffx_blend_c = 2'd3; // ADDITIVE speed streaks
              end
            end else if (!gfx_hit_c) begin
              gfx_hit_c = 1'b1; gfx_rgb_c = 12'hD71; gfx_blend_c = 2'd2; // Slipstream glow
            end
          end
          // 30% DR golden circular armor ring around body
          if (hfx_r2_c >= 14'd529 && hfx_r2_c <= 14'd729 && !ffx_hit_c) begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'hFD2; gfx_blend_c = 2'd3;
          end
        end else if (state.heroes[0].anim_state == ANIM_MMB_CAST && !ffx_hit_c) begin
          // Expanding EMP release flare rings around Wang
          if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'h8FF; ffx_blend_c = 2'd3;
          end
        end else if (state.heroes[0].respawn_sec[1:0] == 2'd2 && !gfx_hit_c &&
                     hfx_r2_c >= 15'd625 && hfx_r2_c <= 15'd841) begin
          // Primed 3rd-Hit golden spark aura (true circle, rotating shimmer!)
          if (((hfx_dx_s[3:0] ^ hfx_dy_s[3:0] ^ state.frame_seq[4:1]) & 4'h3) != 4'd0) begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'hFA2; gfx_blend_c = 2'd3;
          end
        end
        // Pulsing golden-orange reload ring around Wang while reloading SW0-SW7
        if (state.heroes[0].reloading && hfx_r2_c >= 15'd576 && hfx_r2_c <= 15'd900) begin
          ffx_hit_c   = 1'b1;
          ffx_rgb_c   = state.frame_seq[3] ? 12'hFD2 : 12'hF62;
          ffx_blend_c = 2'd3;
        end
      end else if (hfx_sel_c == 2'd2) begin
        // --- 2P Yang Shun-Ren Circular VFX ---
        if (state.heroes[1].anim_state == ANIM_LMB_CHARGE) begin
          // Shrinking TRUE-CIRCULAR "死亡綻放" sniper focus ring + 4 locking ticks!
          if (({2'd0, hfx_r2_c} >= hfx_rc_lo2_c && {2'd0, hfx_r2_c} <= hfx_rc_hi2_c) ||
              ((hfx_adx_c <= 8'd1 && hfx_ady_c + 8'd4 >= hfx_rc_c && hfx_ady_c <= hfx_rc_c + 8'd5) ||
               (hfx_ady_c <= 8'd1 && hfx_adx_c + 8'd4 >= hfx_rc_c && hfx_adx_c <= hfx_rc_c + 8'd5))) begin
            ffx_hit_c   = 1'b1;
            ffx_rgb_c   = (ychg_rem_c <= 5'd6) ? 12'hFF8 : 12'hF4A;
            ffx_blend_c = 2'd3; // ADDITIVE
          end
        end else if (state.heroes[1].anim_state == ANIM_MMB_CAST) begin
          // 舜人 Arrival: expanding double circular cyan shockwave + sharp 4-point diamond starburst!
          if ((hfx_adx_c <= 8'd1 && hfx_ady_c <= 8'd26) || (hfx_ady_c <= 8'd1 && hfx_adx_c <= 8'd26) ||
              (hfx_adx_c + hfx_ady_c <= 8'd14 && (hfx_adx_c <= 8'd4 || hfx_ady_c <= 8'd4))) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'hEFF; ffx_blend_c = 2'd3; // 4-point starburst!
          end else if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'h4EF; ffx_blend_c = 2'd3;
          end else if (hfx_r2_c >= hfx_r2_lo2_c && hfx_r2_c <= hfx_r2_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFF; ffx_blend_c = 2'd3;
          end
        end else if (state.heroes[1].anim_state == ANIM_LMB_CAST && y_anim_rem_c >= 5'd6) begin
          // Sniper muzzle recoil shockwave ring (cyan-magenta!)
          if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = (hfx_r2_c >= hfx_r1_lo2_c + 14'd60) ? 12'hF3A : 12'h4FF; ffx_blend_c = 2'd3;
          end
        end else if (state.heroes[1].anim_state == ANIM_RMB_CAST && y_anim_rem_c >= 5'd7) begin
          // Backhop landing violet burst ring
          if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'hD4F; ffx_blend_c = 2'd3;
          end
        end else if (state.heroes[1].anim_state == ANIM_AA && y_anim_rem_c >= 5'd10) begin
          // Quick golden AA muzzle spark ring + crossflare
          if ((hfx_adx_c <= 8'd1 && hfx_ady_c <= 8'd14) || (hfx_ady_c <= 8'd1 && hfx_adx_c <= 8'd14)) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFF8; ffx_blend_c = 2'd3;
          end
        end

        // 排隊理論: True circular 6-chamber golden magazine progress ring (60 deg/sector!)
        if (state.heroes[1].reloading && hfx_r2_c >= 14'd576 && hfx_r2_c <= 14'd900) begin
          hfx_a7_c    = {hfx_adx_c, 3'd0} - {3'd0, hfx_adx_c}; // adx * 7
          hfx_a4_c    = {1'b0, hfx_ady_c, 2'd0};               // ady * 4
          hfx_sdiff_c = (hfx_a7_c >= hfx_a4_c) ? (hfx_a7_c - hfx_a4_c) : (hfx_a4_c - hfx_a7_c);
          y_rel_gap_c = (hfx_sdiff_c <= 11'd12) || (hfx_ady_c <= 8'd1);
          if (hfx_dy_s < 13'sd0)
            y_rel_sec_c = (hfx_a7_c <= hfx_a4_c) ? 3'd0 : (hfx_dx_s >= 13'sd0 ? 3'd1 : 3'd5);
          else
            y_rel_sec_c = (hfx_a7_c <= hfx_a4_c) ? 3'd3 : (hfx_dx_s >= 13'sd0 ? 3'd2 : 3'd4);
          y_rel_fill_c = (y_reload_rem_c > 5'd15) ? 3'd0 :
                         (y_reload_rem_c > 5'd12) ? 3'd1 :
                         (y_reload_rem_c > 5'd9)  ? 3'd2 :
                         (y_reload_rem_c > 5'd6)  ? 3'd3 :
                         (y_reload_rem_c > 5'd3)  ? 3'd4 :
                         (y_reload_rem_c > 5'd0)  ? 3'd5 : 3'd6;
          if (!y_rel_gap_c) begin
            ffx_hit_c = 1'b1;
            if (y_rel_sec_c < y_rel_fill_c) begin
              ffx_rgb_c = 12'hFD2; ffx_blend_c = 2'd3; // Loaded gold chamber
            end else if (y_rel_sec_c == y_rel_fill_c) begin
              ffx_rgb_c = state.frame_seq[2] ? 12'hFFF : 12'hFA2; ffx_blend_c = 2'd3; // Pulsing loading chamber
            end else begin
              ffx_rgb_c = 12'h642; ffx_blend_c = 2'd2; // Unloaded chamber slot
            end
          end
        end

        // 指數退避: Rotating curved cyan haste wind-arcs around feet!
        if (state.heroes[1].hasted && !gfx_hit_c && hfx_r2_c >= 14'd676 && hfx_r2_c <= 14'd961 &&
            ((hfx_adx_c >= 8'd14) ^ state.frame_seq[3]) && hfx_dy_s >= 13'sd0) begin
          gfx_hit_c = 1'b1; gfx_rgb_c = 12'h4FF; gfx_blend_c = 2'd3;
        end
      end else if (hfx_sel_c == 2'd3) begin
        // --- Yang Departure Portal (MMB 舜人) / Recoil Shockwave (RMB 指數退避) ---
        if (state.heroes[1].anim_state == ANIM_MMB_CAST) begin
          if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'h4EF; ffx_blend_c = 2'd3;
          end else if ((hfx_adx_c <= 8'd1 && hfx_ady_c <= hfx_r1_c[6:0]) || (hfx_ady_c <= 8'd1 && hfx_adx_c <= hfx_r1_c[6:0])) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'hEFF; ffx_blend_c = 2'd3;
          end else if (hfx_r2_c < hfx_r1_lo2_c) begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'h14C; gfx_blend_c = 2'd1; // Spatial rift void
          end
        end else begin
          // RMB 指數退避 expanding violet recoil puff
          if (hfx_r2_c >= hfx_r1_lo2_c && hfx_r2_c <= hfx_r1_hi2_c) begin
            ffx_hit_c = 1'b1; ffx_rgb_c = 12'hE4F; ffx_blend_c = 2'd3;
          end else if (hfx_r2_c < hfx_r1_lo2_c) begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'h71B; gfx_blend_c = 2'd2;
          end
        end
      end
    end

    // Yang LMB "森圖爾特的死亡綻放" 320px Sniper Corridor / MMB+RMB Connecting Warp Ribbon (DSP projected)
    ychg_perp_abs_c = (ychg_perp_s < 18'sd0) ? (-ychg_perp_s) : ychg_perp_s;
    ychg_l_px       = ychg_along_s[14:5];
    ychg_p_px       = ychg_perp_abs_c[14:5];
    ychg_rail_d_c   = (ychg_p_px >= ychg_rail_w_c) ? (ychg_p_px - ychg_rail_w_c) : (ychg_rail_w_c - ychg_p_px);

    aim_in_box_c    = show_aim_arrow_c && self_in_r2_c && (self_r2_c <= 17'd20736) &&
                      !(VIEWER_IDX == 1'b1 && state.heroes[1].anim_state == ANIM_LMB_CHARGE);
    aim_perp_abs_c  = (aim_perp_s < 17'sd0) ? (-aim_perp_s) : aim_perp_s;
    aim_l_px        = aim_along_s[12:5];
    aim_p_px        = aim_perp_abs_c[12:5];

    if (ychg_active_c && ychg_in_box_c && ychg_along_s >= 18'sd0 && ychg_l_px >= 10'd14 && ychg_l_px <= 10'd324) begin
      if (ychg_l_px >= 10'd316 && ychg_p_px <= 10'd12) begin
        ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFF6; ffx_blend_c = 2'd0; // Target-lock end crossbar
      end else if (ychg_l_px <= 10'd320 && ychg_p_px <= 10'd1) begin
        ffx_hit_c = 1'b1; ffx_blend_c = 2'd3; // High-energy laser centerline + racing pulses
        if (((ychg_l_px[7:0] - {state.frame_seq[4:0], 2'b0}) & 8'h1F) < 8'd6)
          ffx_rgb_c = 12'hFF9;
        else
          ffx_rgb_c = (ychg_rem_c <= 5'd8) ? 12'hFFF : 12'hF44;
      end else if (ychg_rail_d_c <= 10'd1 && ychg_l_px <= 10'd320) begin
        ffx_hit_c = 1'b1; ffx_blend_c = 2'd3; // Converging crimson/gold sniper rails
        ffx_rgb_c = (ychg_rem_c <= 5'd6) ? 12'hFF8 : 12'hF25;
      end else if (!gfx_hit_c && ychg_l_px <= 10'd320 && ychg_p_px <= 10'd7) begin
        // Smooth alpha-blended crimson kill corridor (ZERO checkerboard!)
        gfx_hit_c   = 1'b1;
        gfx_rgb_c   = (ychg_rem_c <= 5'd8) ? 12'hF34 : 12'hC13;
        gfx_blend_c = (ychg_rem_c <= 5'd8) ? 2'd1 : 2'd2;
      end
    end else if (yang_lmb_prev_c && ychg_in_box_c && ychg_along_s >= 18'sd0 && ychg_l_px >= 10'd140 && ychg_l_px <= 10'd320) begin
      // Extended 320 px sky-blue sniper aim sightline while holding LMB (pre-release!)
      if (ychg_p_px <= 10'd1 || (ychg_l_px >= 10'd316 && ychg_p_px <= 10'd8)) begin
        gfx_hit_c = 1'b1; gfx_rgb_c = 12'h8EF; gfx_blend_c = 2'd3;
      end else if (ychg_p_px <= 10'd5 && !gfx_hit_c) begin
        gfx_hit_c = 1'b1; gfx_rgb_c = 12'h4BF; gfx_blend_c = 2'd2;
      end
    end else if (ywarp_active_c && ywarp_len_r >= 10'd20 && ychg_in_box_c && y_anim_rem_c >= 5'd5 &&
                 ychg_along_s >= 18'sd0 && ychg_l_px <= ywarp_len_r && ychg_p_px <= 10'd8) begin
      // Connecting warp / backhop ribbon across stone walls!
      if (state.heroes[1].anim_state == ANIM_MMB_CAST) begin
        if (ychg_p_px <= 10'd2) begin
          ffx_hit_c = 1'b1; ffx_rgb_c = 12'hEFF; ffx_blend_c = 2'd3;
        end else if (ychg_p_px <= 10'd7) begin
          ffx_hit_c = 1'b1; ffx_rgb_c = 12'h2CF; ffx_blend_c = 2'd1;
        end
      end else begin
        // RMB 指數退避 aerodynamic violet-cyan ribbon
        if (ychg_p_px <= 10'd1) begin
          ffx_hit_c = 1'b1; ffx_rgb_c = 12'hF9F; ffx_blend_c = 2'd3;
        end else if (ychg_p_px <= 10'd6 && (((ychg_l_px[4:0] + state.frame_seq[4:0]) & 5'h07) < 5'd5)) begin
          ffx_hit_c = 1'b1; ffx_rgb_c = 12'h93F; ffx_blend_c = 2'd1;
        end
      end
    end

    if (!gfx_hit_c && aim_in_box_c && aim_along_s >= 17'sd0) begin
      if (aim_l_px >= 8'd18 && aim_l_px < 8'd116 && aim_p_px <= 8'd15) begin
        aim_dia_dl = (aim_l_px >= 8'd110) ? (aim_l_px - 8'd110) : (8'd110 - aim_l_px);
        if (aim_l_px >= 8'd104 && aim_l_px <= 8'd116 &&
            (aim_dia_dl + aim_p_px) >= 8'd4 && (aim_dia_dl + aim_p_px) <= 8'd6) begin
          gfx_hit_c = 1'b1; gfx_rgb_c = 12'h9FF; gfx_blend_c = 2'd3; // Glowing diamond ornament
        end else if (aim_p_px <= 8'd1 && aim_l_px >= 8'd22) begin
          gfx_hit_c = 1'b1; gfx_rgb_c = 12'h5CF; gfx_blend_c = 2'd3; // Center spear beam
        end else if (aim_p_px >= 8'd14 || aim_l_px == 8'd18) begin
          gfx_hit_c = 1'b1; gfx_rgb_c = 12'h7EF; gfx_blend_c = 2'd1; // Sky-blue edge
        end else begin
          gfx_hit_c = 1'b1; gfx_rgb_c = 12'h4BF; gfx_blend_c = 2'd2; // Smooth ALPHA 25% corridor fill!
        end
      end else if (aim_l_px >= 8'd116 && aim_l_px <= 8'd140) begin
        aim_tip_rem = 8'd140 - aim_l_px;
        aim_tip_w   = aim_tip_rem - (aim_tip_rem >> 2);
        if (aim_p_px <= aim_tip_w) begin
          if (aim_p_px <= 8'd1 && aim_l_px <= 8'd134) begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'h9FF; gfx_blend_c = 2'd3;
          end else if ((aim_p_px + 8'd2 >= aim_tip_w) || (aim_l_px <= 8'd117 && aim_p_px >= 8'd13)) begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'h9FF; gfx_blend_c = 2'd1;
          end else begin
            gfx_hit_c = 1'b1; gfx_rgb_c = 12'h5CF; gfx_blend_c = 2'd2; // Smooth arrowhead fill
          end
        end
      end
    end

    // ------------------------------------------------------------------------
    // Priority 1: DSP Unit 4 — Universal Directional Projectile Renderer (ALL 6 Types!)
    // ------------------------------------------------------------------------
    if (pbeam_hit_c) begin
      pbeam_perp_abs_c = (pbeam_perp_s < 16'sd0) ? (-pbeam_perp_s) : pbeam_perp_s;
      pbeam_l_px       = pbeam_along_s[13:5];
      pbeam_p_px       = pbeam_perp_abs_c[12:5];

      unique case (pbeam_type_c)
        PROJ_YANG_LMB: begin
          // 死亡綻放 58x16 px blazing white-cyan-magenta piercing sniper beam + shock head
          if (pbeam_l_px >= -9'sd46 && pbeam_l_px <= 9'sd12 && pbeam_p_px <= 8'd8) begin
            if (pbeam_l_px >= -9'sd30 && pbeam_l_px <= 9'sd11 && pbeam_p_px <= 8'd2) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFF; ffx_blend_c = 2'd0;
            end else if (pbeam_l_px >= -9'sd38 && pbeam_l_px <= 9'sd12 && pbeam_p_px <= 8'd5) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'h5FF; ffx_blend_c = 2'd3;
            end else if (pbeam_l_px >= -9'sd34 || (pbeam_p_px <= 8'd6)) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hF3A; ffx_blend_c = 2'd3;
            end else begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hC16; ffx_blend_c = 2'd1;
            end
          end
        end
        PROJ_YANG_RMB: begin
          // 指數退避 32x14 px razor violet slow-lance + swept chevron fins
          if (pbeam_l_px >= -9'sd22 && pbeam_l_px <= 9'sd10 && pbeam_p_px <= 8'd7) begin
            if (pbeam_l_px >= -9'sd10 && pbeam_l_px <= 9'sd9 && pbeam_p_px <= 8'd1) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFF; ffx_blend_c = 2'd0;
            end else if (pbeam_l_px >= -9'sd4 && pbeam_l_px <= 9'sd6 && pbeam_p_px <= 8'd6 &&
                         (pbeam_l_px + $signed({1'b0, pbeam_p_px}) <= 9'sd7)) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hE4F; ffx_blend_c = 2'd3;
            end else if (pbeam_p_px <= 8'd3) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'h92F; ffx_blend_c = 2'd1;
            end
          end
        end
        PROJ_YANG_AA: begin
          // Sleek 20x8 px golden plasma bolt
          if (pbeam_l_px >= -9'sd14 && pbeam_l_px <= 9'sd6 && pbeam_p_px <= 8'd4) begin
            if (pbeam_l_px >= -9'sd5 && pbeam_l_px <= 9'sd5 && pbeam_p_px <= 8'd1) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFF; ffx_blend_c = 2'd0;
            end else if (pbeam_l_px >= -9'sd8 && pbeam_p_px <= 8'd3) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFB2; ffx_blend_c = 2'd3;
            end else if (pbeam_p_px <= 8'd2) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hE71; ffx_blend_c = 2'd1;
            end
          end
        end
        PROJ_TOWER: begin
          // Glowing team plasma comet orb + tapering tail
          if (pbeam_l_px >= -9'sd16 && pbeam_l_px <= 9'sd6 && pbeam_p_px <= 8'd6) begin
            if (pbeam_l_px >= -9'sd3 && pbeam_l_px <= 9'sd3 && pbeam_p_px <= 8'd3) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFF; ffx_blend_c = 2'd0;
            end else if (pbeam_l_px >= -9'sd6 && pbeam_l_px <= 9'sd5 && pbeam_p_px <= 8'd5) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = (pbeam_team_c == TEAM_1P) ? 12'h3BF : 12'hF52; ffx_blend_c = 2'd3;
            end else if (pbeam_p_px <= 8'd3) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = (pbeam_team_c == TEAM_1P) ? 12'h28F : 12'hD31; ffx_blend_c = 2'd1;
            end
          end
        end
        PROJ_MINION_CAN: begin
          // Fiery cannonball orb + glow tail
          if (pbeam_l_px >= -9'sd12 && pbeam_l_px <= 9'sd5 && pbeam_p_px <= 8'd5) begin
            if (pbeam_l_px >= -9'sd2 && pbeam_l_px <= 9'sd2 && pbeam_p_px <= 8'd2) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFA; ffx_blend_c = 2'd0;
            end else if (pbeam_l_px >= -9'sd5 && pbeam_p_px <= 8'd4) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = (pbeam_team_c == TEAM_1P) ? 12'h3DF : 12'hF72; ffx_blend_c = 2'd3;
            end else if (pbeam_p_px <= 8'd2) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = (pbeam_team_c == TEAM_1P) ? 12'h27D : 12'hC41; ffx_blend_c = 2'd1;
            end
          end
        end
        default: begin
          // PROJ_MINION_RNG energy bolt
          if (pbeam_l_px >= -9'sd9 && pbeam_l_px <= 9'sd4 && pbeam_p_px <= 8'd3) begin
            if (pbeam_l_px >= -9'sd2 && pbeam_l_px <= 9'sd2 && pbeam_p_px <= 8'd1) begin
              ffx_hit_c = 1'b1; ffx_rgb_c = 12'hFFF; ffx_blend_c = 2'd0;
            end else begin
              ffx_hit_c = 1'b1; ffx_rgb_c = (pbeam_team_c == TEAM_1P) ? 12'h4EF : 12'hFA3; ffx_blend_c = 2'd3;
            end
          end
        end
      endcase
    end

    // ------------------------------------------------------------------------
    // Priority 2: 16 Minions (two-phase: minimal loop + 1 post-decode -> massive LUT cut!)
    // ------------------------------------------------------------------------
    for (int m = 0; m < MAX_MINIONS; m++) begin
      if (state.minions[m].active && ((state.minions[m].team == VIEWER_TEAM) || ent_vis_r[m])) begin
        m_dx_c = wx_p16_c - to_vx(state.minions[m].x);
        m_dy_c = wy_p16_c - to_vy(state.minions[m].y);
        if (m_dx_c[11:5] == 7'd0) begin
          if (!m_hp_hit_c && m_dy_c[11:2] == 10'h3FF && m_dy_c[1:0] != 2'd3) begin
            m_hp_hit_c = 1'b1;
            m_hp_idx_c = m[3:0];
            mbx_c      = m_dx_c[4:0];
          end
          if (!m_sp_hit_c && m_dy_c[11:5] == 7'd0) begin
            m_sp_hit_c = 1'b1;
            m_sp_idx_c = m[3:0];
            mr_x_c     = m_dx_c[4:0];
            mr_y_c     = m_dy_c[4:0];
          end
        end
      end
    end
    if (!hpbar_hit_c && m_hp_hit_c) begin
      hpbar_hit_c = 1'b1;
      hpbar_rgb_c = state.minions[m_hp_idx_c].knocked_up ? 12'hFF3 :
                    (state.minions[m_hp_idx_c].hp > 12'd0 && mbx_c[4:1] <= state.minions[m_hp_idx_c].hp_ratio_q4) ?
                    ((state.minions[m_hp_idx_c].team == VIEWER_TEAM) ? 12'h3DF : 12'hF43) : 12'h222;
    end
    if (!spr_hit_c && m_sp_hit_c) begin
      vdir_c     = VIEW_FLIP ? (state.minions[m_sp_idx_c].facing_dir ^ 3'd4) : state.minions[m_sp_idx_c].facing_dir;
      spr_hit_c  = 1'b1;
      spr_mode_c = 2'd1; // 12-bit direct RGB444 minion BRAM
      spr_slot_c = {2'd0,
                    (state.minions[m_sp_idx_c].team == TEAM_2P),
                    (state.minions[m_sp_idx_c].mtype == MINION_MELEE)  ? {1'b0, state.frame_seq[3]} :
                    (state.minions[m_sp_idx_c].mtype == MINION_RANGED) ? 2'd2 : 2'd3};
      spr_pal_c  = 3'd0;
      spr_tint_c = 2'd0;
      spr_px_x_c = {1'b0, (vdir_c == DIR_W || vdir_c == DIR_NW || vdir_c == DIR_SW) ? (5'd31 - mr_x_c) : mr_x_c};
      spr_px_y_c = {1'b0, mr_y_c};
      spr_team_c = state.minions[m_sp_idx_c].team;
    end

    // ------------------------------------------------------------------------
    // Priority 3: 2 Heroes (64x64 8b BRAM + Exact HP/MaxHP Bar + Level Badge)
    // ------------------------------------------------------------------------
    for (int h = 0; h < NUM_HEROES; h++) begin
      hx_v = to_vx(state.heroes[h].x);
      hy_v = to_vy(state.heroes[h].y);
      hvis_c = state.heroes[h].alive && ((h == VIEWER_IDX) || state.heroes[h].revealed);
      h_is_stealthed_c = (h == VIEWER_IDX) && (state.heroes[h].bush_id != 3'd0) && !state.heroes[h].revealed;

      if (hvis_c) begin
        // Hero Level Badge (1..15) immediately to the left of overhead HP bar
        if (!hpbar_hit_c &&
            wx_s1 + 12'd28 >= hx_v && wx_s1 + 12'd18 < hx_v &&
            wy_s1 + 12'd40 >= hy_v && wy_s1 + 12'd33 < hy_v) begin
          lv_dx_c   = wx_s1 + 12'd28 - hx_v; // 0..9
          lv_dy_c   = wy_s1 + 12'd40 - hy_v; // 0..6
          lv_val_c  = (state.heroes[h].level == 4'd0) ? 4'd1 : state.heroes[h].level;
          lv_tens_c = (lv_val_c >= 4'd10);
          lv_ones_c = lv_tens_c ? (lv_val_c - 4'd10) : lv_val_c;
          hpbar_hit_c = 1'b1;
          hpbar_rgb_c = (h == VIEWER_IDX) ? 12'h136 : 12'h511;
          if (lv_dy_c >= 4'd1 && lv_dy_c <= 4'd5) begin
            if (lv_tens_c) begin
              if (lv_dx_c >= 4'd1 && lv_dx_c <= 4'd3) begin
                g_req_c = 1'b1; g_ch_c = 5'd1; g_row_c = lv_dy_c[2:0] - 3'd1; g_col_c = lv_dx_c[1:0] - 2'd1; g_fg_c = 12'hFF4;
              end else if (lv_dx_c >= 4'd5 && lv_dx_c <= 4'd7) begin
                g_req_c = 1'b1; g_ch_c = {1'b0, lv_ones_c}; g_row_c = lv_dy_c[2:0] - 3'd1; g_col_c = lv_dx_c[1:0] - 2'd1; g_fg_c = 12'hFF4;
              end
            end else begin
              if (lv_dx_c >= 4'd3 && lv_dx_c <= 4'd5) begin
                g_req_c = 1'b1; g_ch_c = {1'b0, lv_ones_c}; g_row_c = lv_dy_c[2:0] - 3'd1; g_col_c = lv_dx_c - 4'd3; g_fg_c = 12'hFF4;
              end
            end
          end
        end

        // Exact cur_hp / current-level max_hp Overhead Bar (32px centered above 64x64 head)
        if (!hpbar_hit_c &&
            wx_s1 + 12'd16 >= hx_v && wx_s1 < hx_v + 12'd16 &&
            wy_s1 + 12'd38 >= hy_v && wy_s1 + 12'd34 < hy_v) begin
          hbx_c       = {1'b0, wx_s1[4:0] + 5'd16 - hx_v[4:0]};
          hpbar_hit_c = 1'b1;
          hpbar_rgb_c = state.heroes[h].god_mode ? 12'hFD2 :
                        ((state.heroes[h].hp > 14'd0 && hbx_c[4:1] <= h_hp_q4_r[h]) ?
                        ((h == VIEWER_IDX) ? 12'h2E4 : 12'hF33) : 12'h222);
          if (!state.heroes[h].god_mode && state.heroes[h].shield > 12'd0 && hbx_c[4:1] >= 4'd13) hpbar_rgb_c = 12'hEEF;
        end

        // 64x64 Hero Sprite (9 poses + zero-cost hardware horizontal mirror for West!)
        if (!spr_hit_c &&
            wx_s1 + 12'd32 >= hx_v && wx_s1 < hx_v + 12'd32 &&
            wy_s1 + 12'd32 >= hy_v && wy_s1 < hy_v + 12'd32) begin
          if (!h_is_stealthed_c || (wx_s1[0] ^ wy_s1[0])) begin
            hx_c   = wx_s1 + 12'd32 - hx_v;
            hy_c   = wy_s1 + 12'd32 - hy_v;
            vdir_c = VIEW_FLIP ? (state.heroes[h].facing_dir ^ 3'd4) : state.heroes[h].facing_dir;
            if (vdir_c == DIR_N)      h_row_c = 4'd3; // Back
            else if (vdir_c == DIR_S) h_row_c = 4'd0; // Front
            else                      h_row_c = 4'd6; // Side (flip when West)
            h_col_c = (state.heroes[h].anim_state == ANIM_IDLE ||
                       state.heroes[h].anim_state == ANIM_STUNNED ||
                       state.heroes[h].anim_state == ANIM_RELOAD) ? 2'd0 :
                      (state.frame_seq[4:3] == 2'd0) ? 2'd1 :
                      (state.frame_seq[4:3] == 2'd2) ? 2'd2 : 2'd0;
            spr_hit_c     = 1'b1;
            spr_stealth_c = h_is_stealthed_c;
            spr_mode_c    = 2'd0;
            spr_slot_c    = ((h == 0) ? 5'd0 : 5'd9) + {1'b0, h_row_c} + {3'd0, h_col_c};
            spr_pal_c     = (h == 0) ? 3'd0 : 3'd1;
            spr_tint_c    = 2'd0;
            spr_px_x_c    = (vdir_c == DIR_W || vdir_c == DIR_NW || vdir_c == DIR_SW) ? (6'd63 - hx_c) : hx_c;
            spr_px_y_c    = hy_c;
            spr_team_c    = (h == 0) ? TEAM_1P : TEAM_2P;
          end
        end
      end
    end

    // ------------------------------------------------------------------------
    // Priority 4: Boss (64x64, visually shifted UP 12px in Caesar Pool) & Vanguard
    // ------------------------------------------------------------------------
    by_draw_c = (by_v >= 12'd12) ? (by_v - 12'd12) : 12'd0;
    if (!spr_hit_c && state.boss.alive && ent_vis_r[16] &&
        wx_s1 + 12'd32 >= bx_v && wx_s1 < bx_v + 12'd32 &&
        wy_s1 + 12'd32 >= by_draw_c && wy_s1 < by_draw_c + 12'd32) begin
      hx_c       = wx_s1 + 12'd32 - bx_v;
      hy_c       = wy_s1 + 12'd32 - by_draw_c;
      spr_hit_c  = 1'b1;
      spr_mode_c = 2'd0;
      spr_slot_c = (state.boss.slam_telegraph || state.boss.hit_cnt == 2'd2) ? 5'd21 : 5'd20;
      spr_pal_c  = 3'd3;
      spr_tint_c = 2'd0;
      spr_px_x_c = hx_c;
      spr_px_y_c = hy_c;
      spr_team_c = TEAM_2P;
    end
    if (!hpbar_hit_c && state.boss.alive && ent_vis_r[16] &&
        wx_s1 + 12'd16 >= bx_v && wx_s1 < bx_v + 12'd16 &&
        wy_s1 + 12'd38 >= by_draw_c && wy_s1 + 12'd34 < by_draw_c) begin
      hbx_c       = {1'b0, wx_s1[4:0] + 5'd16 - bx_v[4:0]};
      hpbar_hit_c = 1'b1;
      hpbar_rgb_c = (state.boss.hp > 14'd0 && hbx_c[4:1] <= state.boss.hp_ratio_q4) ? 12'hB3F : 12'h222;
    end
    if (!spr_hit_c && state.vanguard.active && ((state.vanguard.team == VIEWER_TEAM) || ent_vis_r[17]) &&
        wx_s1 + 12'd32 >= vx_v && wx_s1 < vx_v + 12'd32 &&
        wy_s1 + 12'd32 >= vy_v && wy_s1 < vy_v + 12'd32) begin
      hx_c       = wx_s1 + 12'd32 - vx_v;
      hy_c       = wy_s1 + 12'd32 - vy_v;
      vdir_c     = VIEW_FLIP ? (state.vanguard.facing_dir ^ 3'd4) : state.vanguard.facing_dir;
      spr_hit_c  = 1'b1;
      spr_mode_c = 2'd0;
      spr_slot_c = state.frame_seq[4] ? 5'd21 : 5'd20;
      spr_pal_c  = 3'd3;
      spr_tint_c = (state.vanguard.team == TEAM_1P) ? 2'd1 : 2'd2;
      spr_px_x_c = (vdir_c == DIR_W || vdir_c == DIR_NW || vdir_c == DIR_SW) ? (6'd63 - hx_c) : hx_c;
      spr_px_y_c = hy_c;
      spr_team_c = state.vanguard.team;
    end
    if (!hpbar_hit_c && state.vanguard.active && ((state.vanguard.team == VIEWER_TEAM) || ent_vis_r[17]) &&
        wx_s1 + 12'd16 >= vx_v && wx_s1 < vx_v + 12'd16 &&
        wy_s1 + 12'd38 >= vy_v && wy_s1 + 12'd34 < vy_v) begin
      hbx_c       = {1'b0, wx_s1[4:0] + 5'd16 - vx_v[4:0]};
      hpbar_hit_c = 1'b1;
      hpbar_rgb_c = (state.vanguard.hp > 14'd0 && hbx_c[4:1] <= state.vanguard.hp_ratio_q4) ?
                    ((state.vanguard.team == VIEWER_TEAM) ? 12'h3BF : 12'hF83) : 12'h222;
    end

    // ------------------------------------------------------------------------
    // Priority 5: 4 高為元 Towers (two-phase: minimal loop + 1 post-decode)
    // ------------------------------------------------------------------------
    for (int t = 0; t < NUM_TOWERS; t++) begin
      if (state.towers[t].alive) begin
        t_dx_c = wx_p32_c - to_vx(TOWER_X[t]);
        t_dy_c = wy_p32_c - to_vy(TOWER_Y[t]);
        if (t_dx_c[11:6] == 6'd0) begin
          if (!t_hp_hit_c && (t_dx_c[5] ^ t_dx_c[4]) &&
              t_dy_c[11:3] == 9'h1FF && t_dy_c[2:0] >= 3'd2 && t_dy_c[2:0] <= 3'd5) begin
            t_hp_hit_c = 1'b1;
            t_hp_idx_c = t[1:0];
            t_hbx_c    = {~t_dx_c[4], t_dx_c[3:0]};
          end
          if (!t_sp_hit_c && t_dy_c[11:6] == 6'd0) begin
            t_sp_hit_c = 1'b1;
            t_sp_idx_c = t[1:0];
            t_sx_c     = t_dx_c[5:0];
            t_sy_c     = t_dy_c[5:0];
          end
        end
      end
    end
    if (!hpbar_hit_c && t_hp_hit_c) begin
      hpbar_hit_c = 1'b1;
      hpbar_rgb_c = (state.towers[t_hp_idx_c].hp_div2 > 12'd0 && t_hbx_c[4:1] <= t_hp_q4_r[t_hp_idx_c]) ?
                    (state.towers[t_hp_idx_c].no_minion_dr ? (!t_hp_idx_c[1] ? 12'h9CD : 12'hDB8)
                                                           : (!t_hp_idx_c[1] ? 12'h39F : 12'hF44)) : 12'h222;
    end
    if (!spr_hit_c && t_sp_hit_c) begin
      spr_hit_c  = 1'b1;
      spr_mode_c = 2'd0;
      spr_slot_c = (state.towers[t_sp_idx_c].ramp_stack > 2'd0 || (!state.towers[t_sp_idx_c].no_minion_dr && state.frame_seq[4])) ? 5'd19 : 5'd18;
      spr_pal_c  = 3'd2;
      spr_tint_c = 2'd0;
      spr_px_x_c = t_sx_c;
      spr_px_y_c = t_sy_c;
      spr_team_c = !t_sp_idx_c[1] ? TEAM_1P : TEAM_2P;
    end

    // ------------------------------------------------------------------------
    // Priority 6: 2 Medpacks (16x16 procedural)
    // ------------------------------------------------------------------------
    for (int mp = 0; mp < NUM_MEDPACKS; mp++) begin
      mpx_v = to_vx(MEDPACK_X[mp]);
      mpy_v = to_vy(MEDPACK_Y[mp]);
      if (!spr_hit_c && state.medpack_active[mp] &&
          wx_s1 + 12'd8 >= mpx_v && wx_s1 < mpx_v + 12'd8 &&
          wy_s1 + 12'd8 >= mpy_v && wy_s1 < mpy_v + 12'd8) begin
        spr_hit_c  = 1'b1;
        spr_mode_c = 2'd2;
        spr_slot_c = 5'd0; // Procedural Medpack
        spr_pal_c  = 3'd0;
        spr_tint_c = 2'd0;
        spr_px_x_c = {2'd0, wx_s1[3:0] + 4'd8 - mpx_v[3:0]};
        spr_px_y_c = {2'd0, wy_s1[3:0] + 4'd8 - mpy_v[3:0]};
        spr_team_c = TEAM_1P;
      end
    end

    // ------------------------------------------------------------------------
    // Priority 7: 2 Nexuses (128x128 8b Opt 3 Crystal Shield + 64px HP Bar)
    // ------------------------------------------------------------------------
    for (int n = 0; n < NUM_NEXUS; n++) begin
      nex_x_c = (n == 0) ? NEXUS_1P_X : NEXUS_2P_X;
      nex_y_c = (n == 0) ? NEXUS_1P_Y : NEXUS_2P_Y;
      nx_v    = to_vx(nex_x_c);
      ny_v    = to_vy(nex_y_c);
      if (state.nexus_hp[n] > 12'd0) begin
        if (!hpbar_hit_c &&
            wx_s1 + 12'd32 >= nx_v && wx_s1 < nx_v + 12'd32 &&
            wy_s1 + 12'd68 >= ny_v && wy_s1 + 12'd64 < ny_v) begin
          hbx_c       = wx_s1 + 12'd32 - nx_v; // 0..63
          hpbar_hit_c = 1'b1;
          hpbar_rgb_c = (hbx_c[5:2] <= n_hp_q4_r[n]) ? ((n == 0) ? 12'h28F : 12'hE33) : 12'h222;
        end
        if (!spr_hit_c &&
            wx_s1 + 12'd64 >= nx_v && wx_s1 < nx_v + 12'd64 &&
            wy_s1 + 12'd64 >= ny_v && wy_s1 < ny_v + 12'd64) begin
          nex_rx_c   = wx_s1 + 12'd64 - nx_v; // 0..127
          nex_ry_c   = wy_s1 + 12'd64 - ny_v; // 0..127
          spr_hit_c  = 1'b1;
          spr_mode_c = 2'd3; // 128x128 4-bit Nexus Opt 3
          spr_slot_c = {2'd0, (state.nexus_hp[n] <= 12'd1500), nex_ry_c[6], nex_rx_c[6]};
          spr_pal_c  = 3'd4;
          spr_tint_c = 2'd0;
          spr_px_x_c = nex_rx_c[5:0];
          spr_px_y_c = nex_ry_c[5:0];
          spr_team_c = (n == 0) ? TEAM_1P : TEAM_2P;
        end
      end
    end

    // Single shared calc_bush_id for Main Screen & Minimap (mutually exclusive pixels!)
    w_xw_s1          = VIEW_FLIP ? (12'd1023 - wx_s1) : wx_s1;
    w_yw_s1          = VIEW_FLIP ? (12'd1535 - wy_s1) : wy_s1;
    in_mm_box_c      = (vc_s1 >= 10'd23 && vc_s1 <= 10'd120 && hc_s1 >= 10'd7 && hc_s1 <= 10'd72);
    mm_x_c           = hc_s1 - 10'd8;  // 0..63 inside minimap
    mm_y_c           = vc_s1 - 10'd24; // 0..95 inside minimap
    mm_xw_c          = VIEW_FLIP ? (6'd63 - mm_x_c) : mm_x_c;
    mm_yw_c          = VIEW_FLIP ? (7'd95 - mm_y_c) : mm_y_c;
    bush_col_c       = in_mm_box_c ? mm_xw_c : w_xw_s1[9:4];
    bush_row_c       = in_mm_box_c ? mm_yw_c : w_yw_s1[10:4];
    disp_same_bush_c = state.heroes[VIEWER_IDX].alive &&
                       (state.heroes[VIEWER_IDX].bush_id != 3'd0) &&
                       (mm_tile_s1 == T_BUSH) &&
                       (calc_bush_id(T_BUSH, bush_col_c, bush_row_c) == state.heroes[VIEWER_IDX].bush_id);
    w_same_bush_c    = disp_same_bush_c;
    w_self_circ_c    = state.heroes[VIEWER_IDX].alive && !state.heroes[VIEWER_IDX].blinded &&
                       self_in_r2_c && (self_r2_c <= 17'd20736) && ((mm_tile_s1 != T_BUSH) || w_same_bush_c);
    world_in_vis_c   = (state.phase != PHASE_PLAY) || (mm_fb_s1[3] && ((mm_tile_s1 != T_BUSH) || w_same_bush_c)) || w_self_circ_c;

    // ------------------------------------------------------------------------
    // D. Floating Small Red Damage Numbers (-NNN) (two-phase: minimal loop + 1 post-decode)
    // ------------------------------------------------------------------------
    for (int k = 0; k < MAX_DMG_POPUPS; k++) begin
      if (!pop_win_hit_c && state.dmg_popups[k].active && world_in_vis_c) begin
        pop_dx_c = wx_m10_c - to_vx(state.dmg_popups[k].x);
        pop_dy_c = wy_p18_c + {8'd0, state.dmg_popups[k].age, 1'b0} - to_vy(state.dmg_popups[k].y);
        if (pop_dx_c[11:5] == 7'd0 &&
            pop_dx_c[4:0] < ((state.dmg_popups[k].dmg == 12'd4095) ? 5'd28 : 5'd20) &&
            pop_dy_c[11:3] == 9'd0 && pop_dy_c[2:0] < 3'd5) begin
          pop_win_hit_c = 1'b1;
          pop_win_idx_c = k[1:0];
          pop_win_rx_c  = pop_dx_c[4:0];
          pop_win_ry_c  = pop_dy_c[2:0];
        end
      end
    end
    if (pop_win_hit_c) begin
      pop_god_c  = (state.dmg_popups[pop_win_idx_c].dmg == 12'd4095);
      pop_ci_c   = pop_win_rx_c[4:2];
      pop_bcd_c  = pop_bcd_r[pop_win_idx_c];
      pop_has3_c = (pop_bcd_c[15:12] != 4'd0);
      pop_has2_c = pop_has3_c || (pop_bcd_c[11:8] != 4'd0);
      pop_has1_c = pop_has2_c || (pop_bcd_c[7:4]  != 4'd0);

      if (pop_god_c) begin
        pop_ch_c = (pop_ci_c == 3'd0) ? CH_MINUS : 5'd9; // "-999999"
      end else begin
        case (pop_ci_c)
          3'd0:    pop_ch_c = CH_MINUS;
          3'd1:    pop_ch_c = pop_has3_c ? {1'b0, pop_bcd_c[15:12]} : CH_SPACE;
          3'd2:    pop_ch_c = pop_has2_c ? {1'b0, pop_bcd_c[11:8]}  : CH_SPACE;
          3'd3:    pop_ch_c = pop_has1_c ? {1'b0, pop_bcd_c[7:4]}   : CH_SPACE;
          default: pop_ch_c = {1'b0, pop_bcd_c[3:0]};
        endcase
      end

      if (pop_win_rx_c[1:0] < 2'd3 && pop_ch_c != CH_SPACE) begin
        g_req_c    = 1'b1;
        g_is_pop_c = 1'b1;
        g_ch_c     = pop_ch_c;
        g_row_c    = pop_win_ry_c;
        g_col_c    = pop_win_rx_c[1:0];
        g_fg_c     = pop_god_c ? 12'hFA1 : 12'hF22;
      end
    end

    // ------------------------------------------------------------------------
    // E. Blind Mask & Animated Pulsing Crosshair Cursor (#5)
    // ------------------------------------------------------------------------
    if (state.heroes[VIEWER_IDX].blinded) begin
      if (!self_in_r2_c || self_r2_c > (17'd3844 + blind_bp_c))      blind_lvl_c = 2'd3; // r > 62 px: pitch black
      else if (self_r2_c > (17'd3136 + blind_bp_c))                  blind_lvl_c = 2'd2; // 56..62 px: 25% + HALT rim
      else if (self_r2_c > 17'd1936)                                 blind_lvl_c = 2'd1; // 44..56 px: 50% twilight
      else                                                           blind_lvl_c = 2'd0; // <= 44 px: clear
    end

    cur_dx_c  = (hc_s1 >= cursor_x) ? (hc_s1 - cursor_x) : (cursor_x - hc_s1);
    cur_dy_c  = (vc_s1 >= {1'b0, cursor_y}) ? (vc_s1 - {1'b0, cursor_y}) : ({1'b0, cursor_y} - vc_s1);
    cur_gap_c = 3'd3 + {1'b0, state.frame_seq[4:3]}; // smoothly pulses 3..6 px!
    cursor_c  = ((cur_dx_c == 10'd0 && cur_dy_c <= 10'd1) || (cur_dy_c == 10'd0 && cur_dx_c <= 10'd1) ||
                 (cur_dx_c == 10'd0 && cur_dy_c >= {7'd0, cur_gap_c} && cur_dy_c <= {7'd0, cur_gap_c} + 10'd3) ||
                 (cur_dy_c == 10'd0 && cur_dx_c >= {7'd0, cur_gap_c} && cur_dx_c <= {7'd0, cur_gap_c} + 10'd3));

    // ------------------------------------------------------------------------
    // F. Top Bar + Top-Center Attacked Target Info HUD (#6) + Bottom HUD (#9)
    // ------------------------------------------------------------------------
    hud_hit_c = 1'b0;
    hud_rgb_c = 12'h112;

    if (vc_s1 < 10'd20) begin
      hud_hit_c = 1'b1;
      hud_rgb_c = 12'h112;
      if (hc_s1 >= 10'd16 && hc_s1 < 10'd144 && vc_s1 >= 10'd5 && vc_s1 < 10'd15) begin
        bq_c      = (hc_s1 - 10'd16) >> 3;
        hud_rgb_c = (bq_c <= n_hp_q4_r[0] && state.nexus_hp[0] > 12'd0) ? 12'h28F : 12'h223;
      end else if (vc_s1 >= 10'd5 && vc_s1 < 10'd15 && hc_s1 >= 10'd152 && hc_s1 < 10'd162)
        hud_rgb_c = state.towers[0].alive ? 12'h4BF : 12'h333;
      else if (vc_s1 >= 10'd5 && vc_s1 < 10'd15 && hc_s1 >= 10'd168 && hc_s1 < 10'd178)
        hud_rgb_c = state.towers[1].alive ? 12'h4BF : 12'h333;
      else if (hc_s1 >= 10'd256 && hc_s1 < 10'd384 && vc_s1 >= 10'd5 && vc_s1 < 10'd15) begin
        bq_c      = (hc_s1 - 10'd256) >> 3;
        hud_rgb_c = (state.boss.alive && bq_c <= state.boss.hp_ratio_q4) ? 12'hA3F : 12'h213;
      end else if (vc_s1 >= 10'd5 && vc_s1 < 10'd15 && hc_s1 >= 10'd462 && hc_s1 < 10'd472)
        hud_rgb_c = state.towers[2].alive ? 12'hF64 : 12'h333;
      else if (vc_s1 >= 10'd5 && vc_s1 < 10'd15 && hc_s1 >= 10'd478 && hc_s1 < 10'd488)
        hud_rgb_c = state.towers[3].alive ? 12'hF64 : 12'h333;
      else if (hc_s1 >= 10'd496 && hc_s1 < 10'd624 && vc_s1 >= 10'd5 && vc_s1 < 10'd15) begin
        bq_c      = (hc_s1 - 10'd496) >> 3;
        hud_rgb_c = (bq_c <= n_hp_q4_r[1] && state.nexus_hp[1] > 12'd0) ? 12'hE33 : 12'h311;
      end
    end else if (thud_c.kind != TGT_NONE &&
                 vc_s1 >= 10'd20 && vc_s1 < 10'd38 && hc_s1 >= 10'd182 && hc_s1 < 10'd458) begin
      // Top-Center Attacked Target Info Panel: [Color Tag] [NAME] [128px HP BAR] [HP/MAX] (#6)
      tx_rel_c  = hc_s1 - 10'd182; // 0..275
      ty_rel_c  = vc_s1 - 10'd20;  // 0..17
      hud_hit_c = 1'b1;

      if (ty_rel_c == 5'd0 || ty_rel_c == 5'd17 || tx_rel_c == 9'd0 || tx_rel_c == 9'd275) begin
        hud_rgb_c = 12'h678; // Clean panel border
      end else begin
        hud_rgb_c = 12'h112;

        // 1. Target Type Color Icon (x = 4..11, y = 4..13)
        if (tx_rel_c >= 9'd4 && tx_rel_c <= 9'd11 && ty_rel_c >= 5'd4 && ty_rel_c <= 5'd13) begin
          case (thud_c.kind)
            TGT_HERO_1P:  hud_rgb_c = 12'h29F;
            TGT_HERO_2P:  hud_rgb_c = 12'hF33;
            TGT_TOWER:    hud_rgb_c = 12'hFA2;
            TGT_NEXUS:    hud_rgb_c = 12'hF27;
            TGT_BOSS:     hud_rgb_c = 12'hB3F;
            TGT_VANGUARD: hud_rgb_c = 12'hF72;
            default:      hud_rgb_c = 12'hDDD;
          endcase
        end
        // 2. 4-Character Target Label (x = 15..46, y = 4..13, 2x crisp font)
        else if (tx_rel_c >= 9'd15 && tx_rel_c < 9'd47 && ty_rel_c >= 5'd4 && ty_rel_c < 5'd14) begin
          t_char_slot_c = (tx_rel_c - 9'd15) >> 3;
          t_col_c       = ((tx_rel_c - 9'd15) & 9'd7) >> 1;
          t_row_c       = (ty_rel_c - 5'd4) >> 1;
          t_ch_c        = CH_SPACE;
          case (thud_c.kind)
            TGT_HERO_1P:  t_ch_c = (t_char_slot_c == 0) ? CH_W : (t_char_slot_c == 1) ? CH_A : (t_char_slot_c == 2) ? CH_N : CH_G;
            TGT_HERO_2P:  t_ch_c = (t_char_slot_c == 0) ? CH_Y : (t_char_slot_c == 1) ? CH_A : (t_char_slot_c == 2) ? CH_N : CH_G;
            TGT_TOWER:    t_ch_c = (t_char_slot_c == 0) ? CH_T : (t_char_slot_c == 1) ? CH_O : (t_char_slot_c == 2) ? CH_W : CH_R;
            TGT_NEXUS:    t_ch_c = (t_char_slot_c == 0) ? CH_N : (t_char_slot_c == 1) ? CH_E : (t_char_slot_c == 2) ? CH_X : CH_S;
            TGT_BOSS:     t_ch_c = (t_char_slot_c == 0) ? CH_B : (t_char_slot_c == 1) ? CH_O : (t_char_slot_c == 2) ? CH_S : CH_S;
            TGT_VANGUARD: t_ch_c = (t_char_slot_c == 0) ? CH_V : (t_char_slot_c == 1) ? CH_A : (t_char_slot_c == 2) ? CH_N : CH_G;
            default:      t_ch_c = (t_char_slot_c == 0) ? CH_M : (t_char_slot_c == 1) ? CH_I : (t_char_slot_c == 2) ? CH_N : CH_SPACE;
          endcase
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'hFF6;
          end
        end
        // 3. Target Live HP Bar (x = 50..177 -> exact 128 px = 16 steps * 8 px, y = 4..13)
        else if (tx_rel_c >= 9'd50 && tx_rel_c < 9'd178 && ty_rel_c >= 5'd4 && ty_rel_c < 5'd14) begin
          t_bar_q_c = (tx_rel_c - 9'd50) >> 3; // exact 0..15!
          hud_rgb_c = thud_god_c ? 12'hFD2 :
                      ((thud_c.hp > 14'd0 && t_bar_q_c <= thud_c.hp_q4) ?
                      ((thud_c.kind == TGT_BOSS) ? 12'hB3F : 12'hF33) : 12'h311);
        end
        // 4. Exact "ACTUAL/MAX" Digits (or "GOD  999999") right next to HP bar (x = 183..270 -> 11 chars * 8 px)
        else if (tx_rel_c >= 9'd183 && tx_rel_c < 9'd271 && ty_rel_c >= 5'd4 && ty_rel_c < 5'd14) begin
          t_char_slot_c = (tx_rel_c - 9'd183) >> 3; // 0..10
          t_col_c       = ((tx_rel_c - 9'd183) & 9'd7) >> 1;
          t_row_c       = (ty_rel_c - 5'd4) >> 1;
          t_ch_c        = CH_SPACE;
          if (thud_god_c) begin
            case (t_char_slot_c)
              4'd0:    t_ch_c = CH_G;
              4'd1:    t_ch_c = CH_O;
              4'd2:    t_ch_c = CH_D;
              4'd3,
              4'd4:    t_ch_c = CH_SPACE;
              default: t_ch_c = 5'd9; // "999999"
            endcase
          end else begin
            case (t_char_slot_c)
              4'd0:  t_ch_c = t_hp_has4_c ? {1'b0, thud_hp_bcd_r[19:16]} : CH_SPACE;
              4'd1:  t_ch_c = t_hp_has3_c ? {1'b0, thud_hp_bcd_r[15:12]} : CH_SPACE;
              4'd2:  t_ch_c = t_hp_has2_c ? {1'b0, thud_hp_bcd_r[11:8]}  : CH_SPACE;
              4'd3:  t_ch_c = t_hp_has1_c ? {1'b0, thud_hp_bcd_r[7:4]}   : CH_SPACE;
              4'd4:  t_ch_c = {1'b0, thud_hp_bcd_r[3:0]};
              4'd5:  t_ch_c = CH_SLASH;
              4'd6:  t_ch_c = t_mx_has4_c ? {1'b0, thud_max_bcd_r[19:16]} : CH_SPACE;
              4'd7:  t_ch_c = t_mx_has3_c ? {1'b0, thud_max_bcd_r[15:12]} : CH_SPACE;
              4'd8:  t_ch_c = t_mx_has2_c ? {1'b0, thud_max_bcd_r[11:8]}  : CH_SPACE;
              4'd9:  t_ch_c = t_mx_has1_c ? {1'b0, thud_max_bcd_r[7:4]}   : CH_SPACE;
              4'd10: t_ch_c = {1'b0, thud_max_bcd_r[3:0]};
              default: t_ch_c = CH_SPACE;
            endcase
          end
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c;
            g_fg_c  = thud_god_c ? 12'hFD2 : 12'hFFF;
          end
        end
      end
    end else if (vc_s1 >= 10'd23 && vc_s1 <= 10'd120 && hc_s1 >= 10'd7 && hc_s1 <= 10'd72) begin
      // Top-Left Vision-Aware Minimap Display (reads pre-composed VBlank BRAM + Port B terrain!)
      hud_hit_c = 1'b1;
      if (hc_s1 == 10'd7 || hc_s1 == 10'd72 || vc_s1 == 10'd23 || vc_s1 == 10'd120) begin
        hud_rgb_c = state.heroes[VIEWER_IDX].blinded ? 12'h922 : 12'h789;
      end else if (state.heroes[VIEWER_IDX].blinded) begin
        mm_x_c    = hc_s1 - 10'd8;
        mm_y_c    = vc_s1 - 10'd24;
        hud_rgb_c = ((((mm_x_c ^ mm_y_c) + state.frame_seq[5:0]) & 6'h07) == 6'd0) ? 12'h511 : 12'h101;
      end else begin
        mm_same_bush_c = disp_same_bush_c;
        mm_vis_c       = mm_fb_s1[3] && ((mm_tile_s1 != T_BUSH) || mm_same_bush_c);

        // Priority: Camera Viewport Box (1px white) > Allied/Enemy Hero > Both Teams Alive Towers/Nexus > Boss/Minions > Real Terrain
        if (((mm_x_c == cam_x[9:4] || mm_x_c == cam_x[9:4] + 6'd39) &&
             (mm_y_c >= cam_y[10:4] && mm_y_c <= cam_y[10:4] + 7'd29)) ||
            ((mm_y_c == cam_y[10:4] || mm_y_c == cam_y[10:4] + 7'd29) &&
             (mm_x_c >= cam_x[9:4] && mm_x_c <= cam_x[9:4] + 6'd39))) begin
          hud_rgb_c = 12'hEEE; // Crisp 1-px white camera viewport rectangle
        end else if (mm_fb_s1[2:0] == 3'd1) begin
          hud_rgb_c = 12'h3F4; // Allied Hero (bright green)
        end else if (mm_fb_s1[2:0] == 3'd2) begin
          hud_rgb_c = 12'hF22; // Enemy Hero (revealed & inside vision)
        end else if (mm_fb_s1[2:0] == 3'd3) begin
          hud_rgb_c = 12'h3AF; // Allied Tower / Nexus (always visible)
        end else if (mm_fb_s1[2:0] == 3'd4) begin
          hud_rgb_c = 12'hF43; // Enemy Tower / Nexus (always visible)
        end else if (mm_fb_s1[2:0] == 3'd5) begin
          hud_rgb_c = 12'h4EF; // Allied Minion / Vanguard
        end else if (mm_fb_s1[2:0] == 3'd6 && mm_vis_c) begin
          hud_rgb_c = 12'hF63; // Enemy Minion / Vanguard (vision-gated + bush-fogged!)
        end else if (mm_fb_s1[2:0] == 3'd7 && mm_vis_c) begin
          hud_rgb_c = 12'hC3F; // Boss dyy (vision-gated!)
        end else begin
          unique case (mm_tile_s1)
            T_LANE_L, T_LANE_R, T_MID: hud_rgb_c = mm_vis_c ? 12'h986 : 12'h333;
            T_LANE_CURB:               hud_rgb_c = mm_vis_c ? 12'h776 : 12'h223;
            T_BASE:                    hud_rgb_c = mm_vis_c ? 12'h789 : 12'h234;
            T_BASE_INLAY:              hud_rgb_c = mm_vis_c ? 12'h996 : 12'h332;
            T_SPRING, T_SPRING_RIM:    hud_rgb_c = mm_vis_c ? 12'h49C : 12'h246;
            T_BUSH:                    hud_rgb_c = mm_vis_c ? 12'h3B4 : 12'h142;
            T_BOSS_PIT:                hud_rgb_c = mm_vis_c ? 12'h648 : 12'h213;
            T_STONE, T_STONE_WALL:     hud_rgb_c = mm_vis_c ? 12'h456 : 12'h223;
            default:                   hud_rgb_c = mm_vis_c ? 12'h233 : 12'h112;
          endcase
        end
      end
    end else if (state.phase != PHASE_WAIT &&
                 hc_s1 >= 10'd580 && hc_s1 <= 10'd633 && vc_s1 >= 10'd22 && vc_s1 <= 10'd37) begin
      // Top-Right Match Elapsed Timer Pill (seconds + 'S', e.g. "  125S")
      tm_x_c    = hc_s1 - 10'd580; // 0..53
      tm_y_c    = vc_s1 - 10'd22;  // 0..15
      hud_hit_c = 1'b1;
      if (tm_x_c == 6'd0 || tm_x_c == 6'd53 || tm_y_c == 5'd0 || tm_y_c == 5'd15) begin
        hud_rgb_c = 12'h678;
      end else begin
        hud_rgb_c = 12'h112;
        if (tm_x_c >= 6'd7 && tm_x_c < 6'd47 && tm_y_c >= 5'd3 && tm_y_c < 5'd13) begin
          t_char_slot_c = {1'b0, (tm_x_c - 6'd7) >> 3}; // 0..4
          t_col_c       = ((tm_x_c - 6'd7) & 6'd7) >> 1;
          t_row_c       = (tm_y_c - 5'd3) >> 1;
          case (t_char_slot_c)
            4'd0:    t_ch_c = tm_has3_c ? {1'b0, gsec_bcd_r[15:12]} : CH_SPACE;
            4'd1:    t_ch_c = tm_has2_c ? {1'b0, gsec_bcd_r[11:8]}  : CH_SPACE;
            4'd2:    t_ch_c = tm_has1_c ? {1'b0, gsec_bcd_r[7:4]}   : CH_SPACE;
            4'd3:    t_ch_c = {1'b0, gsec_bcd_r[3:0]};
            default: t_ch_c = CH_S;
          endcase
          if (t_col_c < 2'd3 && t_ch_c != CH_SPACE) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c;
            g_fg_c  = (t_char_slot_c == 4'd4) ? 12'hFC6 : 12'hFF8;
          end
        end
      end
    end else if (vc_s1 >= 10'd448) begin
      hud_hit_c = 1'b1;
      hud_rgb_c = 12'h112;
      if (vc_s1 == 10'd448 || vc_s1 == 10'd449) begin
        if (state.heroes[VIEWER_IDX].god_mode)     hud_rgb_c = 12'hFD2;
        else if (state.heroes[VIEWER_IDX].stunned) hud_rgb_c = 12'hFE2;
        else if (state.heroes[VIEWER_IDX].fragile) hud_rgb_c = 12'hE3C;
        else if (state.heroes[VIEWER_IDX].slowed)  hud_rgb_c = 12'h3DF;
        else                                       hud_rgb_c = 12'h334;
      end else if (hc_s1 >= 10'd16 && hc_s1 < 10'd272 && vc_s1 >= 10'd454 && vc_s1 < 10'd466) begin
        if (state.heroes[VIEWER_IDX].god_mode) begin
          hud_rgb_c = (vc_s1 == 10'd454 || vc_s1 == 10'd465) ? 12'hFA1 : 12'hFD2;
          if (hc_s1 >= 10'd104 && hc_s1 < 10'd184 && vc_s1 >= 10'd455 && vc_s1 < 10'd465) begin
            t_char_slot_c = (hc_s1 - 10'd104) >> 3; // 0..9: "GOD 999999"
            t_col_c       = ((hc_s1 - 10'd104) & 10'd7) >> 1;
            t_row_c       = (vc_s1 - 10'd455) >> 1;
            case (t_char_slot_c)
              4'd0:    t_ch_c = CH_G;
              4'd1:    t_ch_c = CH_O;
              4'd2:    t_ch_c = CH_D;
              4'd3:    t_ch_c = CH_SPACE;
              default: t_ch_c = 5'd9;
            endcase
            if (t_col_c < 2'd3 && t_ch_c != CH_SPACE) begin
              g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
              g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'h112;
            end
          end
        end else begin
          bar_q_c = (hc_s1 - 10'd16) >> 4;
          if (state.heroes[VIEWER_IDX].shield > 12'd0 && bar_q_c >= 4'd14)
            hud_rgb_c = 12'hEEF;
          else
            hud_rgb_c = (bar_q_c <= h_hp_q4_r[VIEWER_IDX] && state.heroes[VIEWER_IDX].hp > 14'd0) ? 12'h2D4 : 12'h311;
        end
      end else if (hc_s1 >= 10'd16 && hc_s1 < 10'd272 && vc_s1 >= 10'd469 && vc_s1 < 10'd475) begin
        bar_q_c   = (hc_s1 - 10'd16) >> 4;
        hud_rgb_c = (bar_q_c <= state.heroes[VIEWER_IDX].exp_ratio_q4) ? 12'h4AF : 12'h223;
      end else if (vc_s1 >= 10'd451 && vc_s1 <= 10'd478 &&
                   ((hc_s1 >= 10'd278 && hc_s1 <= 10'd315) ||
                    (hc_s1 >= 10'd319 && hc_s1 <= 10'd356) ||
                    (hc_s1 >= 10'd360 && hc_s1 <= 10'd397))) begin
        // 3 Framed Skill Cards (38x28 px): Keybind + 16x12 Pixel Icon + Skill/Status Tag
        if (hc_s1 <= 10'd315) begin
          sk_slot_c = 2'd0;
          sk_x_c    = hc_s1 - 10'd278;
        end else if (hc_s1 <= 10'd356) begin
          sk_slot_c = 2'd1;
          sk_x_c    = hc_s1 - 10'd319;
        end else begin
          sk_slot_c = 2'd2;
          sk_x_c    = hc_s1 - 10'd360;
        end
        sk_y_c       = vc_s1 - 10'd451;
        sk_locked_c  = (sk_slot_c == 2'd1 && state.heroes[VIEWER_IDX].level < 4'd4);
        sk_rdy_c     = state.heroes[VIEWER_IDX].skill_ready_mask[sk_slot_c];
        sk_no_ammo_c = !state.heroes[VIEWER_IDX].god_mode &&
                       (state.heroes[VIEWER_IDX].reloading || state.heroes[VIEWER_IDX].ammo == 3'd0) &&
                       ((sk_slot_c == 2'd0) || (VIEWER_IDX == 1'b0 && sk_slot_c == 2'd1));
        sk_usable_c  = sk_rdy_c && !sk_locked_c && !sk_no_ammo_c;
        sk_accent_c  = (sk_slot_c == 2'd0) ? 12'h2F6 : (sk_slot_c == 2'd1) ? 12'h2DF : 12'hFD2;
        sk_border_c  = sk_usable_c ? sk_accent_c : (sk_locked_c ? 12'h932 : (sk_no_ammo_c ? 12'hA62 : 12'h445));
        sk_icon_c    = sk_usable_c ? sk_accent_c : (sk_locked_c ? 12'hC54 : 12'h556);

        if (sk_x_c == 6'd0 || sk_x_c == 6'd37 || sk_y_c == 5'd0 || sk_y_c == 5'd27) begin
          hud_rgb_c = sk_border_c;
        end else begin
          hud_rgb_c = sk_usable_c ? 12'h122 : 12'h112;
          sk_cd_sec_c = (sk_slot_c == 2'd0) ? {2'd0, state.heroes[VIEWER_IDX].lmb_cd_sec} :
                        (sk_slot_c == 2'd1) ? {2'd0, state.heroes[VIEWER_IDX].rmb_cd_sec} :
                                              state.heroes[VIEWER_IDX].mmb_cd_sec;
          sk_cd_disp_c = (sk_cd_sec_c == 6'd0) ? 6'd1 : sk_cd_sec_c;
          if      (sk_cd_disp_c >= 6'd50) begin sk_cd_tens_c = 3'd5; sk_cd_ones_c = sk_cd_disp_c - 6'd50; end
          else if (sk_cd_disp_c >= 6'd40) begin sk_cd_tens_c = 3'd4; sk_cd_ones_c = sk_cd_disp_c - 6'd40; end
          else if (sk_cd_disp_c >= 6'd30) begin sk_cd_tens_c = 3'd3; sk_cd_ones_c = sk_cd_disp_c - 6'd30; end
          else if (sk_cd_disp_c >= 6'd20) begin sk_cd_tens_c = 3'd2; sk_cd_ones_c = sk_cd_disp_c - 6'd20; end
          else if (sk_cd_disp_c >= 6'd10) begin sk_cd_tens_c = 3'd1; sk_cd_ones_c = sk_cd_disp_c - 6'd10; end
          else                            begin sk_cd_tens_c = 3'd0; sk_cd_ones_c = sk_cd_disp_c[3:0];  end
          // Shared text X offset across top ("LMB"/"RMB"/"PMOD") & bottom ("CD   NNS"/3-char/4-char) rows
          if (sk_y_c <= 5'd6)
            sk_tx_x0_c = (sk_slot_c == 2'd2) ? 6'd11 : 6'd13;
          else if (!sk_rdy_c && !sk_locked_c)
            sk_tx_x0_c = (sk_x_c >= 6'd24) ? 6'd24 : 6'd3;
          else if (sk_locked_c || sk_no_ammo_c || (VIEWER_IDX == 1'b0))
            sk_tx_x0_c = 6'd13;
          else
            sk_tx_x0_c = 6'd11;
          sk_tx_off_c = sk_x_c - sk_tx_x0_c;
          sk_ci_c     = sk_tx_off_c[4:2];
          sk_cx_c     = sk_tx_off_c[1:0];

          // Top row: Keybind label ("LMB" / "RMB" / "PMOD")
          if (sk_y_c >= 5'd2 && sk_y_c <= 5'd6) begin
            if (sk_slot_c == 2'd2 && sk_x_c >= 6'd11 && sk_x_c < 6'd27) begin
              case (sk_ci_c)
                3'd0:    sk_ch_c = CH_P;
                3'd1:    sk_ch_c = CH_M;
                3'd2:    sk_ch_c = CH_O;
                default: sk_ch_c = CH_D;
              endcase
              if (sk_cx_c < 2'd3) begin
                g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
                g_ch_c  = sk_ch_c; g_row_c = sk_y_c - 5'd2; g_col_c = sk_cx_c;
                g_fg_c  = sk_usable_c ? 12'hFFF : 12'h889;
              end
            end else if (sk_slot_c != 2'd2 && sk_x_c >= 6'd13 && sk_x_c < 6'd25) begin
              case (sk_ci_c)
                3'd0:    sk_ch_c = (sk_slot_c == 2'd0) ? CH_L : CH_R;
                3'd1:    sk_ch_c = CH_M;
                default: sk_ch_c = CH_B;
              endcase
              if (sk_cx_c < 2'd3) begin
                g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
                g_ch_c  = sk_ch_c; g_row_c = sk_y_c - 5'd2; g_col_c = sk_cx_c;
                g_fg_c  = sk_usable_c ? 12'hFFF : 12'h889;
              end
            end
          end
          // Center: 16x12 pixel-art skill icon (8x6 upscaled 2x)
          else if (sk_y_c >= 5'd8 && sk_y_c <= 5'd19 && sk_x_c >= 6'd11 && sk_x_c <= 6'd26) begin
            if (skill_icon_px(VIEWER_IDX, sk_slot_c, sk_locked_c, sk_x_c - 6'd11, sk_y_c - 5'd8))
              hud_rgb_c = sk_icon_c;
          end
          // Bottom row: Status / Skill Name ("LV4" / "CD" / "REL" / "RAM" / "AOE" / "EMP" / "SNIP" / "SLOW" / "WARP")
          else if (sk_y_c >= 5'd21 && sk_y_c <= 5'd25) begin
            if (!sk_rdy_c && !sk_locked_c) begin
              if (sk_x_c >= 6'd3 && sk_x_c < 6'd11 && sk_cx_c < 2'd3) begin
                g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
                g_ch_c  = (sk_ci_c == 3'd0) ? CH_C : CH_D;
                g_row_c = sk_y_c - 5'd21; g_col_c = sk_cx_c; g_fg_c = 12'hF55;
              end else if (sk_x_c >= 6'd24 && sk_x_c < 6'd36 && sk_cx_c < 2'd3) begin
                sk_ch_c = (sk_ci_c == 3'd0) ? ((sk_cd_tens_c > 3'd0) ? {2'd0, sk_cd_tens_c} : CH_SPACE) :
                          (sk_ci_c == 3'd1) ? {1'b0, sk_cd_ones_c} : CH_S;
                if (sk_ch_c != CH_SPACE) begin
                  g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
                  g_ch_c  = sk_ch_c; g_row_c = sk_y_c - 5'd21; g_col_c = sk_cx_c;
                  g_fg_c  = (sk_ci_c == 3'd2) ? 12'hFC6 : 12'hFF4;
                end
              end
            end else if (sk_locked_c || sk_no_ammo_c || (VIEWER_IDX == 1'b0)) begin
              if (sk_x_c >= 6'd13 && sk_x_c < 6'd25) begin
                if (sk_locked_c) begin
                  case (sk_ci_c)
                    3'd0:    sk_ch_c = CH_L;
                    3'd1:    sk_ch_c = CH_V;
                    default: sk_ch_c = 5'd4;
                  endcase
                end else if (sk_no_ammo_c) begin
                  case (sk_ci_c)
                    3'd0:    sk_ch_c = CH_R;
                    3'd1:    sk_ch_c = CH_E;
                    default: sk_ch_c = CH_L;
                  endcase
                end else begin
                  case (sk_slot_c)
                    2'd0:    sk_ch_c = (sk_ci_c == 3'd0) ? CH_R : (sk_ci_c == 3'd1) ? CH_A : CH_M;
                    2'd1:    sk_ch_c = (sk_ci_c == 3'd0) ? CH_A : (sk_ci_c == 3'd1) ? CH_O : CH_E;
                    default: sk_ch_c = (sk_ci_c == 3'd0) ? CH_E : (sk_ci_c == 3'd1) ? CH_M : CH_P;
                  endcase
                end
                if (sk_cx_c < 2'd3) begin
                  g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
                  g_ch_c  = sk_ch_c; g_row_c = sk_y_c - 5'd21; g_col_c = sk_cx_c;
                  g_fg_c  = sk_locked_c ? 12'hF64 : (sk_no_ammo_c ? 12'hFA2 : 12'hFF8);
                end
              end
            end else if (sk_x_c >= 6'd11 && sk_x_c < 6'd27) begin
              case (sk_slot_c)
                2'd0:    sk_ch_c = (sk_ci_c == 3'd0) ? CH_S : (sk_ci_c == 3'd1) ? CH_N : (sk_ci_c == 3'd2) ? CH_I : CH_P;
                2'd1:    sk_ch_c = (sk_ci_c == 3'd0) ? CH_S : (sk_ci_c == 3'd1) ? CH_L : (sk_ci_c == 3'd2) ? CH_O : CH_W;
                default: sk_ch_c = (sk_ci_c == 3'd0) ? CH_W : (sk_ci_c == 3'd1) ? CH_A : (sk_ci_c == 3'd2) ? CH_R : CH_P;
              endcase
              if (sk_cx_c < 2'd3) begin
                g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
                g_ch_c  = sk_ch_c; g_row_c = sk_y_c - 5'd21; g_col_c = sk_cx_c; g_fg_c = 12'hFF8;
              end
            end
          end
        end
      end else if (hc_s1 >= 10'd404 && hc_s1 < 10'd452 && vc_s1 >= 10'd451 && vc_s1 <= 10'd478) begin
        // Ammo / Charge Gauge with explicit "AMMO" / "RELOAD" / "GOD" label (single shared subtractor!)
        if (vc_s1 >= 10'd452 && vc_s1 <= 10'd456) begin
          am_x_c      = hc_s1 - 10'd404;
          am_tx_x0_c  = state.heroes[VIEWER_IDX].god_mode ? 6'd18 :
                        (state.heroes[VIEWER_IDX].reloading || state.heroes[VIEWER_IDX].ammo == 3'd0) ? 6'd12 : 6'd16;
          am_tx_off_c = am_x_c - am_tx_x0_c;
          am_ci_c     = am_tx_off_c[4:2];
          am_cx_c     = am_tx_off_c[1:0];
          if (state.heroes[VIEWER_IDX].god_mode) begin
            if (am_x_c >= 6'd18 && am_x_c < 6'd30 && am_cx_c < 2'd3) begin
              am_ch_c = (am_ci_c == 3'd0) ? CH_G : (am_ci_c == 3'd1) ? CH_O : CH_D;
              g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
              g_ch_c  = am_ch_c; g_row_c = vc_s1 - 10'd452; g_col_c = am_cx_c; g_fg_c = 12'hFD2;
            end
          end else if (state.heroes[VIEWER_IDX].reloading || state.heroes[VIEWER_IDX].ammo == 3'd0) begin
            if (am_x_c >= 6'd12 && am_x_c < 6'd36 && am_cx_c < 2'd3) begin
              case (am_ci_c)
                3'd0:    am_ch_c = CH_R;
                3'd1:    am_ch_c = CH_E;
                3'd2:    am_ch_c = CH_L;
                3'd3:    am_ch_c = CH_O;
                3'd4:    am_ch_c = CH_A;
                default: am_ch_c = CH_D;
              endcase
              g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
              g_ch_c  = am_ch_c; g_row_c = vc_s1 - 10'd452; g_col_c = am_cx_c;
              g_fg_c  = state.frame_seq[4] ? 12'hF42 : 12'hFA2;
            end
          end else if (am_x_c >= 6'd16 && am_x_c < 6'd32 && am_cx_c < 2'd3) begin
            am_ch_c = (am_ci_c == 3'd0) ? CH_A : (am_ci_c == 3'd1 || am_ci_c == 3'd2) ? CH_M : CH_O;
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = am_ch_c; g_row_c = vc_s1 - 10'd452; g_col_c = am_cx_c; g_fg_c = 12'hCCD;
          end
        end else if (vc_s1 >= 10'd460 && vc_s1 <= 10'd474) begin
          rel_x_c = hc_s1 - 10'd404; // 6 pips * 8 px (zero divider!)
          pip_c   = rel_x_c[5:3];
          if (rel_x_c[2:0] < 3'd6)
            hud_rgb_c = (pip_c < state.heroes[VIEWER_IDX].ammo || state.heroes[VIEWER_IDX].god_mode) ? 12'hFD2 : (state.heroes[VIEWER_IDX].reloading ? 12'hF42 : 12'h333);
        end
      end else if (vc_s1 >= 10'd454 && vc_s1 < 10'd474) begin
        if (hc_s1 >= 10'd476 && hc_s1 < 10'd508 && vc_s1 >= 10'd459 && vc_s1 < 10'd469) begin
          // Bottom HUD Hero Level Number ("LV15" -> 4 chars * 8 px = 32 px!)
          lv_val_c      = (state.heroes[VIEWER_IDX].level == 4'd0) ? 4'd1 : state.heroes[VIEWER_IDX].level;
          lv_tens_c     = (lv_val_c >= 4'd10);
          lv_ones_c     = lv_tens_c ? (lv_val_c - 4'd10) : lv_val_c;
          t_char_slot_c = (hc_s1 - 10'd476) >> 3;
          t_col_c       = ((hc_s1 - 10'd476) & 10'd7) >> 1;
          t_row_c       = (vc_s1 - 10'd459) >> 1;
          case (t_char_slot_c)
            4'd0:    t_ch_c = CH_L;
            4'd1:    t_ch_c = CH_V;
            4'd2:    t_ch_c = lv_tens_c ? 5'd1 : CH_SPACE;
            default: t_ch_c = {1'b0, lv_ones_c};
          endcase
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'hFD2;
          end
        end else if (hc_s1 >= 10'd512 && hc_s1 < 10'd632) begin
          rel_l_c = hc_s1 - 10'd512;
          lp_c    = rel_l_c[6:3] + 4'd1;
          if (rel_l_c[2:0] < 3'd6) begin
            if (lp_c <= state.heroes[VIEWER_IDX].level)
              hud_rgb_c = (lp_c == 4'd4 || lp_c == 4'd8 || lp_c == 4'd12 || lp_c == 4'd15) ? 12'hFD2 : 12'h5CF;
            else
              hud_rgb_c = 12'h223;
          end
        end
      end
    end else if (!state.heroes[VIEWER_IDX].alive && state.phase == PHASE_PLAY &&
                 vc_s1 >= 10'd188 && vc_s1 < 10'd280 && hc_s1 >= 10'd220 && hc_s1 < 10'd420) begin
      // LoL-style Centered Death / Respawn Countdown Banner (full color over grayscale world!)
      rs_val_c   = state.heroes[VIEWER_IDX].respawn_sec;
      rs_tens_c  = (rs_val_c >= 5'd20) ? 4'd2 : (rs_val_c >= 5'd10) ? 4'd1 : 4'd0;
      rs_ones_c  = (rs_val_c >= 5'd20) ? (rs_val_c - 5'd20) : (rs_val_c >= 5'd10) ? (rs_val_c - 5'd10) : rs_val_c[3:0];
      rs_bar_w_c = {2'd0, rs_val_c, 3'd0};
      if (rs_bar_w_c > 10'd160) rs_bar_w_c = 10'd160;
      hud_hit_c = 1'b1;
      if (vc_s1 < 10'd191 || vc_s1 >= 10'd277 || hc_s1 < 10'd223 || hc_s1 >= 10'd417) begin
        hud_rgb_c = 12'hE33;
      end else begin
        hud_rgb_c = 12'h101;
        // Row 1: "DEAD" (4x giant font, hc 288..351, vc 198..217)
        if (hc_s1 >= 10'd288 && hc_s1 < 10'd352 && vc_s1 >= 10'd198 && vc_s1 < 10'd218) begin
          t_char_slot_c = (hc_s1 - 10'd288) >> 4;
          t_col_c       = ((hc_s1 - 10'd288) & 10'd15) >> 2;
          t_row_c       = (vc_s1 - 10'd198) >> 2;
          case (t_char_slot_c)
            4'd0:    t_ch_c = CH_D;
            4'd1:    t_ch_c = CH_E;
            4'd2:    t_ch_c = CH_A;
            default: t_ch_c = CH_D;
          endcase
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'hF44;
          end
        end
        // Row 2: Numeric Respawn Seconds "12S" (4x giant font, hc 296..343, vc 222..241)
        else if (hc_s1 >= 10'd296 && hc_s1 < 10'd344 && vc_s1 >= 10'd222 && vc_s1 < 10'd242) begin
          t_char_slot_c = (hc_s1 - 10'd296) >> 4;
          t_col_c       = ((hc_s1 - 10'd296) & 10'd15) >> 2;
          t_row_c       = (vc_s1 - 10'd222) >> 2;
          case (t_char_slot_c)
            4'd0:    t_ch_c = (rs_tens_c != 4'd0) ? {1'b0, rs_tens_c} : CH_SPACE;
            4'd1:    t_ch_c = {1'b0, rs_ones_c};
            default: t_ch_c = CH_S;
          endcase
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'hFF8;
          end
        end
        // Row 3: Depleting progress bar (hc 240..399, vc 248..257)
        else if (hc_s1 >= 10'd240 && hc_s1 < 10'd400 && vc_s1 >= 10'd248 && vc_s1 < 10'd258) begin
          rx_c      = hc_s1 - 10'd240;
          hud_rgb_c = (rx_c < rs_bar_w_c) ? 12'hE33 : 12'h311;
        end
        // Row 4: "DRAG VIEW" hint (2x font, hc 284..355, vc 263..272)
        else if (hc_s1 >= 10'd284 && hc_s1 < 10'd356 && vc_s1 >= 10'd263 && vc_s1 < 10'd273) begin
          t_char_slot_c = (hc_s1 - 10'd284) >> 3;
          t_col_c       = ((hc_s1 - 10'd284) & 10'd7) >> 1;
          t_row_c       = (vc_s1 - 10'd263) >> 1;
          case (t_char_slot_c)
            4'd0:    t_ch_c = CH_D;
            4'd1:    t_ch_c = CH_R;
            4'd2:    t_ch_c = CH_A;
            4'd3:    t_ch_c = CH_G;
            4'd4:    t_ch_c = CH_SPACE;
            4'd5:    t_ch_c = CH_V;
            4'd6:    t_ch_c = CH_I;
            4'd7:    t_ch_c = CH_E;
            default: t_ch_c = CH_W;
          endcase
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'hCCC;
          end
        end
      end
    end else if ((state.phase == PHASE_WIN_1P || state.phase == PHASE_WIN_2P) &&
                 vc_s1 >= 10'd192 && vc_s1 < 10'd288 && hc_s1 >= 10'd160 && hc_s1 < 10'd480) begin
      // End-of-Match Winner Banner: "1P WANG WINS" / "2P YANG WINS" + "VICTORY" / "LOSE"
      hud_hit_c = 1'b1;
      if (vc_s1 < 10'd196 || vc_s1 >= 10'd284 || hc_s1 < 10'd164 || hc_s1 >= 10'd476) begin
        hud_rgb_c = (state.phase == PHASE_WIN_1P) ? 12'h3AF : 12'hF43;
      end else begin
        hud_rgb_c = viewer_won_c ? 12'h132 : 12'h311;

        // Row 1 (4x giant font, 12 chars * 16 px = 192 px, hc 224..415, vc 210..229)
        if (hc_s1 >= 10'd224 && hc_s1 < 10'd416 && vc_s1 >= 10'd210 && vc_s1 < 10'd230) begin
          t_char_slot_c = (hc_s1 - 10'd224) >> 4;          // 0..11
          t_col_c       = ((hc_s1 - 10'd224) & 10'd15) >> 2; // 0..3
          t_row_c       = (vc_s1 - 10'd210) >> 2;          // 0..4
          case (t_char_slot_c)
            4'd0:    t_ch_c = (state.phase == PHASE_WIN_1P) ? 5'd1 : 5'd2;
            4'd1:    t_ch_c = CH_P;
            4'd2:    t_ch_c = CH_SPACE;
            4'd3:    t_ch_c = (state.phase == PHASE_WIN_1P) ? CH_W : CH_Y;
            4'd4:    t_ch_c = CH_A;
            4'd5:    t_ch_c = CH_N;
            4'd6:    t_ch_c = CH_G;
            4'd7:    t_ch_c = CH_SPACE;
            4'd8:    t_ch_c = CH_W;
            4'd9:    t_ch_c = CH_I;
            4'd10:   t_ch_c = CH_N;
            default: t_ch_c = CH_S;
          endcase
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c;
            g_fg_c  = 12'hFD2; // Bright Gold winner name
          end
        end
        // Row 2 (2x subtitle, "VICTORY" or "  LOSE ", 7 chars * 8 px = 56 px, hc 292..347, vc 250..259)
        else if (hc_s1 >= 10'd292 && hc_s1 < 10'd348 && vc_s1 >= 10'd250 && vc_s1 < 10'd260) begin
          t_char_slot_c = (hc_s1 - 10'd292) >> 3;         // 0..6
          t_col_c       = ((hc_s1 - 10'd292) & 10'd7) >> 1; // 0..3
          t_row_c       = (vc_s1 - 10'd250) >> 1;         // 0..4
          if (viewer_won_c) begin
            case (t_char_slot_c)
              4'd0:    t_ch_c = CH_V;
              4'd1:    t_ch_c = CH_I;
              4'd2:    t_ch_c = CH_C;
              4'd3:    t_ch_c = CH_T;
              4'd4:    t_ch_c = CH_O;
              4'd5:    t_ch_c = CH_R;
              default: t_ch_c = CH_Y;
            endcase
          end else begin
            case (t_char_slot_c)
              4'd1:    t_ch_c = CH_L;
              4'd2:    t_ch_c = CH_O;
              4'd3:    t_ch_c = CH_S;
              4'd4:    t_ch_c = CH_E;
              default: t_ch_c = CH_SPACE;
            endcase
          end
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c;
            g_fg_c  = viewer_won_c ? 12'h4F6 : 12'hF66;
          end
        end
      end
    end

    // Single Shared 3x5 Font Evaluator (1 instance total across whole renderer!)
    g_px_c = g_req_c && font_3x5_px(g_ch_c, g_row_c, g_col_c);
    if (g_px_c) begin
      if (g_is_hud_c)      hud_rgb_c   = g_fg_c;
      else if (g_is_pop_c) begin pop_hit_c = 1'b1; pop_rgb_c = g_fg_c; end
      else                 hpbar_rgb_c = g_fg_c;
    end
  end

  // --------------------------------------------------------------------------
  // Stage 1b: Evangelion Comic Stage & Tutorial Card Sprite / Frame Generator
  // (Active solely when intro_ui_s1 == 1; 0 impact on live gameplay rendering!)
  // --------------------------------------------------------------------------
  logic        i_spr_hit_c;
  logic [1:0]  i_spr_mode_c;
  logic [4:0]  i_spr_slot_c;
  logic [2:0]  i_spr_pal_c;
  logic [5:0]  i_spr_px_c, i_spr_py_c;
  logic [8:0]  i_ph_x_c;
  logic [7:0]  i_ph_y_c;
  logic [11:0] i_bg_rgb_c;
  logic        i_hover_r_c, i_hover_l_c;
  logic [7:0]  i_sc_t_c;
  logic [9:0]  i_wx_off_c, i_yx_off_c, i_w_x0_c, i_y_x0_c, i_ldx_c, i_ldy_c, i_ady_c;
  logic [9:0]  i_prog_w_c, i_diag_c;
  logic [1:0]  i_anim_col_c;

  always_comb begin
    i_spr_hit_c  = 1'b0;
    i_spr_mode_c = 2'd0;
    i_spr_slot_c = 5'd0;
    i_spr_pal_c  = 3'd0;
    i_spr_px_c   = 6'd0;
    i_spr_py_c   = 6'd0;
    i_ph_x_c     = 9'd0;
    i_ph_y_c     = 8'd0;
    i_bg_rgb_c   = 12'h000;
    i_wx_off_c   = 10'd0;
    i_yx_off_c   = 10'd0;
    i_w_x0_c     = 10'd76;
    i_y_x0_c     = 10'd436;
    i_ldx_c      = 10'd0;
    i_ldy_c      = 10'd0;
    i_ady_c      = 10'd0;
    i_diag_c     = hc_s1 + vc_s1;
    i_anim_col_c = (intro_tick_s1[4:3] == 2'd0) ? 2'd1 : (intro_tick_s1[4:3] == 2'd2) ? 2'd2 : 2'd0;
    // Exact frame-in-scene (0..239) for slide-in animations
    if (comic_scene_s1 == 2'd0)      i_sc_t_c = intro_tick_s1[7:0];
    else if (comic_scene_s1 == 2'd1) i_sc_t_c = intro_tick_s1 - 12'd240;
    else if (comic_scene_s1 == 2'd2) i_sc_t_c = intro_tick_s1 - 12'd480;
    else                             i_sc_t_c = intro_tick_s1 - 12'd720;

    i_hover_r_c  = (in_comic_s1 ? (cursor_x >= 10'd500) : (cursor_x >= 10'd468)) &&
                   (cursor_x <= 10'd624) && (cursor_y >= 9'd432) && (cursor_y <= 9'd468);
    i_hover_l_c  = (!in_comic_s1 && self_tut_s1 > 3'd0) &&
                   (cursor_x >= 10'd28 && cursor_x <= 10'd148 && cursor_y >= 9'd432 && cursor_y <= 9'd468);

    // 960 -> ~600 px progress bar (13-bit sum prevents 4096 wraparound at t>=820!)
    i_prog_w_c   = ({3'b0, intro_tick_s1[9:0]} + {1'b0, intro_tick_s1[9:0], 2'b0}) >> 3;
    if (i_prog_w_c > 10'd592) i_prog_w_c = 10'd592;

    if (intro_ui_s1) begin
      // Top & bottom Evangelion NERV diagonal amber/black hazard bars
      if (vc_s1 < 10'd8 || vc_s1 >= 10'd472) begin
        i_bg_rgb_c = (((hc_s1 + vc_s1) & 10'd16) != 10'd0) ? 12'hE91 : 12'h111;
      end else if (intro_cover_s1) begin
        // --- INIT Cover Screen (press BTNC to start Comic Cutscene!) ---
        i_bg_rgb_c = (hc_s1 < 10'd318) ? ((((hc_s1 - vc_s1 + {4'd0, intro_tick_s1[5:0]}) & 10'd31) < 10'd4) ? 12'h136 : 12'h012) :
                     (hc_s1 > 10'd322) ? ((((hc_s1 + vc_s1 - {4'd0, intro_tick_s1[5:0]}) & 10'd31) < 10'd4) ? 12'h512 : 12'h201) :
                                         12'hFD4;
        // Title panel backdrop
        if (hc_s1 >= 10'd36 && hc_s1 <= 10'd604 && vc_s1 >= 10'd16 && vc_s1 <= 10'd102) begin
          if (hc_s1 < 10'd39 || hc_s1 > 10'd601 || vc_s1 < 10'd19 || vc_s1 > 10'd99)
            i_bg_rgb_c = 12'hE91;
          else
            i_bg_rgb_c = 12'h102;
        end
        // Cover stage live sprites: 2x Wang vs 2x Yang + 128x128 Critical Nexus
        if (hc_s1 >= 10'd64 && hc_s1 < 10'd192 && vc_s1 >= 10'd156 && vc_s1 < 10'd284) begin
          i_ldx_c = hc_s1 - 10'd64; i_ldy_c = vc_s1 - 10'd156;
          i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd0;
          i_spr_slot_c = 5'd6 + {3'd0, i_anim_col_c};
          i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
        end else if (hc_s1 >= 10'd448 && hc_s1 < 10'd576 && vc_s1 >= 10'd156 && vc_s1 < 10'd284) begin
          i_ldx_c = hc_s1 - 10'd448; i_ldy_c = vc_s1 - 10'd156;
          i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd1;
          i_spr_slot_c = 5'd15 + {3'd0, i_anim_col_c};
          i_spr_px_c = 6'd63 - i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
        end else if (hc_s1 >= 10'd256 && hc_s1 < 10'd384 && vc_s1 >= 10'd156 && vc_s1 < 10'd284) begin
          i_ldx_c = hc_s1 - 10'd256; i_ldy_c = vc_s1 - 10'd156;
          i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd3; i_spr_pal_c = 3'd4;
          i_spr_slot_c = {2'd0, 1'b1, i_ldy_c[6], i_ldx_c[6]};
          i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
        end
        // Blinking framed CTA box for "按下 BTNC 鍵進入開場動畫"
        if (hc_s1 >= 10'd136 && hc_s1 <= 10'd504 && vc_s1 >= 10'd350 && vc_s1 <= 10'd392) begin
          if (hc_s1 < 10'd139 || hc_s1 > 10'd501 || vc_s1 < 10'd353 || vc_s1 > 10'd389)
            i_bg_rgb_c = intro_tick_s1[4] ? 12'hFF5 : 12'hE91;
          else
            i_bg_rgb_c = intro_tick_s1[4] ? 12'h420 : 12'h210;
        end
      end else if (in_comic_s1) begin
        // --- Comic Auto-Play Mode (Pages 0..3) ---
        i_bg_rgb_c = 12'h001;
        // Comic stage outer border (x=22..617, y=56..334)
        if (hc_s1 >= 10'd22 && hc_s1 <= 10'd617 && vc_s1 >= 10'd56 && vc_s1 <= 10'd334) begin
          if (hc_s1 < 10'd25 || hc_s1 > 10'd614 || vc_s1 < 10'd59 || vc_s1 > 10'd331) begin
            i_bg_rgb_c = (comic_scene_s1 == 2'd1 || comic_scene_s1 == 2'd2) ? 12'hF43 : 12'hEEE;
          end else begin
            // Dramatic Manga backdrop + diagonal speedlines inside stage
            unique case (comic_scene_s1)
              2'd0:    i_bg_rgb_c = (((i_diag_c + {4'd0, intro_tick_s1[5:0]}) & 10'd31) < 10'd4) ? 12'h412 : 12'h101;
              2'd1:    i_bg_rgb_c = (hc_s1[3] ^ vc_s1[3]) ? 12'h211 : 12'h100;
              2'd2:    i_bg_rgb_c = (hc_s1 < 10'd319) ? ((((hc_s1 - vc_s1 + {4'd0, intro_tick_s1[5:0]}) & 10'd15) < 10'd3) ? 12'h136 : 12'h012) :
                                    (hc_s1 > 10'd321) ? ((((hc_s1 + vc_s1 - {4'd0, intro_tick_s1[5:0]}) & 10'd15) < 10'd3) ? 12'h612 : 12'h201) : 12'hFF8;
              default: i_bg_rgb_c = (((i_diag_c - {4'd0, intro_tick_s1[5:0]}) & 10'd31) < 10'd4) ? 12'h321 : 12'h112;
            endcase

            // Comic stage live sprites
            if (comic_scene_s1 == 2'd0) begin
              // Giant 2x Critical Nexus (256x256 @ x=192..447, y=67..322)
              if (hc_s1 >= 10'd192 && hc_s1 < 10'd448 && vc_s1 >= 10'd67 && vc_s1 < 10'd323) begin
                i_ldx_c = hc_s1 - 10'd192; i_ldy_c = vc_s1 - 10'd67;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd3; i_spr_pal_c = 3'd4;
                i_spr_slot_c = {2'd0, 1'b1, i_ldy_c[7], i_ldx_c[7]};
                i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
              // Left: 2x Tower (128x128 @ x=40..167, y=131..258)
              end else if (hc_s1 >= 10'd40 && hc_s1 < 10'd168 && vc_s1 >= 10'd131 && vc_s1 < 10'd259) begin
                i_ldx_c = hc_s1 - 10'd40; i_ldy_c = vc_s1 - 10'd131;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd2;
                i_spr_slot_c = intro_tick_s1[4] ? 5'd19 : 5'd18;
                i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
              // Right: 2x Calculus Boss (128x128 @ x=472..599, y=131..258)
              end else if (hc_s1 >= 10'd472 && hc_s1 < 10'd600 && vc_s1 >= 10'd131 && vc_s1 < 10'd259) begin
                i_ldx_c = hc_s1 - 10'd472; i_ldy_c = vc_s1 - 10'd131;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd3;
                i_spr_slot_c = intro_tick_s1[5] ? 5'd21 : 5'd20;
                i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
              end
            end else if (comic_scene_s1 == 2'd1) begin
              // Scene 1: Native 1:1 320x256 Hardware BC1/DXT1 Real Handover Photo (x=160..479, y=67..322)
              if (hc_s1 >= 10'd158 && hc_s1 <= 10'd481 && vc_s1 >= 10'd65 && vc_s1 <= 10'd324) begin
                if (hc_s1 < 10'd160 || hc_s1 > 10'd479 || vc_s1 < 10'd67 || vc_s1 > 10'd322) begin
                  i_bg_rgb_c = 12'hFD4; // Gold picture frame
                end else begin
                  i_ldx_c      = hc_s1 - 10'd160;
                  i_ldy_c      = vc_s1 - 10'd67;
                  i_spr_hit_c  = 1'b1;
                  i_spr_mode_c = 2'd3;
                  i_spr_pal_c  = 3'd5;
                  i_ph_x_c     = i_ldx_c[8:0];
                  i_ph_y_c     = i_ldy_c[7:0];
                end
              end
              // Animated NERV red alert side accents
              if (((hc_s1 >= 10'd48 && hc_s1 < 10'd132) || (hc_s1 >= 10'd508 && hc_s1 < 10'd592)) &&
                  vc_s1 >= 10'd82 && vc_s1 < 10'd308 && (vc_s1[4] ^ intro_tick_s1[4])) begin
                i_bg_rgb_c = 12'h911;
              end
            end else if (comic_scene_s1 == 2'd2) begin
              // Scene 2: Animated Wang (left) vs Yang v3 (right, mirrored!) + Critical Nexus
              i_w_x0_c = (i_sc_t_c < 8'd24) ? (10'd76 - {2'd0, (8'd24 - i_sc_t_c)}) : 10'd76;
              i_y_x0_c = (i_sc_t_c < 8'd24) ? (10'd436 + {2'd0, (8'd24 - i_sc_t_c)}) : 10'd436;
              if (hc_s1 >= i_w_x0_c && hc_s1 < i_w_x0_c + 10'd128 && vc_s1 >= 10'd131 && vc_s1 < 10'd259) begin
                i_ldx_c = hc_s1 - i_w_x0_c; i_ldy_c = vc_s1 - 10'd131;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd0;
                i_spr_slot_c = 5'd6 + {3'd0, i_anim_col_c};
                i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
              end else if (hc_s1 >= i_y_x0_c && hc_s1 < i_y_x0_c + 10'd128 && vc_s1 >= 10'd131 && vc_s1 < 10'd259) begin
                i_ldx_c = hc_s1 - i_y_x0_c; i_ldy_c = vc_s1 - 10'd131;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd1;
                i_spr_slot_c = 5'd15 + {3'd0, i_anim_col_c};
                i_spr_px_c = 6'd63 - i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1]; // Mirror facing West
              end else if (hc_s1 >= 10'd256 && hc_s1 < 10'd384 && vc_s1 >= 10'd131 && vc_s1 < 10'd259) begin
                i_ldx_c = hc_s1 - 10'd256; i_ldy_c = vc_s1 - 10'd131;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd3; i_spr_pal_c = 3'd4;
                i_spr_slot_c = {2'd0, 1'b1, i_ldy_c[6], i_ldx_c[6]};
                i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
              end
            end else begin
              // Scene 3: Full Cast Lineup (Nexus + Wang + Yang + Tower + Boss + minions)
              if (hc_s1 >= 10'd116 && hc_s1 < 10'd244 && vc_s1 >= 10'd114 && vc_s1 < 10'd242) begin
                i_ldx_c = hc_s1 - 10'd116; i_ldy_c = vc_s1 - 10'd114;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd0;
                i_spr_slot_c = {3'd0, i_anim_col_c};
                i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
              end else if (hc_s1 >= 10'd396 && hc_s1 < 10'd524 && vc_s1 >= 10'd114 && vc_s1 < 10'd242) begin
                i_ldx_c = hc_s1 - 10'd396; i_ldy_c = vc_s1 - 10'd114;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd1;
                i_spr_slot_c = 5'd9 + {3'd0, i_anim_col_c};
                i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
              end else if (hc_s1 >= 10'd256 && hc_s1 < 10'd384 && vc_s1 >= 10'd98 && vc_s1 < 10'd226) begin
                i_ldx_c = hc_s1 - 10'd256; i_ldy_c = vc_s1 - 10'd98;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd3; i_spr_pal_c = 3'd4;
                i_spr_slot_c = {2'd0, 1'b0, i_ldy_c[6], i_ldx_c[6]};
                i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
              end else if (hc_s1 >= 10'd40 && hc_s1 < 10'd104 && vc_s1 >= 10'd178 && vc_s1 < 10'd242) begin
                i_ldx_c = hc_s1 - 10'd40; i_ldy_c = vc_s1 - 10'd178;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd2;
                i_spr_slot_c = intro_tick_s1[4] ? 5'd19 : 5'd18;
                i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
              end else if (hc_s1 >= 10'd536 && hc_s1 < 10'd600 && vc_s1 >= 10'd178 && vc_s1 < 10'd242) begin
                i_ldx_c = hc_s1 - 10'd536; i_ldy_c = vc_s1 - 10'd178;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd3;
                i_spr_slot_c = intro_tick_s1[4] ? 5'd21 : 5'd20;
                i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
              end else if (hc_s1 >= 10'd176 && hc_s1 < 10'd240 && vc_s1 >= 10'd248 && vc_s1 < 10'd312) begin
                i_ldx_c = hc_s1 - 10'd176; i_ldy_c = vc_s1 - 10'd248;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd1;
                i_spr_slot_c = {4'd0, intro_tick_s1[3]};
                i_spr_px_c = {1'b0, i_ldx_c[5:1]}; i_spr_py_c = {1'b0, i_ldy_c[5:1]};
              end else if (hc_s1 >= 10'd400 && hc_s1 < 10'd464 && vc_s1 >= 10'd248 && vc_s1 < 10'd312) begin
                i_ldx_c = hc_s1 - 10'd400; i_ldy_c = vc_s1 - 10'd248;
                i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd1;
                i_spr_slot_c = {2'd0, 1'b1, 1'b0, intro_tick_s1[3]};
                i_spr_px_c = {1'b0, i_ldx_c[5:1]}; i_spr_py_c = {1'b0, i_ldy_c[5:1]};
              end
            end
          end
        end else if (hc_s1 >= 10'd22 && hc_s1 <= 10'd617 && vc_s1 >= 10'd338 && vc_s1 <= 10'd418) begin
          // Comic caption box
          if (hc_s1 < 10'd24 || hc_s1 > 10'd615 || vc_s1 < 10'd340 || vc_s1 > 10'd416)
            i_bg_rgb_c = 12'hE91;
          else
            i_bg_rgb_c = 12'h112;
        end else if (hc_s1 >= 10'd24 && hc_s1 < 10'd616 && vc_s1 >= 10'd423 && vc_s1 < 10'd427) begin
          // Auto-play progress bar
          i_bg_rgb_c = ((hc_s1 - 10'd24) < i_prog_w_c) ? 12'h4EB : 12'h223;
        end else if (hc_s1 >= 10'd500 && hc_s1 <= 10'd624 && vc_s1 >= 10'd432 && vc_s1 <= 10'd468) begin
          // Bottom-right [ SKIP >> ] button
          if (hc_s1 < 10'd502 || hc_s1 > 10'd622 || vc_s1 < 10'd434 || vc_s1 > 10'd466)
            i_bg_rgb_c = i_hover_r_c ? 12'hFFF : 12'hFA2;
          else
            i_bg_rgb_c = i_hover_r_c ? 12'h641 : 12'h320;
        end
      end else begin
        // --- Tutorial Cards Mode (Pages 4..7) ---
        i_bg_rgb_c = 12'h012;
        // Top step indicator pills (1..4)
        if (vc_s1 >= 10'd58 && vc_s1 <= 10'd72 && hc_s1 >= 10'd28 && hc_s1 < 10'd444) begin
          if (((hc_s1 - 10'd28) < 10'd96) && (hc_s1 < 10'd124))
            i_bg_rgb_c = (self_tut_s1[1:0] == 2'd0) ? 12'h4EF : 12'h234;
          else if (hc_s1 >= 10'd134 && hc_s1 < 10'd230)
            i_bg_rgb_c = (self_tut_s1[1:0] == 2'd1) ? 12'hFD3 : 12'h234;
          else if (hc_s1 >= 10'd240 && hc_s1 < 10'd336)
            i_bg_rgb_c = (self_tut_s1[1:0] == 2'd2) ? 12'hF69 : 12'h234;
          else if (hc_s1 >= 10'd346 && hc_s1 < 10'd442)
            i_bg_rgb_c = (self_tut_s1[1:0] == 2'd3) ? 12'h5F9 : 12'h234;
        end

        // Left tutorial text card panel (x=18..454, y=84..416)
        if (hc_s1 >= 10'd18 && hc_s1 <= 10'd454 && vc_s1 >= 10'd84 && vc_s1 <= 10'd416) begin
          if (hc_s1 < 10'd20 || hc_s1 > 10'd452 || vc_s1 < 10'd86 || vc_s1 > 10'd414)
            i_bg_rgb_c = (self_tut_s1[1:0] == 2'd0) ? 12'h4EF :
                         (self_tut_s1[1:0] == 2'd1) ? 12'hFD3 :
                         (self_tut_s1[1:0] == 2'd2) ? 12'hF69 : 12'h5F9;
          else
            i_bg_rgb_c = 12'h112;
        end

        // Right HD Sprite Showcase box (x=462..620, y=84..416)
        if (hc_s1 >= 10'd462 && hc_s1 <= 10'd620 && vc_s1 >= 10'd84 && vc_s1 <= 10'd416) begin
          if (hc_s1 < 10'd464 || hc_s1 > 10'd618 || vc_s1 < 10'd86 || vc_s1 > 10'd414)
            i_bg_rgb_c = 12'hE91;
          else begin
            i_bg_rgb_c = (hc_s1[3] ^ vc_s1[3]) ? 12'h123 : 12'h112;
            unique case (self_tut_s1[1:0])
              2'd0: begin
                // Card 1: 128x128 4b Nexus + minions
                if (hc_s1 >= 10'd477 && hc_s1 < 10'd605 && vc_s1 >= 10'd126 && vc_s1 < 10'd254) begin
                  i_ldx_c = hc_s1 - 10'd477; i_ldy_c = vc_s1 - 10'd126;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd3; i_spr_pal_c = 3'd4;
                  i_spr_slot_c = {2'd0, 1'b0, i_ldy_c[6], i_ldx_c[6]};
                  i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
                end else if (hc_s1 >= 10'd473 && hc_s1 < 10'd537 && vc_s1 >= 10'd282 && vc_s1 < 10'd346) begin
                  i_ldx_c = hc_s1 - 10'd473; i_ldy_c = vc_s1 - 10'd282;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd1;
                  i_spr_slot_c = {4'd0, intro_tick_s1[3]};
                  i_spr_px_c = {1'b0, i_ldx_c[5:1]}; i_spr_py_c = {1'b0, i_ldy_c[5:1]};
                end else if (hc_s1 >= 10'd545 && hc_s1 < 10'd609 && vc_s1 >= 10'd282 && vc_s1 < 10'd346) begin
                  i_ldx_c = hc_s1 - 10'd545; i_ldy_c = vc_s1 - 10'd282;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd1;
                  i_spr_slot_c = {2'd0, 1'b1, 1'b0, intro_tick_s1[3]};
                  i_spr_px_c = {1'b0, i_ldx_c[5:1]}; i_spr_py_c = {1'b0, i_ldy_c[5:1]};
                end
              end
              2'd1: begin
                // Card 2: 2x 王廷基 animated showcase
                if (hc_s1 >= 10'd477 && hc_s1 < 10'd605 && vc_s1 >= 10'd186 && vc_s1 < 10'd314) begin
                  i_ldx_c = hc_s1 - 10'd477; i_ldy_c = vc_s1 - 10'd186;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd0;
                  i_spr_slot_c = (intro_tick_s1[6] ? 5'd6 : 5'd0) + {3'd0, i_anim_col_c};
                  i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
                end
              end
              2'd2: begin
                // Card 3: 2x 楊舜仁 v3 animated showcase
                if (hc_s1 >= 10'd477 && hc_s1 < 10'd605 && vc_s1 >= 10'd186 && vc_s1 < 10'd314) begin
                  i_ldx_c = hc_s1 - 10'd477; i_ldy_c = vc_s1 - 10'd186;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd1;
                  i_spr_slot_c = (intro_tick_s1[6] ? 5'd15 : 5'd9) + {3'd0, i_anim_col_c};
                  i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
                end
              end
              default: begin
                // Card 4: 2x Calculus Boss (32x32 4b) + 1x Tower + 2x Medpack
                if (hc_s1 >= 10'd477 && hc_s1 < 10'd605 && vc_s1 >= 10'd126 && vc_s1 < 10'd254) begin
                  i_ldx_c = hc_s1 - 10'd477; i_ldy_c = vc_s1 - 10'd126;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd3;
                  i_spr_slot_c = intro_tick_s1[4] ? 5'd21 : 5'd20;
                  i_spr_px_c = i_ldx_c[6:1]; i_spr_py_c = i_ldy_c[6:1];
                end else if (hc_s1 >= 10'd473 && hc_s1 < 10'd537 && vc_s1 >= 10'd282 && vc_s1 < 10'd346) begin
                  i_ldx_c = hc_s1 - 10'd473; i_ldy_c = vc_s1 - 10'd282;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd0; i_spr_pal_c = 3'd2;
                  i_spr_slot_c = intro_tick_s1[4] ? 5'd19 : 5'd18;
                  i_spr_px_c = i_ldx_c[5:0]; i_spr_py_c = i_ldy_c[5:0];
                end else if (hc_s1 >= 10'd556 && hc_s1 < 10'd588 && vc_s1 >= 10'd298 && vc_s1 < 10'd330) begin
                  i_ldx_c = hc_s1 - 10'd556; i_ldy_c = vc_s1 - 10'd298;
                  i_spr_hit_c = 1'b1; i_spr_mode_c = 2'd2; i_spr_slot_c = 5'd0;
                  i_spr_px_c = {2'd0, i_ldx_c[4:1]}; i_spr_py_c = {2'd0, i_ldy_c[4:1]};
                end
              end
            endcase
          end
        end

        // Bottom-left [ < PREV ] button (only when tut_page > 0)
        if (self_tut_s1 > 3'd0 && hc_s1 >= 10'd28 && hc_s1 <= 10'd148 && vc_s1 >= 10'd432 && vc_s1 <= 10'd468) begin
          if (hc_s1 < 10'd30 || hc_s1 > 10'd146 || vc_s1 < 10'd434 || vc_s1 > 10'd466)
            i_bg_rgb_c = i_hover_l_c ? 12'hFFF : 12'h7BE;
          else
            i_bg_rgb_c = i_hover_l_c ? 12'h246 : 12'h123;
          // Crisp left chevron arrow inside PREV button
          if (hc_s1 >= 10'd72 && hc_s1 <= 10'd92 && vc_s1 >= 10'd440 && vc_s1 <= 10'd460) begin
            i_ady_c = (vc_s1 >= 10'd450) ? (vc_s1 - 10'd450) : (10'd450 - vc_s1);
            if ((hc_s1 - 10'd72) == i_ady_c || (hc_s1 - 10'd73) == i_ady_c || (hc_s1 - 10'd74) == i_ady_c)
              i_bg_rgb_c = 12'hEFF;
          end
        end

        // Bottom-center dual-player ready indicator pills (1P left, 2P right)
        if (vc_s1 >= 10'd438 && vc_s1 <= 10'd462) begin
          if (hc_s1 >= 10'd216 && hc_s1 <= 10'd312) begin
            if (hc_s1 < 10'd218 || hc_s1 > 10'd310 || vc_s1 < 10'd440 || vc_s1 > 10'd460)
              i_bg_rgb_c = ((VIEWER_IDX == 1'b0) ? self_done_s1 : opp_done_s1) ? 12'h4F8 : 12'h468;
            else
              i_bg_rgb_c = ((VIEWER_IDX == 1'b0) ? self_done_s1 : opp_done_s1) ? 12'h163 : 12'h112;
          end else if (hc_s1 >= 10'd328 && hc_s1 <= 10'd424) begin
            if (hc_s1 < 10'd330 || hc_s1 > 10'd422 || vc_s1 < 10'd440 || vc_s1 > 10'd460)
              i_bg_rgb_c = ((VIEWER_IDX == 1'b1) ? self_done_s1 : opp_done_s1) ? 12'h4F8 : 12'h844;
            else
              i_bg_rgb_c = ((VIEWER_IDX == 1'b1) ? self_done_s1 : opp_done_s1) ? 12'h163 : 12'h211;
          end
        end

        // Bottom-right [ 下一步> ] / [ 準備開戰 ] / [ 等待對手 ] button
        if (hc_s1 >= 10'd468 && hc_s1 <= 10'd624 && vc_s1 >= 10'd432 && vc_s1 <= 10'd468) begin
          if (hc_s1 < 10'd470 || hc_s1 > 10'd622 || vc_s1 < 10'd434 || vc_s1 > 10'd466)
            i_bg_rgb_c = self_done_s1 ? 12'h4F8 : (i_hover_r_c ? 12'hFFF : ((self_tut_s1[1:0] == 2'd3) ? 12'hFD3 : 12'h4EF));
          else
            i_bg_rgb_c = self_done_s1 ? 12'h142 : (i_hover_r_c ? 12'h256 : ((self_tut_s1[1:0] == 2'd3) ? 12'h430 : 12'h134));
        end
      end
    end
  end

  // Register Stage 2 results (aligned with u_spr_rom Stage A S1->S2 & u_intro_txt S2)
  logic        spr_hit_s2, spr_stealth_s2;
  logic        hpbar_hit_s2, gfx_hit_s2, ffx_hit_s2, cursor_s2, hud_hit_s2, pop_hit_s2;
  logic [1:0]  gfx_blend_s2, ffx_blend_s2, blind_lvl_s2;
  logic [11:0] hpbar_rgb_s2, gfx_rgb_s2, ffx_rgb_s2, hud_rgb_s2, pop_rgb_s2;
  logic        intro_ui_s2, spawn_flash_s2, in_vis_s2, dead_s2;
  logic [6:0]  spawn_cnt_s2;
  logic [11:0] i_bg_rgb_s2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      spr_hit_s2     <= 1'b0;
      spr_stealth_s2 <= 1'b0;
      hpbar_hit_s2   <= 1'b0;
      hpbar_rgb_s2   <= 12'h000;
      gfx_hit_s2     <= 1'b0;
      gfx_rgb_s2     <= 12'h000;
      gfx_blend_s2   <= 2'd0;
      ffx_hit_s2     <= 1'b0;
      ffx_rgb_s2     <= 12'h000;
      ffx_blend_s2   <= 2'd0;
      blind_lvl_s2   <= 2'd0;
      cursor_s2      <= 1'b0;
      hud_hit_s2     <= 1'b0;
      hud_rgb_s2     <= 12'h000;
      pop_hit_s2     <= 1'b0;
      pop_rgb_s2     <= 12'hF22;
      intro_ui_s2    <= 1'b0;
      spawn_flash_s2 <= 1'b0;
      in_vis_s2      <= 1'b1;
      dead_s2        <= 1'b0;
      spawn_cnt_s2   <= 7'd0;
      i_bg_rgb_s2    <= 12'h000;
    end else if (pix_en) begin
      spr_hit_s2     <= intro_ui_s1 ? i_spr_hit_c : spr_hit_c;
      spr_stealth_s2 <= intro_ui_s1 ? 1'b0        : spr_stealth_c;
      hpbar_hit_s2   <= hpbar_hit_c;
      hpbar_rgb_s2   <= hpbar_rgb_c;
      gfx_hit_s2     <= gfx_hit_c;
      gfx_rgb_s2     <= gfx_rgb_c;
      gfx_blend_s2   <= gfx_blend_c;
      ffx_hit_s2     <= ffx_hit_c;
      ffx_rgb_s2     <= ffx_rgb_c;
      ffx_blend_s2   <= ffx_blend_c;
      blind_lvl_s2   <= blind_lvl_c;
      cursor_s2      <= cursor_c;
      hud_hit_s2     <= hud_hit_c;
      hud_rgb_s2     <= hud_rgb_c;
      pop_hit_s2     <= pop_hit_c;
      pop_rgb_s2     <= pop_rgb_c;
      intro_ui_s2    <= intro_ui_s1;
      spawn_flash_s2 <= spawn_flash_s1;
      in_vis_s2      <= world_in_vis_c;
      dead_s2        <= dead_s1;
      spawn_cnt_s2   <= spawn_cnt_s1;
      i_bg_rgb_s2    <= i_bg_rgb_c;
    end
  end

  // 2-Stage pix_en-Gated HD Sprite + Handover Photo BRAM Pipeline
  logic        spr_opaque_s3;
  logic [11:0] spr_rgb_s3;

  sprite_rom u_spr_rom (
    .clk     (clk),
    .en      (pix_en),
    .mode_in (intro_ui_s1 ? i_spr_mode_c : spr_mode_c),
    .slot_in (intro_ui_s1 ? i_spr_slot_c : spr_slot_c),
    .pal_in  (intro_ui_s1 ? i_spr_pal_c  : spr_pal_c),
    .tint_in (intro_ui_s1 ? 2'd0         : spr_tint_c),
    .px_x_in (intro_ui_s1 ? i_spr_px_c   : spr_px_x_c),
    .px_y_in (intro_ui_s1 ? i_spr_py_c   : spr_px_y_c),
    .ph_x_in (i_ph_x_c),
    .ph_y_in (i_ph_y_c),
    .team_in (intro_ui_s1 ? TEAM_1P      : spr_team_c),
    .opaque  (spr_opaque_s3),
    .rgb444  (spr_rgb_s3)
  );

  // Stage 3 overlay alignment registers (matches tilemap bg_rgb_s3 / u_spr_rom S3 / u_intro_txt S3!)
  logic        ovr_top_use_s3, gfx_hit_s3, ffx_hit_s3, spr_hit_s3, spr_stealth_s3;
  logic [1:0]  gfx_blend_s3, ffx_blend_s3, blind_lvl_s3;
  logic [11:0] ovr_top_rgb_s3, gfx_rgb_s3, ffx_rgb_s3;
  logic        intro_ui_s3, cursor_s3, spawn_flash_s3, in_vis_s3, dead_s3;
  logic [6:0]  spawn_cnt_s3;
  logic [11:0] i_bg_rgb_s3;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ovr_top_use_s3 <= 1'b0;
      ovr_top_rgb_s3 <= 12'h000;
      gfx_hit_s3     <= 1'b0;
      gfx_rgb_s3     <= 12'h000;
      gfx_blend_s3   <= 2'd0;
      ffx_hit_s3     <= 1'b0;
      ffx_rgb_s3     <= 12'h000;
      ffx_blend_s3   <= 2'd0;
      blind_lvl_s3   <= 2'd0;
      spr_hit_s3     <= 1'b0;
      spr_stealth_s3 <= 1'b0;
      intro_ui_s3    <= 1'b0;
      cursor_s3      <= 1'b0;
      spawn_flash_s3 <= 1'b0;
      in_vis_s3      <= 1'b1;
      dead_s3        <= 1'b0;
      spawn_cnt_s3   <= 7'd0;
      i_bg_rgb_s3    <= 12'h000;
    end else if (pix_en) begin
      if (cursor_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= 12'hFF4;
      end else if (hud_hit_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= hud_rgb_s2;
      end else if (blind_lvl_s2 == 2'd3) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= 12'h000;
      end else if (pop_hit_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= pop_rgb_s2;
      end else if (hpbar_hit_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= hpbar_rgb_s2;
      end else begin
        ovr_top_use_s3 <= 1'b0; ovr_top_rgb_s3 <= 12'h000;
      end
      gfx_hit_s3     <= gfx_hit_s2;
      gfx_rgb_s3     <= gfx_rgb_s2;
      gfx_blend_s3   <= gfx_blend_s2;
      ffx_hit_s3     <= ffx_hit_s2;
      ffx_rgb_s3     <= ffx_rgb_s2;
      ffx_blend_s3   <= ffx_blend_s2;
      blind_lvl_s3   <= blind_lvl_s2;
      spr_hit_s3     <= spr_hit_s2;
      spr_stealth_s3 <= spr_stealth_s2;
      intro_ui_s3    <= intro_ui_s2;
      cursor_s3      <= cursor_s2;
      spawn_flash_s3 <= spawn_flash_s2;
      in_vis_s3      <= in_vis_s2;
      dead_s3        <= dead_s2;
      spawn_cnt_s3   <= spawn_cnt_s2;
      i_bg_rgb_s3    <= i_bg_rgb_s2;
    end
  end

  logic [11:0] spr_rgb_eff_s3, g_comp_s3, s_comp_s3, f_comp_s3, fog_comp_s3, v_raw_s3, v_comp_s3, base_rgb_s3, final_rgb;
  logic [5:0]  luma_s3, luma_dim_s3;
  logic [4:0]  fl_r_c, fl_g_c, fl_b_c, fl_ar_c, fl_ag_c, fl_ab_c;

  always_comb begin
    spr_rgb_eff_s3 = spr_stealth_s3 ? {1'b0, spr_rgb_s3[11:9], 1'b0, spr_rgb_s3[7:5], spr_rgb_s3[3:0]} : spr_rgb_s3;
    g_comp_s3      = gfx_hit_s3 ? blend_rgb(bg_rgb_s3, gfx_rgb_s3, gfx_blend_s3) : bg_rgb_s3;
    s_comp_s3      = (spr_hit_s3 && spr_opaque_s3) ? spr_rgb_eff_s3 : g_comp_s3;
    f_comp_s3      = ffx_hit_s3 ? blend_rgb(s_comp_s3, ffx_rgb_s3, ffx_blend_s3) : s_comp_s3;
    // Main-screen Fog of War: darken & slate-tint out-of-vision areas (~0.25*rgb + dark slate #012)
    fog_comp_s3    = in_vis_s3 ? f_comp_s3 : {
      {2'b0, f_comp_s3[11:10]},
      {2'b0, f_comp_s3[7:6]} + 4'd1,
      {2'b0, f_comp_s3[3:2]} + 4'd2
    };
    case (blind_lvl_s3)
      2'd0:    v_raw_s3 = fog_comp_s3;
      2'd1:    v_raw_s3 = {1'b0, f_comp_s3[11:9], 1'b0, f_comp_s3[7:5], 1'b0, f_comp_s3[3:1]}; // 50% twilight
      2'd2:    v_raw_s3 = blend_rgb({2'b0, f_comp_s3[11:10], 2'b0, f_comp_s3[7:6], 2'b0, f_comp_s3[3:2]}, 12'h400, 2'd3); // 25% + crimson HALT rim
      default: v_raw_s3 = 12'h000;
    endcase
    // LoL-style Grayscale Death Screen Filter (keeps HUD, minimap, respawn banner & cursor in full color!)
    luma_s3     = {4'b0, v_raw_s3[11:10]} + {3'b0, v_raw_s3[7:5]} + {4'b0, v_raw_s3[3:2]};
    luma_dim_s3 = luma_s3 - {3'b0, luma_s3[5:3]};
    v_comp_s3   = dead_s3 ? {luma_dim_s3[3:0], luma_dim_s3[3:0], luma_dim_s3[3:0]} : v_raw_s3;

    if (intro_ui_s3) begin
      base_rgb_s3 = cursor_s3 ? 12'hFF4 :
                    it_op_s3  ? it_rgb_s3 :
                    (spr_hit_s3 && spr_opaque_s3) ? spr_rgb_s3 : i_bg_rgb_s3;
    end else begin
      base_rgb_s3 = ovr_top_use_s3 ? ovr_top_rgb_s3 : v_comp_s3;
    end

    // Double Screen Flash (閃兩下) at spawn: Flash #1 cyan-white (10..26), Flash #2 gold-white (42..58)
    fl_ar_c = 5'd0; fl_ag_c = 5'd0; fl_ab_c = 5'd0;
    if (spawn_flash_s3) begin
      if (spawn_cnt_s3 >= 7'd10 && spawn_cnt_s3 <= 7'd26) begin
        if (spawn_cnt_s3 >= 7'd14 && spawn_cnt_s3 <= 7'd20) begin fl_ar_c = 5'd10; fl_ag_c = 5'd13; fl_ab_c = 5'd15; end
        else                                                begin fl_ar_c = 5'd5;  fl_ag_c = 5'd7;  fl_ab_c = 5'd9;  end
      end else if (spawn_cnt_s3 >= 7'd42 && spawn_cnt_s3 <= 7'd58) begin
        if (spawn_cnt_s3 >= 7'd46 && spawn_cnt_s3 <= 7'd52) begin fl_ar_c = 5'd15; fl_ag_c = 5'd14; fl_ab_c = 5'd10; end
        else                                                begin fl_ar_c = 5'd9;  fl_ag_c = 5'd8;  fl_ab_c = 5'd5;  end
      end
    end
    fl_r_c = {1'b0, base_rgb_s3[11:8]} + fl_ar_c;
    fl_g_c = {1'b0, base_rgb_s3[7:4]}  + fl_ag_c;
    fl_b_c = {1'b0, base_rgb_s3[3:0]}  + fl_ab_c;

    final_rgb = !de_s3 ? 12'h000 : {
      (fl_r_c > 5'd15) ? 4'd15 : fl_r_c[3:0],
      (fl_g_c > 5'd15) ? 4'd15 : fl_g_c[3:0],
      (fl_b_c > 5'd15) ? 4'd15 : fl_b_c[3:0]
    };
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      vga_r     <= 4'd0;
      vga_g     <= 4'd0;
      vga_b     <= 4'd0;
      vga_hsync <= 1'b1;
      vga_vsync <= 1'b1;
    end else if (pix_en) begin
      vga_r     <= final_rgb[11:8];
      vga_g     <= final_rgb[7:4];
      vga_b     <= final_rgb[3:0];
      vga_hsync <= hs_s3;
      vga_vsync <= vs_s3;
    end
  end

endmodule : vga_renderer

// ============================================================================
// Pure Combinational DSP48E1 Helper Modules (force <10-bit multipliers onto DSP)
// ============================================================================
(* use_dsp = "yes" *) module vfx_dsp_r2 #(
  parameter int W = 9
)(
  input  logic signed [W-1:0]   dx,
  input  logic signed [W-1:0]   dy,
  output logic        [2*W-2:0] r2
);
  (* use_dsp = "yes" *) logic signed [2*W-1:0] p1, p2, sum;
  assign p1  = dx * dx;
  assign p2  = dy * dy;
  assign sum = p1 + p2;
  assign r2  = sum[2*W-2:0];
endmodule

(* use_dsp = "yes" *) module vfx_dsp_proj #(
  parameter int W = 9
)(
  input  logic signed [W-1:0] dx,
  input  logic signed [W-1:0] dy,
  input  logic signed [6:0]   ux,
  input  logic signed [6:0]   uy,
  output logic signed [W+7:0] along,
  output logic signed [W+7:0] perp
);
  (* use_dsp = "yes" *) logic signed [W+6:0] p1, p2, p3, p4;
  assign p1    = dx * ux;
  assign p2    = dy * uy;
  assign p3    = dx * uy;
  assign p4    = dy * ux;
  assign along = p1 + p2;
  assign perp  = p3 - p4;
endmodule

(* use_dsp = "yes" *) module vfx_dsp_sq8 (
  input  logic [7:0]  r,
  output logic [15:0] r2
);
  (* use_dsp = "yes" *) logic [15:0] prod;
  assign prod = r * r;
  assign r2   = prod;
endmodule
