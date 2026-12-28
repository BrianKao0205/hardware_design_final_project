// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : hero_fsm_wang
// File    : final.srcs/sources_1/new/engine/hero_fsm_wang.sv
// Author  : 高全懋 (Group 13)
// Desc    : 1P Hero Skill FSM — 王廷基 (Wang Ting-Chi).
//           - Trigger AA: 0.75s CD, 55 px melee, 3rd hit adds 4% max HP & -1.0s LMB CD
//           - LMB 匯流排衝撞: 200 px dash @ 10 px/f, 44 px width, 30% DR,
//                             dmg + 4% max HP, 0.75s stun + interrupt channel
//           - RMB 計算機解構 (Lv.4): 10% max HP shield (2.5s), 85 px burn (4.5s, /0.5s)
//           - MMB 停機: 35s CD, 120 px radius, 0.6s stun + 3.0s blind (90 px vision)
// ============================================================================
`timescale 1ns / 1ps

module hero_fsm_wang (
  input  logic                      clk,
  input  logic                      rst_n,
  input  logic                      eng_ce,
  input  logic                      scan_en,
  input  logic [3:0]                chk_idx,
  input  logic                      step_en,
  input  game_pkg::hero_state_t     wang,
  input  game_pkg::hero_stats_t     wang_stats,
  input  game_pkg::player_input_t   p1_in,
  input  logic [4:0]                aim_dir32_in,
  input  game_pkg::hero_state_t     yang,
  input  game_pkg::boss_state_t     boss,
  input  game_pkg::vanguard_state_t vanguard,
  input  game_pkg::tower_state_t    towers [game_pkg::NUM_TOWERS],
  input  game_pkg::nexus_state_t    nexus_2p,
  input  logic                      enemy_minion_in_aa,
  output logic                      dash_active,
  output logic [4:0]                dash_dir32,
  output logic                      dash_start_pulse,
  output logic                      rmb_shield_pulse,
  output logic                      rmb_burn_tick_pulse,
  output logic                      mmb_emp_pulse,
  output logic                      lmb_cd_reduce_pulse,
  output logic                      consume_ammo_pulse,
  output logic                      start_reload_pulse,
  output logic                      set_aa_cd,
  output logic                      set_lmb_cd,
  output logic                      set_rmb_cd,
  output logic                      set_mmb_cd,
  output logic                      reveal_pulse,
  output logic [1:0]                next_aa_hit_cnt,
  output game_pkg::hero_anim_e      skill_anim_override,
  output logic                      skill_anim_valid,
  output game_pkg::combat_evt_t     evt_out,
  output game_pkg::aoe_spawn_req_t  aoe_req
);
  import game_pkg::*;

  logic        dash_busy_r;
  logic [4:0]  dash_ticks_r;
  logic [4:0]  dash_dir_r;
  logic        dash_hit_hero_r;
  logic        dash_hit_boss_r;
  logic        dash_hit_vang_r;
  logic [4:0]  burn_subcnt_r; // 0..29 (0.5s period)
  logic        ml_prev_r, mr_prev_r, trig_prev_r;
  logic        lmb_armed_r;

  px_t         wx, wy, yx, yy, bx, by, vx, vy;
  px_t         chk_tx, chk_ty, chk_r;
  logic        chk_hit_w;
  logic [9:0]  in_mask_r;
  logic        in_yang_dash, in_boss_dash, in_vang_dash;
  logic        in_yang_mmb;
  logic        in_yang_aa, in_boss_aa, in_vang_aa, in_t2_aa, in_t3_aa, in_nex2_aa;

  // Single time-multiplexed in_range() comparator across 10 cycles (saves ~1,400 LUTs!)
  always_comb begin
    wx = fp_to_px(wang.x_fp);
    wy = fp_to_px(wang.y_fp);
    yx = fp_to_px(yang.x_fp);
    yy = fp_to_px(yang.y_fp);
    bx = fp_to_px(boss.x_fp);
    by = fp_to_px(boss.y_fp);
    vx = fp_to_px(vanguard.x_fp);
    vy = fp_to_px(vanguard.y_fp);

    case (chk_idx)
      4'd0:    begin chk_tx = yx;         chk_ty = yy;         chk_r = (WANG_LMB_WIDTH_PX >> 1) + HITBOX_HERO_R; end
      4'd1:    begin chk_tx = bx;         chk_ty = by;         chk_r = (WANG_LMB_WIDTH_PX >> 1) + HITBOX_BOSS_R; end
      4'd2:    begin chk_tx = vx;         chk_ty = vy;         chk_r = (WANG_LMB_WIDTH_PX >> 1) + HITBOX_VANG_R; end
      4'd3:    begin chk_tx = yx;         chk_ty = yy;         chk_r = WANG_MMB_RADIUS_PX + HITBOX_HERO_R; end
      4'd4:    begin chk_tx = yx;         chk_ty = yy;         chk_r = WANG_AA_RANGE_PX + HITBOX_HERO_R; end
      4'd5:    begin chk_tx = bx;         chk_ty = by;         chk_r = WANG_AA_RANGE_PX + HITBOX_BOSS_R; end
      4'd6:    begin chk_tx = vx;         chk_ty = vy;         chk_r = WANG_AA_RANGE_PX + HITBOX_VANG_R; end
      4'd7:    begin chk_tx = TOWER_X[2]; chk_ty = TOWER_Y[2]; chk_r = WANG_AA_RANGE_PX + HITBOX_TOWER_R; end
      4'd8:    begin chk_tx = TOWER_X[3]; chk_ty = TOWER_Y[3]; chk_r = WANG_AA_RANGE_PX + HITBOX_TOWER_R; end
      default: begin chk_tx = NEXUS_2P_X; chk_ty = NEXUS_2P_Y; chk_r = WANG_AA_RANGE_PX + HITBOX_NEXUS_R; end
    endcase
    chk_hit_w = in_circle(wx, wy, chk_tx, chk_ty, chk_r);

    in_yang_dash = in_mask_r[0];
    in_boss_dash = in_mask_r[1];
    in_vang_dash = in_mask_r[2];
    in_yang_mmb  = in_mask_r[3];
    in_yang_aa   = in_mask_r[4];
    in_boss_aa   = in_mask_r[5];
    in_vang_aa   = in_mask_r[6];
    in_t2_aa     = in_mask_r[7];
    in_t3_aa     = in_mask_r[8];
    in_nex2_aa   = in_mask_r[9];
  end

  logic        aa_is_3rd_w, aa_has_target_w;
  dmg_t        aa_tot_w;
  assign aa_is_3rd_w     = (wang.aa_hit_cnt == 2'd2);
  assign aa_tot_w        = wang_stats.aa_dmg + (aa_is_3rd_w ? wang_stats.wang_pct4_hp : 12'd0);
  assign aa_has_target_w = (yang.alive && in_yang_aa) || enemy_minion_in_aa ||
                           (boss.alive && in_boss_aa) ||
                           (vanguard.active && vanguard.team == TEAM_2P && in_vang_aa) ||
                           (towers[2].alive && in_t2_aa) || (towers[3].alive && in_t3_aa) ||
                           (nexus_2p.alive && in_nex2_aa);

  assign dash_active = dash_busy_r;
  assign dash_dir32  = dash_dir_r;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      dash_busy_r         <= 1'b0;
      dash_ticks_r        <= 5'd0;
      dash_dir_r          <= 5'd24;
      dash_hit_hero_r     <= 1'b0;
      dash_hit_boss_r     <= 1'b0;
      dash_hit_vang_r     <= 1'b0;
      burn_subcnt_r       <= 5'd0;
      ml_prev_r           <= 1'b0;
      mr_prev_r           <= 1'b0;
      trig_prev_r         <= 1'b0;
      lmb_armed_r         <= 1'b0;
      dash_start_pulse    <= 1'b0;
      rmb_shield_pulse    <= 1'b0;
      rmb_burn_tick_pulse <= 1'b0;
      mmb_emp_pulse       <= 1'b0;
      lmb_cd_reduce_pulse <= 1'b0;
      consume_ammo_pulse  <= 1'b0;
      start_reload_pulse  <= 1'b0;
      set_aa_cd           <= 1'b0;
      set_lmb_cd          <= 1'b0;
      set_rmb_cd          <= 1'b0;
      set_mmb_cd          <= 1'b0;
      reveal_pulse        <= 1'b0;
      next_aa_hit_cnt     <= 2'd0;
      skill_anim_override <= ANIM_IDLE;
      skill_anim_valid    <= 1'b0;
      in_mask_r           <= 10'd0;
      evt_out             <= '0;
      aoe_req             <= '0;
    end else if (eng_ce) begin
      // Single-cycle pulse defaults
      dash_start_pulse    <= 1'b0;
      rmb_shield_pulse    <= 1'b0;
      rmb_burn_tick_pulse <= 1'b0;
      mmb_emp_pulse       <= 1'b0;
      lmb_cd_reduce_pulse <= 1'b0;
      consume_ammo_pulse  <= 1'b0;
      start_reload_pulse  <= 1'b0;
      set_aa_cd           <= 1'b0;
      set_lmb_cd          <= 1'b0;
      set_rmb_cd          <= 1'b0;
      set_mmb_cd          <= 1'b0;
      reveal_pulse        <= 1'b0;
      skill_anim_valid    <= 1'b0;
      evt_out             <= '0;
      aoe_req             <= '0;

      if (scan_en && chk_idx < 4'd10) begin
        in_mask_r[chk_idx] <= chk_hit_w;
      end

      if (step_en) begin
        logic ml_rise, ml_fall, mr_rise, trig_rise;
        ml_rise   =  p1_in.mouse_l    && !ml_prev_r;
        ml_fall   = !p1_in.mouse_l    &&  ml_prev_r;
        mr_rise   =  p1_in.mouse_r    && !mr_prev_r;
        trig_rise =  p1_in.trigger_aa && !trig_prev_r;
        ml_prev_r   <= p1_in.mouse_l;
        mr_prev_r   <= p1_in.mouse_r;
        trig_prev_r <= p1_in.trigger_aa;

        next_aa_hit_cnt <= wang.aa_hit_cnt;

        if (!wang.alive) begin
          dash_busy_r   <= 1'b0;
          dash_ticks_r  <= 5'd0;
          burn_subcnt_r <= 5'd0;
          lmb_armed_r   <= 1'b0;
        end else begin
          if (wang.stun_timer > 12'd0 || wang.lmb_cd > 12'd0 || wang.reload_timer > 12'd0 || wang.ammo == 3'd0)
            lmb_armed_r <= 1'b0;
          else if (!dash_busy_r && p1_in.mouse_l)
            lmb_armed_r <= 1'b1;

          // SW0-SW7 Queueing Theory Reload (allowed anytime ammo < 6 and not mid-dash)
          if (p1_in.reload_req && wang.reload_timer == 12'd0 && wang.ammo < WANG_MAG_SIZE && !dash_busy_r) begin
            start_reload_pulse <= 1'b1;
            lmb_armed_r        <= 1'b0;
          end

          // ------------------------------------------------------------------
          // 1. Active Burn Aura 0.5s periodic pulse (計算機解構)
          // ------------------------------------------------------------------
          if (wang.burn_timer > 12'd0) begin
            if (burn_subcnt_r >= 5'd29) begin
              burn_subcnt_r       <= 5'd0;
              rmb_burn_tick_pulse <= 1'b1;
              aoe_req.valid       <= 1'b1;
              aoe_req.atype       <= AOE_WANG_RMB_BURN;
              aoe_req.owner_team  <= TEAM_1P;
              aoe_req.x           <= wx;
              aoe_req.y           <= wy;
              aoe_req.radius_px   <= WANG_RMB_RADIUS_PX[7:0];
              aoe_req.ttl_ticks   <= 12'd30;
            end else begin
              burn_subcnt_r <= burn_subcnt_r + 5'd1;
            end
          end else begin
            burn_subcnt_r <= 5'd0;
          end

          // ------------------------------------------------------------------
          // 2. Ongoing LMB Dash (匯流排衝撞)
          // ------------------------------------------------------------------
          if (dash_busy_r) begin
            skill_anim_override <= ANIM_LMB_CAST;
            skill_anim_valid    <= 1'b1;

            // Hitbox check against enemy hero, Boss, or enemy Vanguard (44 px corridor)
            if (!dash_hit_hero_r && yang.alive && in_yang_dash) begin
              dash_hit_hero_r           <= 1'b1;
              evt_out.valid             <= 1'b1;
              evt_out.tgt_kind          <= TGT_HERO_2P;
              evt_out.src               <= DMG_SRC_HERO_1P;
              evt_out.raw_dmg           <= wang_stats.lmb_dmg + wang_stats.wang_pct4_hp;
              evt_out.apply_stun        <= 1'b1;
              evt_out.stun_ticks        <= WANG_LMB_STUN_TICKS;
              evt_out.interrupt_channel <= 1'b1;
            end else if (!dash_hit_boss_r && boss.alive && in_boss_dash) begin
              dash_hit_boss_r  <= 1'b1;
              evt_out.valid    <= 1'b1;
              evt_out.tgt_kind <= TGT_BOSS;
              evt_out.src      <= DMG_SRC_HERO_1P;
              evt_out.raw_dmg  <= wang_stats.lmb_dmg + wang_stats.wang_pct4_hp;
            end else if (!dash_hit_vang_r && vanguard.active && vanguard.team == TEAM_2P && in_vang_dash) begin
              dash_hit_vang_r  <= 1'b1;
              evt_out.valid    <= 1'b1;
              evt_out.tgt_kind <= TGT_VANGUARD;
              evt_out.src      <= DMG_SRC_HERO_1P;
              evt_out.raw_dmg  <= wang_stats.lmb_dmg + wang_stats.wang_pct4_hp;
            end

            if (dash_ticks_r <= 5'd1) begin
              dash_busy_r  <= 1'b0;
              dash_ticks_r <= 5'd0;
            end else begin
              dash_ticks_r <= dash_ticks_r - 5'd1;
            end
          end else if (wang.stun_timer == 12'd0) begin
            // ----------------------------------------------------------------
            // 3. New Skill Casts & Auto-Attack
            //    LMB 匯流排衝撞: Hold-to-Aim, Release-to-Dash!
            //    RMB/MMB: Self-centered instant press-to-cast
            //    AA: Auto-aim melee (no manual aim arrow)
            // ----------------------------------------------------------------
            if (p1_in.trigger_aa && wang.mmb_cd == 12'd0) begin
              // Pmod Button (Challenger Skill): 停機 (120 px stun 0.6s + blind 3.0s + EMP wave)
              lmb_armed_r         <= 1'b0;
              set_mmb_cd          <= 1'b1;
              mmb_emp_pulse       <= 1'b1;
              reveal_pulse        <= 1'b1;
              skill_anim_override <= ANIM_MMB_CAST;
              skill_anim_valid    <= 1'b1;

              aoe_req.valid       <= 1'b1;
              aoe_req.atype       <= AOE_WANG_MMB_HALT;
              aoe_req.owner_team  <= TEAM_1P;
              aoe_req.x           <= wx;
              aoe_req.y           <= wy;
              aoe_req.radius_px   <= WANG_MMB_RADIUS_PX[7:0];
              aoe_req.ttl_ticks   <= 12'd45;

              if (yang.alive && in_yang_mmb) begin
                evt_out.valid             <= 1'b1;
                evt_out.tgt_kind          <= TGT_HERO_2P;
                evt_out.src               <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg           <= 12'd0;
                evt_out.apply_stun        <= 1'b1;
                evt_out.stun_ticks        <= WANG_MMB_STUN_TICKS;
                evt_out.apply_blind       <= 1'b1;
                evt_out.blind_ticks       <= WANG_MMB_BLIND_TICKS;
                evt_out.interrupt_channel <= 1'b1;
              end
            end else if (mr_rise && wang_stats.rmb_unlocked && wang.rmb_cd == 12'd0 &&
                         wang.reload_timer == 12'd0 && wang.ammo > 3'd0) begin
              // RMB: 計算機解構 (8% max HP shield 2.5s + 85 px burn 4.5s)
              lmb_armed_r         <= 1'b0;
              consume_ammo_pulse  <= 1'b1;
              set_rmb_cd          <= 1'b1;
              rmb_shield_pulse    <= 1'b1;
              rmb_burn_tick_pulse <= 1'b1;
              burn_subcnt_r       <= 5'd0;
              reveal_pulse        <= 1'b1;
              skill_anim_override <= ANIM_RMB_CAST;
              skill_anim_valid    <= 1'b1;

              aoe_req.valid       <= 1'b1;
              aoe_req.atype       <= AOE_WANG_RMB_BURN;
              aoe_req.owner_team  <= TEAM_1P;
              aoe_req.x           <= wx;
              aoe_req.y           <= wy;
              aoe_req.radius_px   <= WANG_RMB_RADIUS_PX[7:0];
              aoe_req.ttl_ticks   <= 12'd30;
            end else if (ml_fall && lmb_armed_r && wang.lmb_cd == 12'd0 &&
                         wang.reload_timer == 12'd0 && wang.ammo > 3'd0) begin
              // LMB: 匯流排衝撞 (Release-to-Dash! Fixed 14-tick dash + knockback!)
              lmb_armed_r         <= 1'b0;
              consume_ammo_pulse  <= 1'b1;
              set_lmb_cd          <= 1'b1;
              dash_start_pulse    <= 1'b1;
              dash_busy_r         <= 1'b1;
              dash_ticks_r        <= WANG_LMB_DASH_TICKS[4:0];
              dash_dir_r          <= aim_dir32_in;
              dash_hit_hero_r     <= 1'b0;
              dash_hit_boss_r     <= 1'b0;
              dash_hit_vang_r     <= 1'b0;
              reveal_pulse        <= 1'b1;
              skill_anim_override <= ANIM_LMB_CAST;
              skill_anim_valid    <= 1'b1;
            end else if (p1_in.mouse_m && wang.aa_cd == 12'd0 &&
                         wang.reload_timer == 12'd0 && wang.ammo > 3'd0) begin
              // Middle Mouse AA: 110 px auto-aim melee, 3rd hit adds 6% max HP & -1.0s LMB CD
              // Priority: Hero > Minion > dyy (Boss > Vanguard) > Tower > Nexus
              // Only consume ammo & advance 3rd-hit counter when a target is actually in range!
              consume_ammo_pulse  <= aa_has_target_w;
              set_aa_cd           <= 1'b1;
              reveal_pulse        <= aa_has_target_w;
              skill_anim_override <= ANIM_AA;
              skill_anim_valid    <= 1'b1;
              if (aa_has_target_w) begin
                next_aa_hit_cnt <= aa_is_3rd_w ? 2'd0 : (wang.aa_hit_cnt + 2'd1);
                if (aa_is_3rd_w) lmb_cd_reduce_pulse <= 1'b1;
              end

              if (yang.alive && in_yang_aa) begin
                evt_out.valid    <= 1'b1;
                evt_out.tgt_kind <= TGT_HERO_2P;
                evt_out.src      <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg  <= aa_tot_w;
              end else if (enemy_minion_in_aa) begin
                // Leave evt_out.valid = 0 so game_engine settles AA onto enemy minion in MF_MINION_SPLASH
                evt_out.valid    <= 1'b0;
              end else if (boss.alive && in_boss_aa) begin
                evt_out.valid    <= 1'b1;
                evt_out.tgt_kind <= TGT_BOSS;
                evt_out.src      <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg  <= aa_tot_w;
              end else if (vanguard.active && vanguard.team == TEAM_2P && in_vang_aa) begin
                evt_out.valid    <= 1'b1;
                evt_out.tgt_kind <= TGT_VANGUARD;
                evt_out.src      <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg  <= aa_tot_w;
              end else if (towers[2].alive && in_t2_aa) begin
                evt_out.valid    <= 1'b1;
                evt_out.tgt_kind <= TGT_TOWER;
                evt_out.tgt_idx  <= 5'd2;
                evt_out.src      <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg  <= aa_tot_w;
              end else if (towers[3].alive && in_t3_aa) begin
                evt_out.valid    <= 1'b1;
                evt_out.tgt_kind <= TGT_TOWER;
                evt_out.tgt_idx  <= 5'd3;
                evt_out.src      <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg  <= aa_tot_w;
              end else if (nexus_2p.alive && in_nex2_aa) begin
                evt_out.valid    <= 1'b1;
                evt_out.tgt_kind <= TGT_NEXUS;
                evt_out.tgt_idx  <= 5'd1;
                evt_out.src      <= DMG_SRC_HERO_1P;
                evt_out.raw_dmg  <= aa_tot_w;
              end
            end
          end
        end
      end
    end
  end

endmodule : hero_fsm_wang
