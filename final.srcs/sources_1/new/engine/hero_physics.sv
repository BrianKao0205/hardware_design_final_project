// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : hero_physics
// File    : final.srcs/sources_1/new/engine/hero_physics.sv
// Author  : 高全懋 (Group 13)
// Desc    : Combinational hero kinematics & map_tiles.mem terrain resolution.
//           Computes candidate positions & tile addresses for game_engine's
//           shared dual-port map_tile_rom BRAM, then applies sliding rock
//           collision, backhop/blink stone-crossing, 7-bush ID, and fountain.
// ============================================================================
`timescale 1ns / 1ps

module hero_physics (
  input  game_pkg::hero_state_t   hero_in,
  input  game_pkg::player_input_t p_in,
  input  logic                    dash_active,
  input  logic [4:0]              dash_dir32,
  input  logic                    backhop_pulse,
  input  logic [4:0]              backhop_dir32,
  input  logic                    blink_pulse,
  input  logic [4:0]              blink_dir32,
  output logic [14:0]             addr_xy,
  output logic [14:0]             addr_xonly,
  output logic [14:0]             addr_yonly,
  output logic [14:0]             addr_mid,
  input  logic [3:0]              tile_xy,
  input  logic [3:0]              tile_xonly,
  input  logic [3:0]              tile_yonly,
  input  logic [3:0]              tile_mid,
  input  logic                    obs_blk_xy,
  input  logic                    obs_blk_xonly,
  input  logic                    obs_blk_yonly,
  input  logic                    obs_blk_mid,
  input  logic                    wall_blk_xy    = 1'b0,
  input  logic                    wall_blk_xonly = 1'b0,
  input  logic                    wall_blk_yonly = 1'b0,
  input  logic                    wall_blk_mid   = 1'b0,
  output game_pkg::px_t           try_x_out,
  output game_pkg::px_t           try_y_out,
  output game_pkg::px_t           mid_x_out,
  output game_pkg::px_t           mid_y_out,
  output game_pkg::fp_px_t        next_x_fp,
  output game_pkg::fp_px_t        next_y_fp,
  output game_pkg::dir8_e         next_facing,
  output logic [2:0]              next_bush_id,
  output logic                    in_own_fountain,
  output logic                    hit_wall
);
  import game_pkg::*;

  function automatic logic is_walkable(input logic [3:0] tid);
    return ~TILE_BLOCKED[tid];
  endfunction

  fp_px_t             base_spd_fp, eff_spd_fp;
  logic signed [16:0] cand_x_fp, cand_y_fp;
  logic signed [6:0]  dash_cos_s, dash_sin_s;
  logic signed [16:0] dash_cos17_s, dash_sin17_s;
  px_t                cur_x, cur_y, try_x, try_y, mid_x, mid_y;
  logic [3:0]         final_tid;
  logic               ok_xy, ok_xonly, ok_yonly, ok_mid;

  always_comb begin
    cur_x = fp_to_px(hero_in.x_fp);
    cur_y = fp_to_px(hero_in.y_fp);

    base_spd_fp = (hero_in.hero_id == HERO_WANG) ? WANG_SPD_FP : YANG_SPD_FP;
    eff_spd_fp  = base_spd_fp;

    // Apply haste (+15% or +30%)
    if (hero_in.haste_timer > 12'd0) begin
      if (hero_in.haste_pct >= 6'd30)
        eff_spd_fp = eff_spd_fp + (eff_spd_fp >> 2) + (eff_spd_fp >> 4);
      else
        eff_spd_fp = eff_spd_fp + (eff_spd_fp >> 3) + (eff_spd_fp >> 5);
    end

    // Apply slow (20%, 30%, 50%)
    if (hero_in.slow_timer > 12'd0) begin
      if (hero_in.slow_pct >= 7'd50)
        eff_spd_fp = eff_spd_fp >> 1;
      else if (hero_in.slow_pct >= 7'd30)
        eff_spd_fp = eff_spd_fp - (eff_spd_fp >> 2) - (eff_spd_fp >> 4);
      else
        eff_spd_fp = eff_spd_fp - (eff_spd_fp >> 2) + (eff_spd_fp >> 4);
    end

    // Diagonal normalization (~0.707x = 11/16)
    if (p_in.move_dx != 2'sd0 && p_in.move_dy != 2'sd0) begin
      eff_spd_fp = (eff_spd_fp >> 1) + (eff_spd_fp >> 3) + (eff_spd_fp >> 4);
    end

    cand_x_fp    = $signed({1'b0, hero_in.x_fp});
    cand_y_fp    = $signed({1'b0, hero_in.y_fp});
    dash_cos_s   = dir32_cos_q5(dash_dir32);
    dash_sin_s   = dir32_sin_q5(dash_dir32);
    dash_cos17_s = {{10{dash_cos_s[6]}}, dash_cos_s};
    dash_sin17_s = {{10{dash_sin_s[6]}}, dash_sin_s};

    if (!hero_in.alive) begin
      cand_x_fp = $signed({1'b0, hero_in.x_fp});
      cand_y_fp = $signed({1'b0, hero_in.y_fp});
    end else if (blink_pulse) begin
      cand_x_fp = $signed({1'b0, hero_in.x_fp}) + ($signed(17'sd80) * $signed(dir32_cos_q5(blink_dir32)));
      cand_y_fp = $signed({1'b0, hero_in.y_fp}) + ($signed(17'sd80) * $signed(dir32_sin_q5(blink_dir32)));
    end else if (backhop_pulse) begin
      cand_x_fp = $signed({1'b0, hero_in.x_fp}) + ($signed(17'sd70) * $signed(dir32_cos_q5(backhop_dir32)));
      cand_y_fp = $signed({1'b0, hero_in.y_fp}) + ($signed(17'sd70) * $signed(dir32_sin_q5(backhop_dir32)));
    end else if (dash_active) begin
      cand_x_fp = $signed({1'b0, hero_in.x_fp}) + ((dash_cos17_s <<< 2) + dash_cos17_s);
      cand_y_fp = $signed({1'b0, hero_in.y_fp}) + ((dash_sin17_s <<< 2) + dash_sin17_s);
    end else if (hero_in.stun_timer == 12'd0 && hero_in.anim_state != ANIM_LMB_CHARGE) begin
      if (p_in.move_dx > 0)      cand_x_fp = $signed({1'b0, hero_in.x_fp}) + $signed({1'b0, eff_spd_fp});
      else if (p_in.move_dx < 0) cand_x_fp = $signed({1'b0, hero_in.x_fp}) - $signed({1'b0, eff_spd_fp});

      if (p_in.move_dy > 0)      cand_y_fp = $signed({1'b0, hero_in.y_fp}) + $signed({1'b0, eff_spd_fp});
      else if (p_in.move_dy < 0) cand_y_fp = $signed({1'b0, hero_in.y_fp}) - $signed({1'b0, eff_spd_fp});
    end

    // Clamp to valid 1024x1536 map bounds
    if (cand_x_fp < $signed({1'b0, px_to_fp(12'd64)}))       cand_x_fp = $signed({1'b0, px_to_fp(12'd64)});
    else if (cand_x_fp > $signed({1'b0, px_to_fp(12'd992)})) cand_x_fp = $signed({1'b0, px_to_fp(12'd992)});

    if (cand_y_fp < $signed({1'b0, px_to_fp(12'd32)}))       cand_y_fp = $signed({1'b0, px_to_fp(12'd32)});
    else if (cand_y_fp > $signed({1'b0, px_to_fp(12'd1504)})) cand_y_fp = $signed({1'b0, px_to_fp(12'd1504)});

    try_x = cand_x_fp[15:FP_SHIFT];
    try_y = cand_y_fp[15:FP_SHIFT];
    mid_x = (cur_x + try_x) >> 1;
    mid_y = (cur_y + try_y) >> 1;
    try_x_out = try_x;
    try_y_out = try_y;
    mid_x_out = mid_x;
    mid_y_out = mid_y;

    // Tile addresses for BRAM lookup: {row[6:0], col[5:0]}
    addr_xy    = {try_y[10:TILE_SHIFT], try_x[9:TILE_SHIFT]};
    addr_xonly = {cur_y[10:TILE_SHIFT], try_x[9:TILE_SHIFT]};
    addr_yonly = {try_y[10:TILE_SHIFT], cur_x[9:TILE_SHIFT]};
    addr_mid   = {mid_y[10:TILE_SHIFT], mid_x[9:TILE_SHIFT]};

    // Combined terrain (center + 4-corner HERO_WALL_R box) + solid entity obstacle clearance flags
    ok_xy    = is_walkable(tile_xy)    && !wall_blk_xy    && !obs_blk_xy;
    ok_xonly = is_walkable(tile_xonly) && !wall_blk_xonly && !obs_blk_xonly;
    ok_yonly = is_walkable(tile_yonly) && !wall_blk_yonly && !obs_blk_yonly;
    ok_mid   = is_walkable(tile_mid)   && !wall_blk_mid   && !obs_blk_mid;

    // Resolve movement using fetched map_tiles.mem tile IDs + solid obstacle masks
    next_x_fp = hero_in.x_fp;
    next_y_fp = hero_in.y_fp;
    hit_wall  = 1'b0;
    final_tid = tile_xy;

    if (blink_pulse || backhop_pulse) begin
      // No wall-crossing: require both destination and midpoint clear (MF_YANG_SETTLE ray-marches separately)
      if (ok_xy && ok_mid) begin
        next_x_fp = cand_x_fp[15:0];
        next_y_fp = cand_y_fp[15:0];
        final_tid = tile_xy;
      end else if (ok_mid) begin
        next_x_fp = px_to_fp(mid_x);
        next_y_fp = px_to_fp(mid_y);
        final_tid = tile_mid;
        hit_wall  = 1'b1;
      end else begin
        hit_wall  = 1'b1;
        final_tid = T_BASE;
      end
    end else begin
      if (try_x == cur_x && try_y == cur_y) begin
        next_x_fp = hero_in.x_fp;
        next_y_fp = hero_in.y_fp;
        final_tid = tile_xy;
      end else if (ok_xy && ok_mid &&
                   (try_x == cur_x || ok_xonly) &&
                   (try_y == cur_y || ok_yonly)) begin
        // Strict anti-corner-cut: diagonal step requires BOTH X-only and Y-only paths clear
        next_x_fp = cand_x_fp[15:0];
        next_y_fp = cand_y_fp[15:0];
        final_tid = tile_xy;
      end else begin
        hit_wall = 1'b1;
        if (!dash_active && try_x != cur_x && ok_xonly) begin
          next_x_fp = cand_x_fp[15:0];
          final_tid = tile_xonly;
        end else if (!dash_active && try_y != cur_y && ok_yonly) begin
          next_y_fp = cand_y_fp[15:0];
          final_tid = tile_yonly;
        end else begin
          final_tid = T_BASE;
        end
      end
    end

    // Facing direction update
    next_facing = hero_in.facing_dir;
    if (p_in.move_dx != 2'sd0 || p_in.move_dy != 2'sd0) begin
      case ({p_in.move_dy, p_in.move_dx})
        {2'sd1,  2'sd0}: next_facing = DIR_S;
        {-2'sd1, 2'sd0}: next_facing = DIR_N;
        {2'sd0,  2'sd1}: next_facing = DIR_E;
        {2'sd0, -2'sd1}: next_facing = DIR_W;
        {-2'sd1, 2'sd1}: next_facing = DIR_NE;
        {2'sd1,  2'sd1}: next_facing = DIR_SE;
        {2'sd1, -2'sd1}: next_facing = DIR_SW;
        {-2'sd1,-2'sd1}: next_facing = DIR_NW;
        default:         next_facing = hero_in.facing_dir;
      endcase
    end

    // Preserve bush ID when fully blocked against wall/entity obstacle
    if (next_x_fp == hero_in.x_fp && next_y_fp == hero_in.y_fp)
      next_bush_id = hero_in.bush_id;
    else
      next_bush_id = calc_bush_id(final_tid, next_x_fp[13:8], next_y_fp[14:8]);

    // Fountain heal check: only when standing on own-side spring tiles (not in front of Nexus!)
    if (hero_in.hero_id == HERO_WANG)
      in_own_fountain = TILE_HEAL_MASK[final_tid] && (fp_to_px(next_y_fp) > 12'd768);
    else
      in_own_fountain = TILE_HEAL_MASK[final_tid] && (fp_to_px(next_y_fp) < 12'd768);
  end

endmodule : hero_physics
