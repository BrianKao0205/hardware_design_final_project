// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : boss_vanguard_ctrl
// File    : final.srcs/sources_1/new/engine/boss_vanguard_ctrl.sv
// Author  : 高全懋 (Group 13)
// Desc    : Low-LUT combinational AI for Jungle Boss (dyy) & dyy Vanguard.
//           Uses flat priority in_range checks (~300 LUTs vs ~5000 LUTs!).
// ============================================================================
`timescale 1ns / 1ps

module boss_vanguard_ctrl (
  input  logic [2:0]                bv_chk_idx,
  input  logic [6:0]                bv_mask_in,
  output logic                      bv_chk_hit,
  input  game_pkg::boss_state_t     boss,
  input  game_pkg::vanguard_state_t vanguard,
  input  game_pkg::hero_state_t     heroes  [game_pkg::NUM_HEROES],
  input  logic                      vang_m_found,
  input  logic [4:0]                vang_m_idx,
  input  game_pkg::px_t             vang_m_x,
  input  game_pkg::px_t             vang_m_y,
  input  game_pkg::tower_state_t    towers  [game_pkg::NUM_TOWERS],
  input  game_pkg::nexus_state_t    nexus   [game_pkg::NUM_NEXUS],
  input  logic [1:0]                hero_visible_to_enemy,
  output logic                      boss_atk_fired,
  output logic                      boss_is_slam,
  output game_pkg::combat_evt_t     boss_evt,
  output game_pkg::aoe_spawn_req_t  boss_aoe_req,
  output game_pkg::fp_px_t          vang_next_x_fp,
  output game_pkg::fp_px_t          vang_next_y_fp,
  output game_pkg::dir8_e           vang_next_dir,
  output logic [2:0]                vang_next_wp,
  output logic                      vang_atk_fired,
  output logic                      vang_cleave_pulse,
  output game_pkg::combat_evt_t     vang_evt,
  output game_pkg::aoe_spawn_req_t  vang_aoe_req
);
  import game_pkg::*;

  // 1. dyy Boss AI (shares single in_range() comparator with Vanguard below!)
  px_t  bx, by, b_rng;
  logic b_h0_in, b_h1_in, b_is_3rd;

  always_comb begin
    bx       = fp_to_px(boss.x_fp);
    by       = fp_to_px(boss.y_fp);
    b_is_3rd = (boss.hit_cnt == 2'd2);
    b_rng    = b_is_3rd ? BOSS_SLAM_RADIUS_PX : BOSS_RANGE_PX;
    b_h0_in  = heroes[0].alive && bv_mask_in[0];
    b_h1_in  = heroes[1].alive && bv_mask_in[1];

    boss_atk_fired = 1'b0;
    boss_is_slam   = 1'b0;
    boss_evt       = '0;
    boss_aoe_req   = '0;

    if (boss.alive && boss.atk_cd == 12'd0 && (b_h0_in || b_h1_in)) begin
      boss_atk_fired    = 1'b1;
      boss_is_slam      = b_is_3rd;
      boss_evt.valid    = 1'b1;
      boss_evt.tgt_kind = b_h0_in ? TGT_HERO_1P : TGT_HERO_2P;
      boss_evt.src      = DMG_SRC_BOSS;
      boss_evt.raw_dmg  = b_is_3rd ? BOSS_SLAM_DMG : BOSS_AA_DMG;

      if (b_is_3rd) begin
        boss_evt.apply_slow     = 1'b1;
        boss_evt.slow_pct       = BOSS_SLAM_SLOW_PCT[6:0];
        boss_evt.slow_ticks     = BOSS_SLAM_SLOW_TICKS;
        boss_aoe_req.valid      = 1'b1;
        boss_aoe_req.atype      = AOE_BOSS_SLAM;
        boss_aoe_req.owner_team = TEAM_2P;
        boss_aoe_req.x          = bx;
        boss_aoe_req.y          = by;
        boss_aoe_req.radius_px  = BOSS_SLAM_RADIUS_PX[7:0];
        boss_aoe_req.ttl_ticks  = 12'd24;
      end
    end
  end

  // 2. dyy Vanguard AI (Follows exact curved Right Lane centerline into enemy base!)
  function automatic px_t rlane_x(input team_e team, input logic [2:0] idx);
    case (idx)
      3'd0:    return 12'd728;
      3'd1:    return 12'd752;
      3'd2:    return 12'd776;
      3'd3:    return 12'd784;
      3'd4:    return 12'd776;
      3'd5:    return 12'd752;
      3'd6:    return 12'd728;
      default: return (team == TEAM_1P) ? NEXUS_2P_X : NEXUS_1P_X;
    endcase
  endfunction

  function automatic px_t rlane_y(input team_e team, input logic [2:0] idx);
    if (team == TEAM_1P) begin
      case (idx)
        3'd0:    return 12'd1288;
        3'd1:    return 12'd1160;
        3'd2:    return 12'd984;
        3'd3:    return 12'd768;
        3'd4:    return 12'd552;
        3'd5:    return 12'd360;
        3'd6:    return NEXUS_2P_Y;
        default: return NEXUS_2P_Y;
      endcase
    end else begin
      case (idx)
        3'd0:    return 12'd264;
        3'd1:    return 12'd360;
        3'd2:    return 12'd552;
        3'd3:    return 12'd768;
        3'd4:    return 12'd984;
        3'd5:    return 12'd1160;
        3'd6:    return NEXUS_1P_Y;
        default: return NEXUS_1P_Y;
      endcase
    end
  endfunction

  px_t          vx, vy, v_best_x, v_best_y, v_nx_x, v_nx_y;
  px_t          bv_ox, bv_oy, bv_tx, bv_ty, bv_rad;
  team_e        v_enemy_t;
  logic [1:0]   v_t0_idx, v_t1_idx;
  logic         v_tgt_found, v_in_atk_rng;
  target_kind_e v_best_kind;
  logic [4:0]   v_best_idx;
  spx_t         v_dx, v_dy;
  logic [11:0]  v_adx, v_ady;
  fp_px_t       v_sx_fp, v_sy_fp;

  always_comb begin
    vx           = fp_to_px(vanguard.x_fp);
    vy           = fp_to_px(vanguard.y_fp);
    v_enemy_t    = (vanguard.team == TEAM_1P) ? TEAM_2P : TEAM_1P;
    v_t0_idx     = (v_enemy_t == TEAM_1P) ? 2'd0 : 2'd2;
    v_t1_idx     = (v_enemy_t == TEAM_1P) ? 2'd1 : 2'd3;
    v_nx_x       = (v_enemy_t == TEAM_1P) ? NEXUS_1P_X : NEXUS_2P_X;
    v_nx_y       = (v_enemy_t == TEAM_1P) ? NEXUS_1P_Y : NEXUS_2P_Y;
    v_tgt_found  = 1'b0;
    v_in_atk_rng = 1'b0;
    v_best_kind  = TGT_NONE;
    v_best_idx   = 5'd0;
    v_best_x     = (vanguard.waypoint_idx >= 3'd7) ? v_nx_x : rlane_x(vanguard.team, vanguard.waypoint_idx);
    v_best_y     = (vanguard.waypoint_idx >= 3'd7) ? v_nx_y : rlane_y(vanguard.team, vanguard.waypoint_idx);
    v_dx         = 13'sd0;
    v_dy         = 13'sd0;
    v_adx        = 12'd0;
    v_ady        = 12'd0;
    v_sx_fp      = 16'd0;
    v_sy_fp      = 16'd0;

    vang_next_x_fp    = vanguard.x_fp;
    vang_next_y_fp    = vanguard.y_fp;
    vang_next_dir     = vanguard.facing_dir;
    vang_next_wp      = vanguard.waypoint_idx;
    vang_atk_fired    = 1'b0;
    vang_cleave_pulse = 1'b0;
    vang_evt          = '0;
    vang_aoe_req      = '0;

    // Select active target priority from time-multiplexed bv_mask_in[6:0]
    if (vanguard.active) begin
      // Priority 1: Enemy Towers (check only the 2 enemy towers!)
      if (towers[v_t0_idx].alive && bv_mask_in[2]) begin
        v_tgt_found = 1'b1;
        v_best_kind = TGT_TOWER;
        v_best_idx  = {3'd0, v_t0_idx};
        v_best_x    = TOWER_X[v_t0_idx];
        v_best_y    = TOWER_Y[v_t0_idx];
      end else if (towers[v_t1_idx].alive && bv_mask_in[3]) begin
        v_tgt_found = 1'b1;
        v_best_kind = TGT_TOWER;
        v_best_idx  = {3'd0, v_t1_idx};
        v_best_x    = TOWER_X[v_t1_idx];
        v_best_y    = TOWER_Y[v_t1_idx];
      end

      // Priority 1b: Enemy Nexus
      if (!v_tgt_found && nexus[v_enemy_t].alive && bv_mask_in[4]) begin
        v_tgt_found = 1'b1;
        v_best_kind = TGT_NEXUS;
        v_best_idx  = {4'd0, v_enemy_t};
        v_best_x    = v_nx_x;
        v_best_y    = v_nx_y;
      end

      // Priority 2: Enemy Minion latched sequentially during MF_MINION_LOOP
      if (!v_tgt_found && vang_m_found) begin
        v_tgt_found = 1'b1;
        v_best_kind = TGT_MINION;
        v_best_idx  = vang_m_idx;
        v_best_x    = vang_m_x;
        v_best_y    = vang_m_y;
      end

      // Priority 3: Enemy Hero (respects bush stealth)
      if (!v_tgt_found && heroes[v_enemy_t].alive && hero_visible_to_enemy[v_enemy_t] && bv_mask_in[5]) begin
        v_tgt_found = 1'b1;
        v_best_kind = (v_enemy_t == TEAM_1P) ? TGT_HERO_1P : TGT_HERO_2P;
        v_best_x    = fp_to_px(heroes[v_enemy_t].x_fp);
        v_best_y    = fp_to_px(heroes[v_enemy_t].y_fp);
      end
    end

    // Single shared time-multiplexed in_range() comparator (replaces 8 parallel calls!)
    case (bv_chk_idx)
      3'd0:    begin bv_ox = bx; bv_oy = by; bv_tx = fp_to_px(heroes[0].x_fp);       bv_ty = fp_to_px(heroes[0].y_fp);       bv_rad = b_rng; end
      3'd1:    begin bv_ox = bx; bv_oy = by; bv_tx = fp_to_px(heroes[1].x_fp);       bv_ty = fp_to_px(heroes[1].y_fp);       bv_rad = b_rng; end
      3'd2:    begin bv_ox = vx; bv_oy = vy; bv_tx = TOWER_X[v_t0_idx];              bv_ty = TOWER_Y[v_t0_idx];              bv_rad = VANGUARD_AGGRO_PX; end
      3'd3:    begin bv_ox = vx; bv_oy = vy; bv_tx = TOWER_X[v_t1_idx];              bv_ty = TOWER_Y[v_t1_idx];              bv_rad = VANGUARD_AGGRO_PX; end
      3'd4:    begin bv_ox = vx; bv_oy = vy; bv_tx = v_nx_x;                         bv_ty = v_nx_y;                         bv_rad = VANGUARD_AGGRO_PX; end
      3'd5:    begin bv_ox = vx; bv_oy = vy; bv_tx = fp_to_px(heroes[v_enemy_t].x_fp); bv_ty = fp_to_px(heroes[v_enemy_t].y_fp); bv_rad = VANGUARD_AGGRO_PX; end
      3'd6:    begin bv_ox = vx; bv_oy = vy; bv_tx = rlane_x(vanguard.team, vanguard.waypoint_idx); bv_ty = rlane_y(vanguard.team, vanguard.waypoint_idx); bv_rad = 12'd18; end
      default: begin bv_ox = vx; bv_oy = vy; bv_tx = v_best_x;                       bv_ty = v_best_y;                       bv_rad = VANGUARD_RANGE_PX + HITBOX_VANG_R; end
    endcase
    bv_chk_hit = in_range(bv_ox, bv_oy, bv_tx, bv_ty, bv_rad);

    if (vanguard.active) begin
      v_in_atk_rng = v_tgt_found && bv_chk_hit;

      if (v_in_atk_rng) begin
        if (vanguard.atk_cd == 12'd0) begin
          vang_atk_fired    = 1'b1;
          vang_evt.valid    = 1'b1;
          vang_evt.tgt_kind = v_best_kind;
          vang_evt.tgt_idx  = v_best_idx;
          vang_evt.src      = DMG_SRC_VANGUARD;
          if (v_best_kind == TGT_TOWER || v_best_kind == TGT_NEXUS) begin
            vang_evt.raw_dmg = VANGUARD_STRUCT_DMG;
          end else if (v_best_kind == TGT_MINION) begin
            vang_evt.raw_dmg        = VANGUARD_MINION_DMG;
            vang_cleave_pulse       = 1'b1;
            vang_aoe_req.valid      = 1'b1;
            vang_aoe_req.atype      = AOE_VANGUARD_CLEAVE;
            vang_aoe_req.owner_team = vanguard.team;
            vang_aoe_req.x          = vx;
            vang_aoe_req.y          = vy;
            vang_aoe_req.radius_px  = VANGUARD_CLEAVE_PX[7:0];
            vang_aoe_req.ttl_ticks  = 12'd18;
          end else begin
            vang_evt.raw_dmg = VANGUARD_HERO_DMG;
          end
        end
      end else begin
        v_dx  = $signed({1'b0, v_best_x}) - $signed({1'b0, vx});
        v_dy  = $signed({1'b0, v_best_y}) - $signed({1'b0, vy});
        v_adx = (v_dx < 13'sd0) ? (-v_dx[11:0]) : v_dx[11:0];
        v_ady = (v_dy < 13'sd0) ? (-v_dy[11:0]) : v_dy[11:0];

        if ({1'b0, v_adx} > {v_ady, 1'b0}) begin
          v_sx_fp = (v_adx > 12'd4) ? VANGUARD_SPD_FP : 16'd0;
          v_sy_fp = (v_ady > 12'd4) ? (VANGUARD_SPD_FP >> 2) : 16'd0;
        end else if ({1'b0, v_ady} > {v_adx, 1'b0}) begin
          v_sy_fp = (v_ady > 12'd4) ? VANGUARD_SPD_FP : 16'd0;
          v_sx_fp = (v_adx > 12'd4) ? (VANGUARD_SPD_FP >> 2) : 16'd0;
        end else begin
          v_sx_fp = (v_adx > 12'd4) ? 16'd21 : 16'd0;
          v_sy_fp = (v_ady > 12'd4) ? 16'd21 : 16'd0;
        end

        if (v_sx_fp > 16'd0) begin
          if (v_dx > 13'sd0) begin vang_next_x_fp = vanguard.x_fp + v_sx_fp; vang_next_dir = DIR_E; end
          else               begin vang_next_x_fp = vanguard.x_fp - v_sx_fp; vang_next_dir = DIR_W; end
        end
        if (v_sy_fp > 16'd0) begin
          if (v_dy > 13'sd0) begin vang_next_y_fp = vanguard.y_fp + v_sy_fp; vang_next_dir = DIR_S; end
          else               begin vang_next_y_fp = vanguard.y_fp - v_sy_fp; vang_next_dir = DIR_N; end
        end

        if (!v_tgt_found && vanguard.waypoint_idx < 3'd7 && bv_mask_in[6]) begin
          vang_next_wp = vanguard.waypoint_idx + 3'd1;
        end
      end
    end
  end

endmodule : boss_vanguard_ctrl
