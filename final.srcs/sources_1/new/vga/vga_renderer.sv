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

  // Dual Hero stat_lut instances so BOTH heroes have exact cur_hp / level max_hp
  hero_stats_t h0_stats, h1_stats;
  stat_lut u_lut_h0 (.hero_id(HERO_WANG), .level(state.heroes[0].level), .stats(h0_stats));
  stat_lut u_lut_h1 (.hero_id(HERO_YANG), .level(state.heroes[1].level), .stats(h1_stats));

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
      default:  bits = 15'b000_000_000_000_000;
    endcase
    return bits[14 - (row * 3 + col)];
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

  logic [13:0] bcd_in_w;
  logic [19:0] bcd_out_w;
  logic [19:0] thud_hp_bcd_r, thud_max_bcd_r;
  logic [15:0] pop_bcd_r [MAX_DMG_POPUPS];

  always_comb begin
    case (v_cnt[2:0])
      3'd1:    bcd_in_w = state.target_hud[VIEWER_IDX].hp;
      3'd2:    bcd_in_w = state.target_hud[VIEWER_IDX].max_hp;
      3'd3:    bcd_in_w = {2'd0, state.dmg_popups[0].dmg};
      3'd4:    bcd_in_w = {2'd0, state.dmg_popups[1].dmg};
      default: bcd_in_w = {2'd0, state.dmg_popups[2].dmg};
    endcase
    bcd_out_w = bin14_to_bcd5(bcd_in_w);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      thud_hp_bcd_r  <= 20'd0;
      thud_max_bcd_r <= 20'd0;
      for (int k = 0; k < MAX_DMG_POPUPS; k++) pop_bcd_r[k] <= 16'd0;
    end else if (pix_en && h_cnt == 10'd0) begin
      if (v_cnt == 10'd481)      thud_hp_bcd_r  <= bcd_out_w;
      else if (v_cnt == 10'd482) thud_max_bcd_r <= bcd_out_w;
      else if (v_cnt == 10'd483) pop_bcd_r[0]   <= bcd_out_w[15:0];
      else if (v_cnt == 10'd484) pop_bcd_r[1]   <= bcd_out_w[15:0];
      else if (v_cnt == 10'd485) pop_bcd_r[2]   <= bcd_out_w[15:0];
    end
  end

  // --------------------------------------------------------------------------
  // Stage 0: Camera Follow
  // --------------------------------------------------------------------------
  logic signed [13:0] cam_cx_s, cam_cy_s;
  logic [9:0]         cam_x;
  logic [10:0]        cam_y;

  always_comb begin
    cam_cx_s = $signed({2'b0, to_vx(state.heroes[VIEWER_IDX].x)}) - 14'sd320;
    cam_cy_s = $signed({2'b0, to_vy(state.heroes[VIEWER_IDX].y)}) - 14'sd240;

    if (cam_cx_s < 14'sd0)                         cam_x = 10'd0;
    else if (cam_cx_s > $signed(MAP_W_PX - VGA_W)) cam_x = 10'd384;
    else                                           cam_x = cam_cx_s[9:0];

    if (cam_cy_s < 14'sd0)                         cam_y = 11'd0;
    else if (cam_cy_s > $signed(MAP_H_PX - VGA_H)) cam_y = 11'd1056;
    else                                           cam_y = cam_cy_s[10:0];
  end

  // Background HD TileMap BRAM Pipeline (128x192 @ 8px, 32x32 seamless textures, 180-deg flip for 2P)
  // Port B synchronously fetches minimap terrain (aligned 1-to-1 with hc_s1, vc_s1!)
  logic [11:0] bg_rgb_s3;
  logic        de_s3, hs_s3, vs_s3;
  logic [9:0]  mm_x0_w, mm_y0_w;
  logic [5:0]  mm_xw_s0;
  logic [6:0]  mm_yw_s0;
  logic [12:0] mm_addr_s0;
  logic [14:0] mm_map_addr_s0;
  logic [3:0]  mm_tile_s1;

  assign mm_x0_w        = h_cnt - 10'd8;
  assign mm_y0_w        = v_cnt - 10'd24;
  assign mm_xw_s0       = VIEW_FLIP ? (6'd63 - mm_x0_w[5:0]) : mm_x0_w[5:0];
  assign mm_yw_s0       = VIEW_FLIP ? (7'd95 - mm_y0_w[6:0]) : mm_y0_w[6:0];
  assign mm_addr_s0     = {mm_yw_s0, mm_xw_s0};
  assign mm_map_addr_s0 = {mm_yw_s0, 1'b0, mm_xw_s0, 1'b0};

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
    .mm_addr_in  (mm_map_addr_s0),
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
  logic       intro_cover_s1, intro_ui_s1, spawn_flash_s1, in_comic_s1, self_done_s1, opp_done_s1;
  logic [1:0] comic_scene_s1;
  logic [2:0] self_tut_s1;
  logic [11:0] intro_tick_s1;
  logic [6:0] spawn_cnt_s1;
  logic [3:0] h_hp_q4_r [NUM_HEROES];
  logic [3:0] t_hp_q4_r [NUM_TOWERS];
  logic [3:0] n_hp_q4_r [NUM_NEXUS];
  logic [9:0] self_sx_r, self_sy_r;
  logic signed [6:0] aim_ux_r, aim_uy_r;
  logic signed [6:0] ychg_ux_r, ychg_uy_r;

  logic [4:0] aim_dir32_w, ychg_dir_w;
  hp_t        vga_q4_num_w, vga_q4_den_w;
  logic [3:0] vga_q4_out_w;
  px_t        self_vx_w, self_vy_w;

  always_comb begin
    self_vx_w = to_vx(state.heroes[VIEWER_IDX].x);
    self_vy_w = to_vy(state.heroes[VIEWER_IDX].y);
    aim_dir32_w = vec_to_dir32(
      $signed({3'b0, cursor_x}) - $signed({3'b0, self_sx_r}),
      $signed({4'b0, cursor_y}) - $signed({3'b0, self_sy_r})
    );
    ychg_dir_w = VIEW_FLIP ? (state.heroes[1].aim_x[4:0] ^ 5'd16) : state.heroes[1].aim_x[4:0];

    case (v_cnt[3:0])
      4'd6:    begin vga_q4_num_w = state.heroes[0].hp;                        vga_q4_den_w = h0_stats.max_hp; end
      4'd7:    begin vga_q4_num_w = state.heroes[1].hp;                        vga_q4_den_w = h1_stats.max_hp; end
      4'd8:    begin vga_q4_num_w = {1'b0, state.towers[0].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd9:    begin vga_q4_num_w = {1'b0, state.towers[1].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd10:   begin vga_q4_num_w = {1'b0, state.towers[2].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd11:   begin vga_q4_num_w = {1'b0, state.towers[3].hp_div2, 1'b0};     vga_q4_den_w = TOWER_MAX_HP; end
      4'd12:   begin vga_q4_num_w = {2'd0, state.nexus_hp[0]};                 vga_q4_den_w = NEXUS_MAX_HP; end
      default: begin vga_q4_num_w = {2'd0, state.nexus_hp[1]};                 vga_q4_den_w = NEXUS_MAX_HP; end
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
      h_hp_q4_r[0] <= 4'd15; h_hp_q4_r[1] <= 4'd15;
      t_hp_q4_r[0] <= 4'd15; t_hp_q4_r[1] <= 4'd15;
      t_hp_q4_r[2] <= 4'd15; t_hp_q4_r[3] <= 4'd15;
      n_hp_q4_r[0] <= 4'd15; n_hp_q4_r[1] <= 4'd15;
      self_sx_r <= 10'd320;
      self_sy_r <= 10'd240;
      aim_ux_r  <= 7'sd0;
      aim_uy_r  <= -7'sd32;
      ychg_ux_r <= 7'sd0;
      ychg_uy_r <= -7'sd32;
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

      if (h_cnt == 10'd0) begin
        if (v_cnt == 10'd480) begin
          self_sx_r <= self_vx_w[9:0] - cam_x;
          self_sy_r <= self_vy_w[9:0] - cam_y[9:0];
        end else if (v_cnt == 10'd481) begin
          aim_ux_r  <= dir32_cos_q5(aim_dir32_w);
          aim_uy_r  <= dir32_sin_q5(aim_dir32_w);
        end else if (v_cnt == 10'd482) begin
          ychg_ux_r <= dir32_cos_q5(ychg_dir_w);
          ychg_uy_r <= dir32_sin_q5(ychg_dir_w);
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
  logic               hpbar_hit_c, aoe_hit_c, blind_c, cursor_c, hud_hit_c, pop_hit_c;
  logic [11:0]        hpbar_rgb_c, aoe_rgb_c, hud_rgb_c, pop_rgb_c;

  logic [12:0]        aoe_d_c, hfx_d_c, self_ring_d_c;
  logic [5:0]         hx_c, hy_c, hbx_c;
  logic [4:0]         mbx_c, mr_x_c, mr_y_c;
  logic [6:0]         nex_rx_c, nex_ry_c;
  logic [2:0]         vdir_c;
  logic [3:0]         h_row_c;
  logic [1:0]         h_col_c;
  px_t                by_draw_c;
  logic               hvis_c, h_is_stealthed_c;
  px_t                laser_sx, laser_sy, laser_ex, laser_ey, nex_x_c, nex_y_c;
  logic signed [25:0] cross_prod_c;
  logic [3:0]         bq_c, bar_q_c, lp_c;
  logic [9:0]         rel_x_c, rel_l_c, rx_c;
  logic [2:0]         pip_c;
  logic               viewer_won_c;

  // Aim animation & AoV directional skillshot arrow + Yang 死亡綻放 sniper projector temps
  logic [9:0]         cur_dx_c, cur_dy_c;
  logic [2:0]         cur_gap_c;
  logic               aim_in_box_c, ychg_active_c, ychg_in_box_c;
  logic [4:0]         ychg_rem_c;
  logic [9:0]         ychg_rail_w_c, ychg_rail_d_c;
  logic signed [12:0] aim_dx_s, aim_dy_s, ychg_dx_s, ychg_dy_s;
  (* use_dsp = "yes" *) logic signed [16:0] aim_p1_s, aim_p2_s, aim_p3_s, aim_p4_s;
  (* use_dsp = "yes" *) logic signed [17:0] ychg_p1_s, ychg_p2_s, ychg_p3_s, ychg_p4_s;
  logic signed [16:0] aim_along_s, aim_perp_s;
  logic signed [17:0] ychg_along_s, ychg_perp_s;
  logic [16:0]        aim_perp_abs_c;
  logic [17:0]        ychg_perp_abs_c;
  logic [9:0]         ychg_l_px, ychg_p_px;
  logic [7:0]         aim_l_px, aim_p_px, aim_dia_dl, aim_tip_rem, aim_tip_w;
  // Single shared directional projectile beam projector (PROJ_YANG_LMB & PROJ_YANG_RMB)
  logic               pbeam_hit_c, pbeam_is_lmb_c;
  logic signed [6:0]  pbeam_dx_s, pbeam_dy_s, pbeam_ux_s, pbeam_uy_s;
  logic [4:0]         pbeam_dir_c;
  logic signed [13:0] pbeam_along_s, pbeam_perp_s;
  logic [13:0]        pbeam_perp_abs_c;
  logic signed [8:0]  pbeam_l_px;
  logic [7:0]         pbeam_p_px;
  logic [12:0]        pbeam_adx_c, pbeam_ady_c;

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
  logic [2:0]  mma_mr, mmb_mr, mma_mr_r, mmb_mr_r;
  logic [3:0]  mma_md, mmb_md, mma_md_r, mmb_md_r, mm_step_d1, mm_step_d2;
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
    mma_act     = 1'b0; mma_ally = 1'b0; mma_ex = 6'd0; mma_ey = 7'd0; mma_mr = 3'd0; mma_md = 4'd0;
    mmb_act     = 1'b0; mmb_ally = 1'b0; mmb_ex = 6'd0; mmb_ey = 7'd0; mmb_mr = 3'd0; mmb_md = 4'd0;

    if (!mm_step_r[3]) begin
      // Steps 0..7: 2 Minions per clock (all 16 minions in 8 clocks!)
      mma_act  = mma_min_w.active;
      mma_ally = (mma_min_w.team == VIEWER_TEAM);
      mma_ex   = mma_min_w.x[9:4];
      mma_ey   = mma_min_w.y[10:4];
      mma_mr   = (mma_min_w.mtype == MINION_MELEE) ? 3'd2 : (mma_min_w.mtype == MINION_RANGED) ? 3'd3 : 3'd4;
      mma_md   = (mma_min_w.mtype == MINION_MELEE) ? 4'd2 : (mma_min_w.mtype == MINION_RANGED) ? 4'd4 : 4'd5;

      mmb_act  = mmb_min_w.active;
      mmb_ally = (mmb_min_w.team == VIEWER_TEAM);
      mmb_ex   = mmb_min_w.x[9:4];
      mmb_ey   = mmb_min_w.y[10:4];
      mmb_mr   = (mmb_min_w.mtype == MINION_MELEE) ? 3'd2 : (mmb_min_w.mtype == MINION_RANGED) ? 3'd3 : 3'd4;
      mmb_md   = (mmb_min_w.mtype == MINION_MELEE) ? 4'd2 : (mmb_min_w.mtype == MINION_RANGED) ? 4'd4 : 4'd5;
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
          mmb_mr   = 3'd3; mmb_md = 4'd4;
        end
        4'd9: begin // 1P Towers 0 & 1 (5-tile vision for 1P)
          mma_act  = state.towers[0].alive; mma_ally = (VIEWER_TEAM == TEAM_1P);
          mma_ex   = TOWER_X[0][9:4];       mma_ey   = TOWER_Y[0][10:4];
          mma_mr   = 3'd5;                  mma_md   = 4'd7;

          mmb_act  = state.towers[1].alive; mmb_ally = (VIEWER_TEAM == TEAM_1P);
          mmb_ex   = TOWER_X[1][9:4];       mmb_ey   = TOWER_Y[1][10:4];
          mmb_mr   = 3'd5;                  mmb_md   = 4'd7;
        end
        4'd10: begin // 2P Towers 2 & 3 (5-tile vision for 2P)
          mma_act  = state.towers[2].alive; mma_ally = (VIEWER_TEAM == TEAM_2P);
          mma_ex   = TOWER_X[2][9:4];       mma_ey   = TOWER_Y[2][10:4];
          mma_mr   = 3'd5;                  mma_md   = 4'd7;

          mmb_act  = state.towers[3].alive; mmb_ally = (VIEWER_TEAM == TEAM_2P);
          mmb_ex   = TOWER_X[3][9:4];       mmb_ey   = TOWER_Y[3][10:4];
          mmb_mr   = 3'd5;                  mmb_md   = 4'd7;
        end
        4'd11: begin // 1P & 2P Nexuses (6-tile vision for allied nexus)
          mma_act  = (state.nexus_hp[0] > 12'd0); mma_ally = (VIEWER_TEAM == TEAM_1P);
          mma_ex   = NEXUS_1P_X[9:4];             mma_ey   = NEXUS_1P_Y[10:4];
          mma_mr   = 3'd6;                        mma_md   = 4'd8;

          mmb_act  = (state.nexus_hp[1] > 12'd0); mmb_ally = (VIEWER_TEAM == TEAM_2P);
          mmb_ex   = NEXUS_2P_X[9:4];             mmb_ey   = NEXUS_2P_Y[10:4];
          mmb_mr   = 3'd6;                        mmb_md   = 4'd8;
        end
        default: begin // Step 12: Allied Hero (5-tile Tower-radius vision) + Enemy Hero
          mma_act  = state.heroes[VIEWER_IDX].alive; mma_ally = 1'b1;
          mma_ex   = state.heroes[VIEWER_IDX].x[9:4];
          mma_ey   = state.heroes[VIEWER_IDX].y[10:4];
          mma_mr   = 3'd5; mma_md = 4'd7;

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
    mma_vis_hit = mma_act_r && mma_ally_r && (mma_dx <= {3'd0, mma_mr_r}) && (mma_dy <= {4'd0, mma_mr_r}) && (mma_sum <= {4'd0, mma_md_r});
    mma_dot_hit = mma_act_r && ((!mm_step_d1[3]) ? (mma_sum <= 8'd1) : (mma_dx <= 6'd1 && mma_dy <= 7'd1));

    mmb_dx      = (mm_wx_d1 >= mmb_ex_r) ? (mm_wx_d1 - mmb_ex_r) : (mmb_ex_r - mm_wx_d1);
    mmb_dy      = (mm_wy_d1 >= mmb_ey_r) ? (mm_wy_d1 - mmb_ey_r) : (mmb_ey_r - mm_wy_d1);
    mmb_sum     = {2'b0, mmb_dx} + {1'b0, mmb_dy};
    mmb_vis_hit = mmb_act_r && mmb_ally_r && (mmb_dx <= {3'd0, mmb_mr_r}) && (mmb_dy <= {4'd0, mmb_mr_r}) && (mmb_sum <= {4'd0, mmb_md_r});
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
      if (mmb_dot_hit_r && mm_nxt_vis_w) mm_nxt_ent_w = 3'd2; // Enemy Hero (revealed & in vision!)
      if (mma_dot_hit_r)                 mm_nxt_ent_w = 3'd1; // Allied Hero (highest priority!)
    end
  end

  always_ff @(posedge clk) begin
    if (mm_busy_d2 && mm_step_d2 == 4'd12)
      mm_fb_ram[{mm_wy_d2, mm_wx_d2}] <= {mm_nxt_vis_w, mm_nxt_ent_w};
    if (pix_en)
      mm_fb_s1 <= mm_fb_ram[mm_addr_s0];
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
      mma_act_r     <= 1'b0; mma_ally_r <= 1'b0; mma_ex_r <= 6'd0; mma_ey_r <= 7'd0; mma_mr_r <= 3'd0; mma_md_r <= 4'd0;
      mmb_act_r     <= 1'b0; mmb_ally_r <= 1'b0; mmb_ex_r <= 6'd0; mmb_ey_r <= 7'd0; mmb_mr_r <= 3'd0; mmb_md_r <= 4'd0;
      mm_busy_d2    <= 1'b0;
      mm_wx_d2      <= 6'd0;
      mm_wy_d2      <= 7'd0;
      mm_step_d2    <= 4'd0;
      mma_vis_hit_r <= 1'b0; mma_dot_hit_r <= 1'b0; mma_ally_d2 <= 1'b0;
      mmb_vis_hit_r <= 1'b0; mmb_dot_hit_r <= 1'b0; mmb_ally_d2 <= 1'b0;
      mm_acc_vis_r  <= 1'b0;
      mm_acc_ent_r  <= 3'd0;
    end else if (pix_en && h_cnt == 10'd0 && v_cnt == 10'd480) begin
      mm_busy_r     <= 1'b1;
      mm_wx_r       <= 6'd0;
      mm_wy_r       <= 7'd0;
      mm_step_r     <= 4'd0;
      mm_busy_d1    <= 1'b0;
      mm_busy_d2    <= 1'b0;
      mm_acc_vis_r  <= 1'b0;
      mm_acc_ent_r  <= 3'd0;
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
        end else begin
          mm_acc_vis_r <= mm_nxt_vis_w;
          mm_acc_ent_r <= mm_nxt_ent_w;
        end
      end
    end
  end

  // Minimap active-display temps (tiny 1-cycle lookup from mm_fb_s1 + mm_tile_s1!)
  logic [5:0]         mm_x_c, mm_xw_c;
  logic [6:0]         mm_y_c, mm_yw_c;
  logic               mm_same_bush_c, mm_vis_c;

  // Level badge & text rendering temps
  logic [3:0]         lv_dx_c, lv_dy_c, lv_val_c, lv_ones_c;
  logic               lv_tens_c, lv_px_c;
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
    aoe_hit_c      = 1'b0;
    aoe_rgb_c      = 12'h000;
    pop_hit_c      = 1'b0;
    pop_rgb_c      = 12'hF22;
    aoe_d_c        = 13'd0;
    hfx_d_c        = 13'd0;
    self_ring_d_c  = 13'd0;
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
    slash_side_c   = 1'b0;
    self_x_v       = to_vx(state.heroes[VIEWER_IDX].x);
    self_y_v       = to_vy(state.heroes[VIEWER_IDX].y);
    hx_v           = 12'd0; hy_v = 12'd0;
    ax_v           = 12'd0; ay_v = 12'd0;
    px_v           = 12'd0; py_v = 12'd0;
    bx_v           = to_vx(state.boss.x);
    by_v           = to_vy(state.boss.y);
    vx_v           = to_vx(state.vanguard.x);
    vy_v           = to_vy(state.vanguard.y);
    tx_v           = 12'd0; ty_v = 12'd0;
    nx_v           = 12'd0; ny_v = 12'd0;
    mx_v           = 12'd0; my_v = 12'd0;
    mpx_v          = 12'd0; mpy_v = 12'd0;
    pop_x_v        = 12'd0; pop_y_v = 12'd0;
    laser_sx       = to_vx(state.heroes[1].x);
    laser_sy       = to_vy(state.heroes[1].y);
    laser_ex       = to_vx(state.heroes[1].aim_x);
    laser_ey       = to_vy(state.heroes[1].aim_y);
    cross_prod_c   = 26'sd0;
    aim_dx_s       = 13'sd0;
    aim_dy_s       = 13'sd0;
    aim_p1_s       = 17'sd0;
    aim_p2_s       = 17'sd0;
    aim_p3_s       = 17'sd0;
    aim_p4_s       = 17'sd0;
    aim_along_s    = 17'sd0;
    aim_perp_s     = 17'sd0;
    aim_perp_abs_c = 17'd0;
    aim_l_px       = 8'd0;
    aim_p_px       = 8'd0;
    aim_dia_dl     = 8'd0;
    aim_tip_rem    = 8'd0;
    aim_tip_w      = 8'd0;
    ychg_active_c  = 1'b0;
    ychg_in_box_c  = 1'b0;
    ychg_rem_c     = 5'd0;
    ychg_rail_w_c  = 10'd7;
    ychg_rail_d_c  = 10'd0;
    ychg_dx_s      = 13'sd0;
    ychg_dy_s      = 13'sd0;
    ychg_p1_s      = 18'sd0;
    ychg_p2_s      = 18'sd0;
    ychg_p3_s      = 18'sd0;
    ychg_p4_s      = 18'sd0;
    ychg_along_s   = 18'sd0;
    ychg_perp_s    = 18'sd0;
    ychg_perp_abs_c = 18'd0;
    ychg_l_px      = 10'd0;
    ychg_p_px      = 10'd0;
    pbeam_hit_c    = 1'b0;
    pbeam_is_lmb_c = 1'b0;
    pbeam_dx_s     = 7'sd0;
    pbeam_dy_s     = 7'sd0;
    pbeam_ux_s     = 7'sd0;
    pbeam_uy_s     = 7'sd0;
    pbeam_dir_c    = 5'd0;
    pbeam_along_s  = 14'sd0;
    pbeam_perp_s   = 14'sd0;
    pbeam_perp_abs_c = 14'd0;
    pbeam_l_px     = 9'sd0;
    pbeam_p_px     = 8'd0;
    pbeam_adx_c    = 13'd0;
    pbeam_ady_c    = 13'd0;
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
    yang_laser_box_c = 1'b0;
    ln_px          = 12'd0;
    ln_py          = 12'd0;
    ln_sx          = 12'd0;
    ln_sy          = 12'd0;
    ln_ex          = 12'd0;
    ln_ey          = 12'd0;

    // ------------------------------------------------------------------------
    // A. AoE Skill Rings (Pulsing!)
    // ------------------------------------------------------------------------
    for (int a = 0; a < MAX_AOE; a++) begin
      if (!aoe_hit_c && state.aoes[a].active) begin
        ax_v = to_vx(state.aoes[a].x);
        ay_v = to_vy(state.aoes[a].y);
        aoe_d_c = approx_dist(wx_s1, wy_s1, ax_v, ay_v);
        if (aoe_d_c <= {5'd0, state.aoes[a].radius_px} && aoe_d_c + 13'd5 >= {5'd0, state.aoes[a].radius_px}) begin
          aoe_hit_c = 1'b1;
          unique case (state.aoes[a].atype)
            AOE_WANG_RMB_BURN:   aoe_rgb_c = state.frame_seq[2] ? 12'hF81 : 12'hF41;
            AOE_WANG_MMB_HALT:   aoe_rgb_c = state.frame_seq[2] ? 12'h5FF : 12'h1BF;
            AOE_BOSS_SLAM:       aoe_rgb_c = 12'hC3F;
            AOE_VANGUARD_CLEAVE: aoe_rgb_c = 12'hFA2;
            default:             aoe_rgb_c = 12'hFFF;
          endcase
        end
      end
    end

    // ------------------------------------------------------------------------
    // B. Hero Attack / Skill / Shield / Stun Animations (#4a)
    // ------------------------------------------------------------------------
    // Local Hero Fixed Skill-Distance Soft Sky-Blue Range Circle (140 px = exact skill length!)
    self_ring_d_c = oct_dist(wx_s1, wy_s1, self_x_v, self_y_v);
    if (!aoe_hit_c && state.heroes[VIEWER_IDX].alive) begin
      if (self_ring_d_c >= {1'b0, AIM_RING_RADIUS_PX - 12'd1} &&
          self_ring_d_c <= {1'b0, AIM_RING_RADIUS_PX + 12'd1} &&
          ((self_ring_d_c == {1'b0, AIM_RING_RADIUS_PX}) || (wx_s1[0] ^ wy_s1[0]))) begin
        aoe_hit_c = 1'b1;
        aoe_rgb_c = 12'h7BE; // Soft translucent-look light sky blue range ring
      end
    end

    for (int h = 0; h < NUM_HEROES; h++) begin
      hx_v = to_vx(state.heroes[h].x);
      hy_v = to_vy(state.heroes[h].y);
      if (state.heroes[h].alive && ((h == VIEWER_IDX) || state.heroes[h].revealed)) begin
        hfx_d_c = approx_dist(wx_s1, wy_s1, hx_v, hy_v);

        // Shield Aura (glowing cyan ring around 64x64 hero)
        if (!aoe_hit_c && state.heroes[h].shield > 12'd0 && hfx_d_c >= 13'd28 && hfx_d_c <= 13'd31) begin
          aoe_hit_c = 1'b1;
          aoe_rgb_c = 12'h6EF;
        end

        // Stunned spinning stars above 64x64 head
        if (!aoe_hit_c && state.heroes[h].stunned &&
            wy_s1 + 12'd44 >= hy_v && wy_s1 + 12'd40 < hy_v &&
            ((wx_s1 + 12'd12 >= hx_v && wx_s1 <= hx_v + 12'd12) &&
             ((wx_s1[2:0] ^ state.frame_seq[4:2]) < 3'd2))) begin
          aoe_hit_c = 1'b1;
          aoe_rgb_c = 12'hFF3;
        end

        // 1P Wang Attack & Skill Visual Effects (including 3rd-hit primed glow & empowered cleave!)
        if (h == 0 && !aoe_hit_c) begin
          if (state.heroes[0].anim_state == ANIM_AA) begin
            // Directional melee slash arc in front of Wang (flipped properly for 2P view!)
            case (state.heroes[0].facing_dir)
              DIR_N, DIR_NE, DIR_NW: slash_side_c = VIEW_FLIP ? (wy_s1 >= hy_v) : (wy_s1 <= hy_v);
              DIR_S, DIR_SE, DIR_SW: slash_side_c = VIEW_FLIP ? (wy_s1 <= hy_v) : (wy_s1 >= hy_v);
              DIR_E:                 slash_side_c = VIEW_FLIP ? (wx_s1 <= hx_v) : (wx_s1 >= hx_v);
              default:               slash_side_c = VIEW_FLIP ? (wx_s1 >= hx_v) : (wx_s1 <= hx_v);
            endcase
            if (state.heroes[0].respawn_sec[1:0] == 2'd0) begin
              // Empowered 3rd-hit golden fire cleave!
              if (slash_side_c && hfx_d_c >= 13'd28 && hfx_d_c <= 13'd52 &&
                  ((wx_s1[1] ^ wy_s1[1] ^ state.frame_seq[1]) || hfx_d_c >= 13'd45)) begin
                aoe_hit_c = 1'b1;
                aoe_rgb_c = (hfx_d_c >= 13'd45) ? 12'hFF5 : 12'hF81;
              end
            end else if (slash_side_c && hfx_d_c >= 13'd30 && hfx_d_c <= 13'd46 &&
                         ((wx_s1[1] ^ wy_s1[1] ^ state.frame_seq[1]) || hfx_d_c >= 13'd41)) begin
              aoe_hit_c = 1'b1;
              aoe_rgb_c = (hfx_d_c >= 13'd41) ? 12'hFFF : 12'h5EF;
            end
          end else if (state.heroes[0].anim_state == ANIM_LMB_CAST) begin
            // 匯流排衝撞 golden speed shockwave aura + trailing flare
            if (hfx_d_c >= 13'd26 && hfx_d_c <= 13'd38 && ((wx_s1[1] ^ wy_s1[1]) || hfx_d_c >= 13'd33)) begin
              aoe_hit_c = 1'b1;
              aoe_rgb_c = state.frame_seq[1] ? 12'hFD2 : 12'hF81;
            end
          end else if (state.heroes[0].anim_state == ANIM_RMB_CAST) begin
            // 計算機解構 fiery pulse wave
            if (hfx_d_c >= 13'd30 && hfx_d_c <= 13'd38) begin
              aoe_hit_c = 1'b1;
              aoe_rgb_c = 12'hF62;
            end
          end else if (state.heroes[0].anim_state == ANIM_MMB_CAST) begin
            // 停機 dual electric cyan EMP shockwave ring
            if ((hfx_d_c >= 13'd32 && hfx_d_c <= 13'd40) || (hfx_d_c >= 13'd46 && hfx_d_c <= 13'd50 && (wx_s1[1] ^ wy_s1[1]))) begin
              aoe_hit_c = 1'b1;
              aoe_rgb_c = (hfx_d_c >= 13'd46) ? 12'hFFF : 12'h2FF;
            end
          end else if (state.heroes[0].respawn_sec[1:0] == 2'd2 &&
                       hfx_d_c >= 13'd24 && hfx_d_c <= 13'd27 && (wx_s1[1] ^ wy_s1[1] ^ state.frame_seq[2])) begin
            // Primed 3rd-hit golden spark ring warning
            aoe_hit_c = 1'b1;
            aoe_rgb_c = 12'hFD2;
          end
        end

        // 2P Yang Attack, Charge Focus Ring, Reload, Haste & Skill Visual Effects
        if (h == 1 && !aoe_hit_c) begin
          if (state.heroes[1].anim_state == ANIM_LMB_CHARGE) begin
            // Shrinking "死亡綻放" sniper charge focus ring around Yang
            if (hfx_d_c + 13'd2 >= (13'd20 + {8'd0, state.heroes[1].respawn_sec}) &&
                hfx_d_c <= (13'd22 + {8'd0, state.heroes[1].respawn_sec})) begin
              aoe_hit_c = 1'b1;
              aoe_rgb_c = (state.heroes[1].respawn_sec <= 5'd6) ? 12'hFF8 : 12'hF4A;
            end
          end else if (state.heroes[1].anim_state == ANIM_MMB_CAST &&
                       ((hfx_d_c >= 13'd22 && hfx_d_c <= 13'd25) || (hfx_d_c >= 13'd31 && hfx_d_c <= 13'd34))) begin
            // 舜人 dual blink starburst rings
            aoe_hit_c = 1'b1;
            aoe_rgb_c = (hfx_d_c >= 13'd31) ? 12'h6EF : 12'hFFF;
          end else if ((state.heroes[1].anim_state == ANIM_AA || state.heroes[1].anim_state == ANIM_LMB_CAST ||
                        state.heroes[1].anim_state == ANIM_RMB_CAST) &&
                       hfx_d_c >= 13'd24 && hfx_d_c <= 13'd34) begin
            aoe_hit_c = 1'b1;
            aoe_rgb_c = (state.heroes[1].anim_state == ANIM_LMB_CAST) ? ((hfx_d_c >= 13'd30) ? 12'hF3A : 12'h4FF) :
                        (state.heroes[1].anim_state == ANIM_RMB_CAST) ? 12'hD4F : 12'hFF4;
          end else if (state.heroes[1].reloading && hfx_d_c >= 13'd25 && hfx_d_c <= 13'd28 &&
                       ((wx_s1[2] ^ wy_s1[2] ^ state.frame_seq[2]))) begin
            // 排隊理論 rotating amber reload ring
            aoe_hit_c = 1'b1;
            aoe_rgb_c = 12'hFA2;
          end else if (state.heroes[1].hasted && hfx_d_c >= 13'd26 && hfx_d_c <= 13'd30 &&
                       wy_s1 >= hy_v + 12'd8 && (wx_s1[1] ^ state.frame_seq[1])) begin
            // 指數退避 cyan haste speed streaks at feet
            aoe_hit_c = 1'b1;
            aoe_rgb_c = 12'h4FF;
          end
        end
      end
    end

    // Yang LMB "森圖爾特的死亡綻放" Locked 320px Converging Sniper Charge + AoV Aim Arrow
    ychg_active_c   = state.heroes[1].alive && (state.heroes[1].anim_state == ANIM_LMB_CHARGE) &&
                      ((VIEWER_IDX == 1'b1) || state.heroes[1].revealed);
    ychg_rem_c      = state.heroes[1].respawn_sec;
    ychg_rail_w_c   = 10'd7 + {5'd0, ychg_rem_c}; // narrows smoothly from ±34px down to ±8px!
    ychg_dx_s       = $signed({1'b0, wx_s1}) - $signed({1'b0, laser_sx});
    ychg_dy_s       = $signed({1'b0, wy_s1}) - $signed({1'b0, laser_sy});
    ychg_in_box_c   = ychg_active_c && (ychg_dx_s >= -13'sd360 && ychg_dx_s <= 13'sd360) &&
                                       (ychg_dy_s >= -13'sd360 && ychg_dy_s <= 13'sd360);
    ychg_p1_s       = $signed(ychg_dx_s[10:0]) * ychg_ux_r;
    ychg_p2_s       = $signed(ychg_dy_s[10:0]) * ychg_uy_r;
    ychg_p3_s       = $signed(ychg_dx_s[10:0]) * ychg_uy_r;
    ychg_p4_s       = $signed(ychg_dy_s[10:0]) * ychg_ux_r;
    ychg_along_s    = ychg_p1_s + ychg_p2_s;
    ychg_perp_s     = ychg_p3_s - ychg_p4_s;
    ychg_perp_abs_c = (ychg_perp_s < 18'sd0) ? (-ychg_perp_s) : ychg_perp_s;
    ychg_l_px       = ychg_along_s[14:5];
    ychg_p_px       = ychg_perp_abs_c[14:5];
    ychg_rail_d_c   = (ychg_p_px >= ychg_rail_w_c) ? (ychg_p_px - ychg_rail_w_c) : (ychg_rail_w_c - ychg_p_px);

    aim_dx_s       = $signed({1'b0, wx_s1}) - $signed({1'b0, self_x_v});
    aim_dy_s       = $signed({1'b0, wy_s1}) - $signed({1'b0, self_y_v});
    aim_in_box_c   = state.heroes[VIEWER_IDX].alive && (self_ring_d_c <= 13'd144) &&
                     !(VIEWER_IDX == 1'b1 && state.heroes[1].anim_state == ANIM_LMB_CHARGE);
    aim_p1_s       = $signed(aim_dx_s[8:0]) * aim_ux_r;
    aim_p2_s       = $signed(aim_dy_s[8:0]) * aim_uy_r;
    aim_p3_s       = $signed(aim_dx_s[8:0]) * aim_uy_r;
    aim_p4_s       = $signed(aim_dy_s[8:0]) * aim_ux_r;
    aim_along_s    = aim_p1_s + aim_p2_s;
    aim_perp_s     = aim_p3_s - aim_p4_s;
    aim_perp_abs_c = (aim_perp_s < 17'sd0) ? (-aim_perp_s) : aim_perp_s;
    aim_l_px       = aim_along_s[12:5];
    aim_p_px       = aim_perp_abs_c[12:5];

    if (!aoe_hit_c && ychg_in_box_c && ychg_along_s >= 18'sd0 && ychg_l_px >= 10'd14 && ychg_l_px <= 10'd324) begin
      if (ychg_l_px >= 10'd316 && ychg_p_px <= 10'd10) begin
        // Target-lock end crossbar
        aoe_hit_c = 1'b1;
        aoe_rgb_c = 12'hFF6;
      end else if (ychg_l_px <= 10'd320 && ychg_p_px <= 10'd1) begin
        // High-energy laser centerline with racing charge pulses!
        aoe_hit_c = 1'b1;
        if (((ychg_l_px[7:0] - {state.frame_seq[4:0], 2'b0}) & 8'h1F) < 8'd5)
          aoe_rgb_c = 12'hFF9;
        else
          aoe_rgb_c = (ychg_rem_c <= 5'd8) ? 12'hFFF : 12'hF44;
      end else if (ychg_rail_d_c <= 10'd1 && ychg_l_px <= 10'd320) begin
        // Converging crimson/gold outer sniper lock rails
        aoe_hit_c = 1'b1;
        aoe_rgb_c = (ychg_rem_c <= 5'd6) ? 12'hFF8 : 12'hF25;
      end else if (ychg_l_px <= 10'd320 && ychg_p_px <= 10'd7 && (wx_s1[0] ^ wy_s1[0])) begin
        // Translucent kill corridor
        aoe_hit_c = 1'b1;
        aoe_rgb_c = (ychg_rem_c <= 5'd8) ? 12'hD23 : 12'h912;
      end
    end else if (!aoe_hit_c && aim_in_box_c && aim_along_s >= 17'sd0) begin
      if (aim_l_px >= 8'd18 && aim_l_px < 8'd116 && aim_p_px <= 8'd15) begin
        // Shaft corridor: bright cyan edges + glowing center spear + diamond emblem + dithered translucent fill
        aim_dia_dl = (aim_l_px >= 8'd110) ? (aim_l_px - 8'd110) : (8'd110 - aim_l_px);
        if (aim_l_px >= 8'd104 && aim_l_px <= 8'd116 &&
            (aim_dia_dl + aim_p_px) >= 8'd4 && (aim_dia_dl + aim_p_px) <= 8'd6) begin
          aoe_hit_c = 1'b1; aoe_rgb_c = 12'hEFF; // Glowing diamond ornament
        end else if (aim_p_px <= 8'd1 && aim_l_px >= 8'd22) begin
          aoe_hit_c = 1'b1; aoe_rgb_c = 12'hCFF; // Bright center spear beam
        end else if (aim_p_px >= 8'd14 || aim_l_px == 8'd18) begin
          aoe_hit_c = 1'b1; aoe_rgb_c = 12'h6DF; // Bright sky-blue corridor edge
        end else if (wx_s1[0] ^ wy_s1[0]) begin
          aoe_hit_c = 1'b1; aoe_rgb_c = 12'h38C; // Semi-transparent aqua corridor fill
        end
      end else if (aim_l_px >= 8'd116 && aim_l_px <= 8'd140) begin
        // Flared pointed arrowhead terminating cleanly at the 140 px range ring!
        aim_tip_rem = 8'd140 - aim_l_px;
        aim_tip_w   = aim_tip_rem - (aim_tip_rem >> 2); // 18 px at base -> 0 px at tip
        if (aim_p_px <= aim_tip_w) begin
          if (aim_p_px <= 8'd1 && aim_l_px <= 8'd134) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'hEFF; // Center spear tip
          end else if ((aim_p_px + 8'd2 >= aim_tip_w) || (aim_l_px <= 8'd117 && aim_p_px >= 8'd13)) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'h9FF; // Bright glowing arrowhead outline
          end else if (wx_s1[0] ^ wy_s1[0]) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'h5BE; // Semi-transparent arrowhead fill
          end
        end
      end
    end

    // ------------------------------------------------------------------------
    // Priority 1: 8 Projectiles (shared directional beam projector for Yang LMB/RMB!)
    // ------------------------------------------------------------------------
    for (int p = 0; p < MAX_PROJECTILES; p++) begin
      px_v = to_vx(state.projs[p].x);
      py_v = to_vy(state.projs[p].y);
      pbeam_adx_c = (wx_s1 >= px_v) ? (wx_s1 - px_v) : (px_v - wx_s1);
      pbeam_ady_c = (wy_s1 >= py_v) ? (wy_s1 - py_v) : (py_v - wy_s1);
      if (state.projs[p].active) begin
        if (state.projs[p].ptype == PROJ_YANG_LMB && !pbeam_hit_c &&
            pbeam_adx_c <= 13'd44 && pbeam_ady_c <= 13'd44) begin
          pbeam_hit_c    = 1'b1;
          pbeam_is_lmb_c = 1'b1;
          pbeam_dx_s     = $signed({1'b0, wx_s1}) - $signed({1'b0, px_v});
          pbeam_dy_s     = $signed({1'b0, wy_s1}) - $signed({1'b0, py_v});
          pbeam_dir_c    = VIEW_FLIP ? (state.projs[p].dir_angle ^ 5'd16) : state.projs[p].dir_angle;
        end else if (state.projs[p].ptype == PROJ_YANG_RMB && !pbeam_hit_c &&
                     pbeam_adx_c <= 13'd24 && pbeam_ady_c <= 13'd24) begin
          pbeam_hit_c    = 1'b1;
          pbeam_is_lmb_c = 1'b0;
          pbeam_dx_s     = $signed({1'b0, wx_s1}) - $signed({1'b0, px_v});
          pbeam_dy_s     = $signed({1'b0, wy_s1}) - $signed({1'b0, py_v});
          pbeam_dir_c    = VIEW_FLIP ? (state.projs[p].dir_angle ^ 5'd16) : state.projs[p].dir_angle;
        end else if (!spr_hit_c && pbeam_adx_c <= 13'd8 && pbeam_ady_c <= 13'd8 &&
                     wx_s1 + 12'd8 >= px_v && wx_s1 < px_v + 12'd8 &&
                     wy_s1 + 12'd8 >= py_v && wy_s1 < py_v + 12'd8) begin
          if (state.projs[p].ptype == PROJ_TOWER) begin
            if (!aoe_hit_c && in_range(wx_s1, wy_s1, px_v, py_v, 12'd6)) begin
              aoe_hit_c = 1'b1;
              aoe_rgb_c = in_range(wx_s1, wy_s1, px_v, py_v, 12'd3) ? 12'hFFF :
                          ((state.projs[p].owner_team == TEAM_1P) ? 12'h3AF : 12'hF42);
            end
          end else if (state.projs[p].ptype != PROJ_YANG_LMB && state.projs[p].ptype != PROJ_YANG_RMB) begin
            spr_hit_c  = 1'b1;
            spr_mode_c = 2'd2;
            spr_slot_c = 5'd1; // Procedural Projectile
            spr_pal_c  = 3'd0;
            spr_tint_c = 2'd0;
            spr_px_x_c = {2'd0, wx_s1[3:0] + 4'd8 - px_v[3:0]};
            spr_px_y_c = {2'd0, wy_s1[3:0] + 4'd8 - py_v[3:0]};
            spr_team_c = state.projs[p].owner_team;
          end
        end
      end
    end

    // Single shared directional projector outside loop (zero LUT duplication!)
    if (pbeam_hit_c) begin
      pbeam_ux_s       = dir32_cos_q5(pbeam_dir_c);
      pbeam_uy_s       = dir32_sin_q5(pbeam_dir_c);
      pbeam_along_s    = (pbeam_dx_s * pbeam_ux_s) + (pbeam_dy_s * pbeam_uy_s);
      pbeam_perp_s     = (pbeam_dx_s * pbeam_uy_s) - (pbeam_dy_s * pbeam_ux_s);
      pbeam_perp_abs_c = (pbeam_perp_s < 14'sd0) ? (-pbeam_perp_s) : pbeam_perp_s;
      pbeam_l_px       = pbeam_along_s[13:5];
      pbeam_p_px       = pbeam_perp_abs_c[12:5];
      if (pbeam_is_lmb_c) begin
        // 死亡綻放 piercing sniper beam (~54 px long x 14 px wide, blazing white-cyan-magenta!)
        if (pbeam_l_px >= -9'sd42 && pbeam_l_px <= 9'sd12 && pbeam_p_px <= 8'd7) begin
          if (pbeam_l_px >= -9'sd28 && pbeam_l_px <= 9'sd10 && pbeam_p_px <= 8'd2) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'hFFF;
          end else if (pbeam_l_px >= -9'sd36 && pbeam_p_px <= 8'd5) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'h4FF;
          end else if (pbeam_l_px >= -9'sd30 || (wx_s1[0] ^ wy_s1[0])) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'hF3A;
          end
        end
      end else begin
        // 指數退避 violet slow-dart (24 px x 10 px)
        if (pbeam_l_px >= -9'sd16 && pbeam_l_px <= 9'sd8 && pbeam_p_px <= 8'd5) begin
          if (pbeam_l_px >= -9'sd8 && pbeam_l_px <= 9'sd6 && pbeam_p_px <= 8'd1) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'hFFF;
          end else if (pbeam_l_px >= -9'sd10 && pbeam_p_px <= 8'd4) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'hD4F;
          end else if (wx_s1[0] ^ wy_s1[0]) begin
            aoe_hit_c = 1'b1; aoe_rgb_c = 12'h82F;
          end
        end
      end
    end

    // ------------------------------------------------------------------------
    // Priority 2: 2 Heroes (64x64 8b BRAM + Exact HP/MaxHP Bar + Level Badge)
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
          hpbar_rgb_c = (state.heroes[h].hp > 14'd0 && hbx_c[4:1] <= h_hp_q4_r[h]) ?
                        ((h == VIEWER_IDX) ? 12'h2E4 : 12'hF33) : 12'h222;
          if (state.heroes[h].shield > 12'd0 && hbx_c[4:1] >= 4'd13) hpbar_rgb_c = 12'hEEF;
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
    // Priority 3: 16 Minions (32x32 12-bit Direct RGB444 BRAM + HP Bar)
    // ------------------------------------------------------------------------
    for (int m = 0; m < MAX_MINIONS; m++) begin
      mx_v = to_vx(state.minions[m].x);
      my_v = to_vy(state.minions[m].y);
      if (state.minions[m].active) begin
        if (!hpbar_hit_c &&
            wx_s1 + 12'd16 >= mx_v && wx_s1 < mx_v + 12'd16 &&
            wy_s1 + 12'd20 >= my_v && wy_s1 + 12'd17 < my_v) begin
          mbx_c       = wx_s1 + 12'd16 - mx_v; // 0..31
          hpbar_hit_c = 1'b1;
          hpbar_rgb_c = state.minions[m].knocked_up ? 12'hFF3 :
                        (state.minions[m].hp > 12'd0 && mbx_c[4:1] <= state.minions[m].hp_ratio_q4) ?
                        ((state.minions[m].team == VIEWER_TEAM) ? 12'h3DF : 12'hF43) : 12'h222;
        end
        if (!spr_hit_c &&
            wx_s1 + 12'd16 >= mx_v && wx_s1 < mx_v + 12'd16 &&
            wy_s1 + 12'd16 >= my_v && wy_s1 < my_v + 12'd16) begin
          mr_x_c = wx_s1 + 12'd16 - mx_v;
          mr_y_c = wy_s1 + 12'd16 - my_v;
          vdir_c = VIEW_FLIP ? (state.minions[m].facing_dir ^ 3'd4) : state.minions[m].facing_dir;
          spr_hit_c  = 1'b1;
          spr_mode_c = 2'd1; // 12-bit direct RGB444 minion BRAM
          spr_slot_c = {2'd0,
                        (state.minions[m].team == TEAM_2P),
                        (state.minions[m].mtype == MINION_MELEE)  ? {1'b0, state.frame_seq[3]} :
                        (state.minions[m].mtype == MINION_RANGED) ? 2'd2 : 2'd3};
          spr_pal_c  = 3'd0;
          spr_tint_c = 2'd0;
          spr_px_x_c = {1'b0, (vdir_c == DIR_W || vdir_c == DIR_NW || vdir_c == DIR_SW) ? (5'd31 - mr_x_c) : mr_x_c};
          spr_px_y_c = {1'b0, mr_y_c};
          spr_team_c = state.minions[m].team;
        end
      end
    end

    // ------------------------------------------------------------------------
    // Priority 4: Boss (64x64, visually shifted UP 12px in Caesar Pool) & Vanguard
    // ------------------------------------------------------------------------
    by_draw_c = (by_v >= 12'd12) ? (by_v - 12'd12) : 12'd0;
    if (!spr_hit_c && state.boss.alive &&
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
    if (!hpbar_hit_c && state.boss.alive &&
        wx_s1 + 12'd16 >= bx_v && wx_s1 < bx_v + 12'd16 &&
        wy_s1 + 12'd38 >= by_draw_c && wy_s1 + 12'd34 < by_draw_c) begin
      hbx_c       = {1'b0, wx_s1[4:0] + 5'd16 - bx_v[4:0]};
      hpbar_hit_c = 1'b1;
      hpbar_rgb_c = (state.boss.hp > 14'd0 && hbx_c[4:1] <= state.boss.hp_ratio_q4) ? 12'hB3F : 12'h222;
    end
    if (!spr_hit_c && state.vanguard.active &&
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
    if (!hpbar_hit_c && state.vanguard.active &&
        wx_s1 + 12'd16 >= vx_v && wx_s1 < vx_v + 12'd16 &&
        wy_s1 + 12'd38 >= vy_v && wy_s1 + 12'd34 < vy_v) begin
      hbx_c       = {1'b0, wx_s1[4:0] + 5'd16 - vx_v[4:0]};
      hpbar_hit_c = 1'b1;
      hpbar_rgb_c = (state.vanguard.hp > 14'd0 && hbx_c[4:1] <= state.vanguard.hp_ratio_q4) ?
                    ((state.vanguard.team == VIEWER_TEAM) ? 12'h3BF : 12'hF83) : 12'h222;
    end

    // ------------------------------------------------------------------------
    // Priority 5: 4 高為元 Towers (64x64 8b BRAM + Exact HP/MaxHP Bar!)
    // ------------------------------------------------------------------------
    for (int t = 0; t < NUM_TOWERS; t++) begin
      tx_v = to_vx(TOWER_X[t]);
      ty_v = to_vy(TOWER_Y[t]);
      if (state.towers[t].alive) begin
        if (!hpbar_hit_c &&
            wx_s1 + 12'd16 >= tx_v && wx_s1 < tx_v + 12'd16 &&
            wy_s1 + 12'd38 >= ty_v && wy_s1 + 12'd34 < ty_v) begin
          hbx_c       = {1'b0, wx_s1[4:0] + 5'd16 - tx_v[4:0]};
          hpbar_hit_c = 1'b1;
          hpbar_rgb_c = (state.towers[t].hp_div2 > 12'd0 && hbx_c[4:1] <= t_hp_q4_r[t]) ?
                        ((t < 2) ? 12'h39F : 12'hF44) : 12'h222;
        end
        if (!spr_hit_c &&
            wx_s1 + 12'd32 >= tx_v && wx_s1 < tx_v + 12'd32 &&
            wy_s1 + 12'd32 >= ty_v && wy_s1 < ty_v + 12'd32) begin
          hx_c       = wx_s1 + 12'd32 - tx_v;
          hy_c       = wy_s1 + 12'd32 - ty_v;
          spr_hit_c  = 1'b1;
          spr_mode_c = 2'd0;
          spr_slot_c = (state.towers[t].ramp_stack > 2'd0 || (!state.towers[t].no_minion_dr && state.frame_seq[4])) ? 5'd19 : 5'd18;
          spr_pal_c  = 3'd2;
          spr_tint_c = 2'd0;
          spr_px_x_c = hx_c;
          spr_px_y_c = hy_c;
          spr_team_c = (t < 2) ? TEAM_1P : TEAM_2P;
        end
      end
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
          spr_slot_c = {2'd0, (state.nexus_hp[n] <= 12'd750), nex_ry_c[6], nex_rx_c[6]};
          spr_pal_c  = 3'd4;
          spr_tint_c = 2'd0;
          spr_px_x_c = nex_rx_c[5:0];
          spr_px_y_c = nex_ry_c[5:0];
          spr_team_c = (n == 0) ? TEAM_1P : TEAM_2P;
        end
      end
    end

    // ------------------------------------------------------------------------
    // D. Floating Small Red Damage Numbers (-NNN) Beside Hit Units (#4b)
    // ------------------------------------------------------------------------
    for (int k = 0; k < MAX_DMG_POPUPS; k++) begin
      if (!g_is_pop_c && state.dmg_popups[k].active) begin
        pop_x_v  = to_vx(state.dmg_popups[k].x);
        pop_y_v  = to_vy(state.dmg_popups[k].y);
        pop_bx_c = pop_x_v + 12'd10;
        pop_by_c = (pop_y_v > (12'd18 + {8'd0, state.dmg_popups[k].age, 1'b0})) ?
                   (pop_y_v - 12'd18 - {8'd0, state.dmg_popups[k].age, 1'b0}) : 12'd0;
        if (wx_s1 >= pop_bx_c && wx_s1 < pop_bx_c + 12'd20 &&
            wy_s1 >= pop_by_c && wy_s1 < pop_by_c + 12'd5) begin
          pop_rx_c   = wx_s1 - pop_bx_c; // 0..19 (5 chars * 4 px)
          pop_ry_c   = wy_s1 - pop_by_c; // 0..4
          pop_ci_c   = pop_rx_c[4:2];    // 0..4
          pop_bcd_c  = pop_bcd_r[k];
          pop_has3_c = (pop_bcd_c[15:12] != 4'd0);
          pop_has2_c = pop_has3_c || (pop_bcd_c[11:8] != 4'd0);
          pop_has1_c = pop_has2_c || (pop_bcd_c[7:4]  != 4'd0);

          case (pop_ci_c)
            3'd0: pop_ch_c = CH_MINUS;
            3'd1: pop_ch_c = pop_has3_c ? {1'b0, pop_bcd_c[15:12]} : CH_SPACE;
            3'd2: pop_ch_c = pop_has2_c ? {1'b0, pop_bcd_c[11:8]}  : CH_SPACE;
            3'd3: pop_ch_c = pop_has1_c ? {1'b0, pop_bcd_c[7:4]}   : CH_SPACE;
            default: pop_ch_c = {1'b0, pop_bcd_c[3:0]};
          endcase

          if (pop_rx_c[1:0] < 2'd3 && pop_ch_c != CH_SPACE) begin
            g_req_c    = 1'b1;
            g_is_pop_c = 1'b1;
            g_ch_c     = pop_ch_c;
            g_row_c    = pop_ry_c[2:0];
            g_col_c    = pop_rx_c[1:0];
            g_fg_c     = 12'hF22;
          end
        end
      end
    end

    // ------------------------------------------------------------------------
    // E. Blind Mask & Animated Pulsing Crosshair Cursor (#5)
    // ------------------------------------------------------------------------
    blind_c = state.heroes[VIEWER_IDX].blinded &&
              (approx_dist(wx_s1, wy_s1, self_x_v, self_y_v) > WANG_MMB_VISION_PX);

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
          hud_rgb_c = (thud_c.hp > 14'd0 && t_bar_q_c <= thud_c.hp_q4) ?
                      ((thud_c.kind == TGT_BOSS) ? 12'hB3F : 12'hF33) : 12'h311;
        end
        // 4. Exact "ACTUAL/MAX" Digits right next to HP bar (x = 183..270 -> 11 chars * 8 px)
        else if (tx_rel_c >= 9'd183 && tx_rel_c < 9'd271 && ty_rel_c >= 5'd4 && ty_rel_c < 5'd14) begin
          t_char_slot_c = (tx_rel_c - 9'd183) >> 3; // 0..10 (5 HP + '/' + 5 MAX)
          t_col_c       = ((tx_rel_c - 9'd183) & 9'd7) >> 1;
          t_row_c       = (ty_rel_c - 5'd4) >> 1;
          t_ch_c        = CH_SPACE;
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
          if (t_col_c < 2'd3) begin
            g_req_c = 1'b1; g_is_hud_c = 1'b1; g_is_pop_c = 1'b0;
            g_ch_c  = t_ch_c; g_row_c = t_row_c; g_col_c = t_col_c; g_fg_c = 12'hFFF;
          end
        end
      end
    end else if (vc_s1 >= 10'd23 && vc_s1 <= 10'd120 && hc_s1 >= 10'd7 && hc_s1 <= 10'd72) begin
      // Top-Left Vision-Aware Minimap Display (reads pre-composed VBlank BRAM + Port B terrain!)
      hud_hit_c = 1'b1;
      if (hc_s1 == 10'd7 || hc_s1 == 10'd72 || vc_s1 == 10'd23 || vc_s1 == 10'd120) begin
        hud_rgb_c = 12'h789;
      end else begin
        mm_x_c         = hc_s1 - 10'd8;  // 0..63
        mm_y_c         = vc_s1 - 10'd24; // 0..95
        mm_xw_c        = VIEW_FLIP ? (6'd63 - mm_x_c) : mm_x_c;
        mm_yw_c        = VIEW_FLIP ? (7'd95 - mm_y_c) : mm_y_c;
        mm_same_bush_c = state.heroes[VIEWER_IDX].alive &&
                         (state.heroes[VIEWER_IDX].bush_id != 3'd0) &&
                         (mm_tile_s1 == T_BUSH) &&
                         (calc_bush_id(T_BUSH, mm_xw_c, mm_yw_c) == state.heroes[VIEWER_IDX].bush_id);
        mm_vis_c       = mm_fb_s1[3] && ((mm_tile_s1 != T_BUSH) || mm_same_bush_c);

        // Priority: Allied/Enemy Hero > Both Teams Alive Towers/Nexus > Boss/Minions > Real Terrain
        if (mm_fb_s1[2:0] == 3'd1) begin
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
    end else if (vc_s1 >= 10'd448) begin
      hud_hit_c = 1'b1;
      hud_rgb_c = 12'h112;
      if (vc_s1 == 10'd448 || vc_s1 == 10'd449) begin
        if (state.heroes[VIEWER_IDX].stunned)      hud_rgb_c = 12'hFE2;
        else if (state.heroes[VIEWER_IDX].fragile) hud_rgb_c = 12'hE3C;
        else if (state.heroes[VIEWER_IDX].slowed)  hud_rgb_c = 12'h3DF;
        else                                       hud_rgb_c = 12'h334;
      end else if (hc_s1 >= 10'd16 && hc_s1 < 10'd272 && vc_s1 >= 10'd454 && vc_s1 < 10'd466) begin
        bar_q_c = (hc_s1 - 10'd16) >> 4;
        if (state.heroes[VIEWER_IDX].shield > 12'd0 && bar_q_c >= 4'd14)
          hud_rgb_c = 12'hEEF;
        else
          hud_rgb_c = (bar_q_c <= h_hp_q4_r[VIEWER_IDX] && state.heroes[VIEWER_IDX].hp > 14'd0) ? 12'h2D4 : 12'h311;
      end else if (hc_s1 >= 10'd16 && hc_s1 < 10'd272 && vc_s1 >= 10'd469 && vc_s1 < 10'd475) begin
        bar_q_c   = (hc_s1 - 10'd16) >> 4;
        hud_rgb_c = (bar_q_c <= state.heroes[VIEWER_IDX].exp_ratio_q4) ? 12'h4AF : 12'h223;
      end else if (vc_s1 >= 10'd454 && vc_s1 < 10'd474) begin
        if (hc_s1 >= 10'd292 && hc_s1 < 10'd316)
          hud_rgb_c = state.heroes[VIEWER_IDX].skill_ready_mask[0] ? 12'h2F6 : 12'h444;
        else if (hc_s1 >= 10'd326 && hc_s1 < 10'd350)
          hud_rgb_c = state.heroes[VIEWER_IDX].skill_ready_mask[1] ? 12'h2DF : 12'h444;
        else if (hc_s1 >= 10'd360 && hc_s1 < 10'd384)
          hud_rgb_c = state.heroes[VIEWER_IDX].skill_ready_mask[2] ? 12'hFD2 : 12'h444;
        else if (VIEWER_IDX == 1'b1 && hc_s1 >= 10'd404 && hc_s1 < 10'd452) begin
          rel_x_c = hc_s1 - 10'd404; // 6 pips * 8 px (zero divider!)
          pip_c   = rel_x_c[5:3];
          if (rel_x_c[2:0] < 3'd6)
            hud_rgb_c = (pip_c < state.heroes[1].ammo) ? 12'hFD2 : (state.heroes[1].reloading ? 12'hF42 : 12'h333);
        end else if (hc_s1 >= 10'd476 && hc_s1 < 10'd508 && vc_s1 >= 10'd459 && vc_s1 < 10'd469) begin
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
                 vc_s1 >= 10'd228 && vc_s1 < 10'd252 && hc_s1 >= 10'd220 && hc_s1 < 10'd420) begin
      rx_c      = hc_s1 - 10'd220;
      hud_hit_c = 1'b1;
      hud_rgb_c = (rx_c < ({5'd0, state.heroes[VIEWER_IDX].respawn_sec} * 10'd10)) ? 12'hD33 : 12'h211;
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
  logic [12:0] i_sp_ring_d1_c, i_sp_ring_d2_c;
  logic [11:0] i_sp_r_rad_c;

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

  // Expanding spawn teleport ring overlay during double-flash intro finale!
  assign i_sp_ring_d1_c = approx_dist(wx_s1, wy_s1, to_vx(HERO_1P_SPAWN_X), to_vy(HERO_1P_SPAWN_Y));
  assign i_sp_ring_d2_c = approx_dist(wx_s1, wy_s1, to_vx(HERO_2P_SPAWN_X), to_vy(HERO_2P_SPAWN_Y));
  assign i_sp_r_rad_c   = {4'd0, spawn_cnt_s1, 1'b0}; // grows 2 px/frame

  // Register Stage 2 results (aligned with u_spr_rom Stage A S1->S2 & u_intro_txt S2)
  logic        spr_hit_s2, spr_stealth_s2;
  logic        hpbar_hit_s2, aoe_hit_s2, blind_s2, cursor_s2, hud_hit_s2, pop_hit_s2;
  logic [11:0] hpbar_rgb_s2, aoe_rgb_s2, hud_rgb_s2, pop_rgb_s2;
  logic        intro_ui_s2, spawn_flash_s2;
  logic [6:0]  spawn_cnt_s2;
  logic [11:0] i_bg_rgb_s2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      spr_hit_s2     <= 1'b0;
      spr_stealth_s2 <= 1'b0;
      hpbar_hit_s2   <= 1'b0;
      hpbar_rgb_s2   <= 12'h000;
      aoe_hit_s2     <= 1'b0;
      aoe_rgb_s2     <= 12'h000;
      blind_s2       <= 1'b0;
      cursor_s2      <= 1'b0;
      hud_hit_s2     <= 1'b0;
      hud_rgb_s2     <= 12'h000;
      pop_hit_s2     <= 1'b0;
      pop_rgb_s2     <= 12'hF22;
      intro_ui_s2    <= 1'b0;
      spawn_flash_s2 <= 1'b0;
      spawn_cnt_s2   <= 7'd0;
      i_bg_rgb_s2    <= 12'h000;
    end else if (pix_en) begin
      spr_hit_s2     <= intro_ui_s1 ? i_spr_hit_c : spr_hit_c;
      spr_stealth_s2 <= intro_ui_s1 ? 1'b0        : spr_stealth_c;
      hpbar_hit_s2   <= hpbar_hit_c;
      hpbar_rgb_s2   <= hpbar_rgb_c;
      if (spawn_flash_s1 && ((i_sp_ring_d1_c >= {1'b0, i_sp_r_rad_c} && i_sp_ring_d1_c <= {1'b0, i_sp_r_rad_c} + 13'd4) ||
                             (i_sp_ring_d2_c >= {1'b0, i_sp_r_rad_c} && i_sp_ring_d2_c <= {1'b0, i_sp_r_rad_c} + 13'd4))) begin
        aoe_hit_s2   <= 1'b1;
        aoe_rgb_s2   <= spawn_cnt_s1[4] ? 12'hFF6 : 12'h4FF;
      end else begin
        aoe_hit_s2   <= aoe_hit_c;
        aoe_rgb_s2   <= aoe_rgb_c;
      end
      blind_s2       <= blind_c;
      cursor_s2      <= cursor_c;
      hud_hit_s2     <= hud_hit_c;
      hud_rgb_s2     <= hud_rgb_c;
      pop_hit_s2     <= pop_hit_c;
      pop_rgb_s2     <= pop_rgb_c;
      intro_ui_s2    <= intro_ui_s1;
      spawn_flash_s2 <= spawn_flash_s1;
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
  logic        ovr_top_use_s3, aoe_hit_s3, spr_hit_s3, spr_stealth_s3;
  logic [11:0] ovr_top_rgb_s3, aoe_rgb_s3;
  logic        intro_ui_s3, cursor_s3, spawn_flash_s3;
  logic [6:0]  spawn_cnt_s3;
  logic [11:0] i_bg_rgb_s3;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ovr_top_use_s3 <= 1'b0;
      ovr_top_rgb_s3 <= 12'h000;
      aoe_hit_s3     <= 1'b0;
      aoe_rgb_s3     <= 12'h000;
      spr_hit_s3     <= 1'b0;
      spr_stealth_s3 <= 1'b0;
      intro_ui_s3    <= 1'b0;
      cursor_s3      <= 1'b0;
      spawn_flash_s3 <= 1'b0;
      spawn_cnt_s3   <= 7'd0;
      i_bg_rgb_s3    <= 12'h000;
    end else if (pix_en) begin
      if (cursor_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= 12'hFF4;
      end else if (hud_hit_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= hud_rgb_s2;
      end else if (blind_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= 12'h000;
      end else if (pop_hit_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= pop_rgb_s2;
      end else if (hpbar_hit_s2) begin
        ovr_top_use_s3 <= 1'b1; ovr_top_rgb_s3 <= hpbar_rgb_s2;
      end else begin
        ovr_top_use_s3 <= 1'b0; ovr_top_rgb_s3 <= 12'h000;
      end
      aoe_hit_s3     <= aoe_hit_s2;
      aoe_rgb_s3     <= aoe_rgb_s2;
      spr_hit_s3     <= spr_hit_s2;
      spr_stealth_s3 <= spr_stealth_s2;
      intro_ui_s3    <= intro_ui_s2;
      cursor_s3      <= cursor_s2;
      spawn_flash_s3 <= spawn_flash_s2;
      spawn_cnt_s3   <= spawn_cnt_s2;
      i_bg_rgb_s3    <= i_bg_rgb_s2;
    end
  end

  logic [11:0] spr_rgb_eff_s3, base_rgb_s3, final_rgb;
  logic [4:0]  fl_r_c, fl_g_c, fl_b_c, fl_ar_c, fl_ag_c, fl_ab_c;

  always_comb begin
    spr_rgb_eff_s3 = spr_stealth_s3 ? {1'b0, spr_rgb_s3[11:9], 1'b0, spr_rgb_s3[7:5], spr_rgb_s3[3:0]} : spr_rgb_s3;
    if (intro_ui_s3) begin
      base_rgb_s3 = cursor_s3 ? 12'hFF4 :
                    it_op_s3  ? it_rgb_s3 :
                    (spr_hit_s3 && spr_opaque_s3) ? spr_rgb_s3 : i_bg_rgb_s3;
    end else begin
      base_rgb_s3 = ovr_top_use_s3 ? ovr_top_rgb_s3 :
                    (spr_hit_s3 && spr_opaque_s3) ? spr_rgb_eff_s3 :
                    aoe_hit_s3 ? aoe_rgb_s3 : bg_rgb_s3;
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
    end else begin
      vga_r     <= final_rgb[11:8];
      vga_g     <= final_rgb[7:4];
      vga_b     <= final_rgb[3:0];
      vga_hsync <= hs_s3;
      vga_vsync <= vs_s3;
    end
  end

endmodule : vga_renderer
