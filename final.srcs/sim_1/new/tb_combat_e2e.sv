// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Test    : tb_combat_e2e
// File    : final.srcs/sim_1/new/tb_combat_e2e.sv
// Desc    : End-to-end verification of Combat Arbiter math (DR/Shield/Fragile),
//           Wang MMB blind/stun interrupting Yang LMB charge, Hero kill -> EXP
//           cascade -> Respawn, dyy Boss kill -> 350 EXP + Heal + Vanguard spawn,
//           and 2P Nexus destruction -> PHASE_WIN_1P.
// ============================================================================
`timescale 1ns / 1ps

module tb_combat_e2e;
  import game_pkg::*;

  logic            clk = 1'b0;
  logic            rst_n = 1'b0;
  logic            tick_60hz = 1'b0;
  player_input_t   p1_in, p2_in;
  game_state_pkt_t state_pkt;
  logic            state_pkt_ready;
  logic            sfx_atk, sfx_skl, sfx_kill;

  always #5 clk = ~clk;

  // Standalone Combat Arbiter unit checks
  dmg_t    u_raw_dmg, u_sraw_dmg;
  logic    u_fragile, u_dash_dr, u_is_nex, u_no_min;
  logic [1:0] u_alive_t;
  shield_t u_cur_sh, u_new_sh;
  hp_t     u_cur_hp, u_new_hp, u_scur_hp, u_snew_hp;
  logic    u_kh, u_ks;

  combat_arbiter u_arb_chk (
    .raw_dmg            (u_raw_dmg),
    .target_fragile     (u_fragile),
    .target_dash_dr     (u_dash_dr),
    .cur_shield         (u_cur_sh),
    .cur_hp             (u_cur_hp),
    .new_shield         (u_new_sh),
    .new_hp             (u_new_hp),
    .eff_dmg_out        (),
    .killed_hero        (u_kh),
    .struct_raw_dmg     (u_sraw_dmg),
    .is_nexus           (u_is_nex),
    .nexus_alive_towers (u_alive_t),
    .no_minion_dr       (u_no_min),
    .struct_cur_hp      (u_scur_hp),
    .struct_new_hp      (u_snew_hp),
    .struct_eff_dmg_out (),
    .killed_struct      (u_ks)
  );

  // Full Game Engine DUT
  game_engine u_eng (
    .clk              (clk),
    .rst_n            (rst_n),
    .tick_60hz        (tick_60hz),
    .start_match_btn  (1'b0),
    .cover_start_btn  (1'b0),
    .p1_in            (p1_in),
    .p2_in            (p2_in),
    .state_pkt        (state_pkt),
    .state_pkt_ready  (state_pkt_ready),
    .sfx_attack_pulse (sfx_atk),
    .sfx_skill_pulse  (sfx_skl),
    .sfx_kill_pulse   (sfx_kill)
  );

  int errs = 0;

  task automatic step_frames(input int n);
    for (int f = 0; f < n; f++) begin
      @(posedge clk);
      tick_60hz = 1'b1;
      @(posedge clk);
      tick_60hz = 1'b0;
      wait (state_pkt_ready == 1'b1);
      @(posedge clk);
    end
  endtask

  initial begin
    minion_state_t tb_m_tmp;
    logic [$bits(minion_state_t)-1:0] tb_m_flat;
    p1_in = '0;
    p2_in = '0;
    p1_in.cursor_x = 10'd320;
    p1_in.cursor_y = 9'd240;
    p2_in.cursor_x = 10'd320;
    p2_in.cursor_y = 9'd240;

    // ------------------------------------------------------------------------
    // Test 1: Combat Arbiter DR / Fragile / Shield Unit Verification
    // ------------------------------------------------------------------------
    u_raw_dmg = 12'd1000; u_fragile = 1'b1; u_dash_dr = 1'b0;
    u_cur_sh  = 12'd400;  u_cur_hp  = 14'd3000;
    u_sraw_dmg = 12'd1000; u_is_nex = 1'b1; u_alive_t = 2'd2; u_no_min = 1'b1; u_scur_hp = NEXUS_MAX_HP;
    #2;
    // Fragile 1000 * 147 >> 7 = 1148; Shield absorbs 400 -> 748 HP dmg -> 2252 HP
    if (u_new_sh !== 12'd0 || u_new_hp !== 14'd2252 || u_kh !== 1'b0) begin
      $display("[FAIL] Arbiter Fragile+Shield: sh=%0d hp=%0d (exp 0, 2252)", u_new_sh, u_new_hp);
      errs++;
    end
    // Nexus 2-tower (95.3% DR -> *6>>7 = 46) * no-minion (95.3% DR -> *3>>6 = 2) -> 5998 HP
    if (u_snew_hp !== (NEXUS_MAX_HP - 14'd2) || u_ks !== 1'b0) begin
      $display("[FAIL] Arbiter Nexus 95%%+95%% DR: hp=%0d (exp %0d)", u_snew_hp, NEXUS_MAX_HP - 14'd2);
      errs++;
    end

    // Nexus 1-tower DR: 150 raw * 19 >> 7 = 22 w/ minion, 1 w/o minion (85.2% DR)
    u_sraw_dmg = HERO_STRUCT_AA_DMG; u_is_nex = 1'b1; u_alive_t = 2'd1; u_no_min = 1'b0; u_scur_hp = NEXUS_MAX_HP;
    #2;
    if (u_snew_hp !== (NEXUS_MAX_HP - 14'd22)) begin
      $display("[FAIL] Arbiter Nexus 1-tower w/ minion DR: hp=%0d (exp %0d)", u_snew_hp, NEXUS_MAX_HP - 14'd22);
      errs++;
    end
    u_no_min = 1'b1;
    #2;
    if (u_snew_hp !== (NEXUS_MAX_HP - 14'd1)) begin
      $display("[FAIL] Arbiter Nexus 1-tower no-minion DR: hp=%0d (exp %0d)", u_snew_hp, NEXUS_MAX_HP - 14'd1);
      errs++;
    end

    // Wang Dash 30% DR (1000 * 90 >> 7 = 703)
    u_fragile = 1'b0; u_dash_dr = 1'b1; u_cur_sh = 12'd0; u_cur_hp = 14'd3000;
    #2;
    if (u_new_hp !== 14'd2297) begin
      $display("[FAIL] Arbiter Wang 30%% Dash DR: hp=%0d (exp 2297)", u_new_hp);
      errs++;
    end

    // ------------------------------------------------------------------------
    // Test 2: Wang MMB 停機 Stun + Blind Interrupting Yang LMB Charge
    // ------------------------------------------------------------------------
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    step_frames(1);

    // Position both heroes in mid corridor 60 px apart (Yang screen pos = 320, 240)
    u_eng.heroes[0].x_fp = px_to_fp(12'd500);
    u_eng.heroes[0].y_fp = px_to_fp(12'd768);
    u_eng.heroes[1].x_fp = px_to_fp(12'd560);
    u_eng.heroes[1].y_fp = px_to_fp(12'd768);
    // Place Yang cursor ON the 112 px aim circle toward Wang on 2P's flipped screen
    // (Wang x=500 < Yang x=560 -> Wang appears to the RIGHT on 2P's screen: 320 + 112 = 432, 240)
    p2_in.cursor_x = 10'd432;
    p2_in.cursor_y = 9'd240;
    step_frames(1);

    // Yang starts LMB charge on release!
    p2_in.mouse_l = 1'b1;
    step_frames(1);
    if (state_pkt.heroes[1].anim_state === ANIM_LMB_CHARGE) begin
      $display("[FAIL] Yang started charging before LMB release!");
      errs++;
    end
    p2_in.mouse_l = 1'b0;
    step_frames(1);
    if (state_pkt.heroes[1].anim_state !== ANIM_LMB_CHARGE) begin
      $display("[FAIL] Yang failed to start LMB charge on release (got %0d)", state_pkt.heroes[1].anim_state);
      errs++;
    end

    // Wang casts Pmod Challenger Skill 停機 (120 px radius)
    p1_in.trigger_aa = 1'b1;
    step_frames(1);
    p1_in.trigger_aa = 1'b0;
    step_frames(1);
    if (!state_pkt.heroes[1].stunned || !state_pkt.heroes[1].blinded) begin
      $display("[FAIL] Wang MMB did not stun+blind Yang (stun=%0b blind=%0b)",
               state_pkt.heroes[1].stunned, state_pkt.heroes[1].blinded);
      errs++;
    end
    // Wait 30 frames -> Yang's ammo must STILL be 6 because charge was interrupted!
    step_frames(30);
    if (state_pkt.heroes[1].ammo !== 3'd6) begin
      $display("[FAIL] Yang LMB charge was NOT interrupted by Wang MMB (ammo=%0d)", state_pkt.heroes[1].ammo);
      errs++;
    end

    // Test 2b: Wang EMP edge hit at 130 px (<= 120 + 18) with 1-clock trigger_aa pulse!
    u_eng.heroes[0].mmb_cd      = 12'd0;
    u_eng.heroes[0].x_fp        = px_to_fp(12'd450);
    u_eng.heroes[0].y_fp        = px_to_fp(12'd768);
    u_eng.heroes[1].x_fp        = px_to_fp(12'd580); // 130 px away
    u_eng.heroes[1].y_fp        = px_to_fp(12'd768);
    u_eng.heroes[1].stun_timer  = 12'd0;
    u_eng.heroes[1].blind_timer = 12'd0;
    step_frames(1); // Ensure p1_trig_low_r = 1
    @(posedge clk);
    tick_60hz        = 1'b1;
    p1_in.trigger_aa = 1'b1;
    @(posedge clk);
    tick_60hz        = 1'b0;
    p1_in.trigger_aa = 1'b0;
    wait (state_pkt_ready == 1'b1);
    @(posedge clk);
    if (!state_pkt.heroes[1].stunned || !state_pkt.heroes[1].blinded) begin
      $display("[FAIL] Wang EMP 1-clk pulse at 130px failed (stun=%0b blind=%0b)",
               state_pkt.heroes[1].stunned, state_pkt.heroes[1].blinded);
      errs++;
    end
    if (state_pkt.heroes[0].mmb_cd_sec !== 6'd35) begin
      $display("[FAIL] Wang EMP mmb_cd_sec=%0d (exp 35)", state_pkt.heroes[0].mmb_cd_sec);
      errs++;
    end

    // Test 2c: Wang pressing trigger_aa mid-LMB-dash -> EMP Blind fires cleanly right after dash ends!
    u_eng.heroes[0].mmb_cd      = 12'd0;
    u_eng.heroes[0].lmb_cd      = 12'd0;
    u_eng.heroes[0].x_fp        = px_to_fp(12'd460);
    u_eng.heroes[0].y_fp        = px_to_fp(12'd768);
    u_eng.heroes[1].x_fp        = px_to_fp(12'd560);
    u_eng.heroes[1].y_fp        = px_to_fp(12'd768);
    u_eng.heroes[1].stun_timer  = 12'd0;
    u_eng.heroes[1].blind_timer = 12'd0;
    p1_in.cursor_x = 10'd432;
    p1_in.cursor_y = 9'd240;
    step_frames(1);
    p1_in.mouse_l = 1'b1; step_frames(1); p1_in.mouse_l = 1'b0;
    step_frames(2); // Now mid-dash!
    @(posedge clk);
    p1_in.trigger_aa = 1'b1;
    repeat (4) @(posedge clk);
    p1_in.trigger_aa = 1'b0;
    step_frames(18); // Wait for dash to finish + pending trigger to fire
    if (!state_pkt.heroes[1].blinded || state_pkt.heroes[0].skill_ready_mask[2] !== 1'b0) begin
      $display("[FAIL] Wang EMP pressed mid-dash did not fire after dash (blind=%0b mmb_rdy=%0b)",
               state_pkt.heroes[1].blinded, state_pkt.heroes[0].skill_ready_mask[2]);
      errs++;
    end

    // Test 2d: Wang EMP while in God Mode -> blinds Yang instead of killing Yang!
    u_eng.heroes[0].mmb_cd      = 12'd0;
    u_eng.heroes[0].x_fp        = px_to_fp(12'd500);
    u_eng.heroes[0].y_fp        = px_to_fp(12'd768);
    u_eng.heroes[1].alive       = 1'b1;
    u_eng.heroes[1].hp          = 14'd2000;
    u_eng.heroes[1].x_fp        = px_to_fp(12'd560);
    u_eng.heroes[1].y_fp        = px_to_fp(12'd768);
    u_eng.heroes[1].stun_timer  = 12'd0;
    u_eng.heroes[1].blind_timer = 12'd0;
    p1_in.god_mode = 1'b1;
    step_frames(1);
    p1_in.trigger_aa = 1'b1; step_frames(1); p1_in.trigger_aa = 1'b0; step_frames(1);
    p1_in.god_mode = 1'b0;
    if (!state_pkt.heroes[1].alive || !state_pkt.heroes[1].blinded) begin
      $display("[FAIL] God Mode Wang EMP wrongly killed or failed to blind Yang (alive=%0b blind=%0b)",
               state_pkt.heroes[1].alive, state_pkt.heroes[1].blinded);
      errs++;
    end

    // ------------------------------------------------------------------------
    // Test 3: Wang Kills Yang -> EXP Award + Auto Level-Up + Respawn
    // ------------------------------------------------------------------------
    u_eng.heroes[0].x_fp = px_to_fp(12'd520);
    u_eng.heroes[0].y_fp = px_to_fp(12'd768);
    u_eng.heroes[1].x_fp = px_to_fp(12'd545);
    u_eng.heroes[1].y_fp = px_to_fp(12'd768);
    u_eng.heroes[1].hp   = 14'd100; // Low HP for 1-hit kill

    p1_in.mouse_m = 1'b1;
    step_frames(1);
    p1_in.mouse_m = 1'b0;
    step_frames(2);

    if (state_pkt.heroes[1].alive !== 1'b0 || state_pkt.heroes[0].level < 4'd2) begin
      $display("[FAIL] Hero kill / EXP level-up failed: yang_alive=%0b wang_lvl=%0d",
               state_pkt.heroes[1].alive, state_pkt.heroes[0].level);
      errs++;
    end

    // Wait 305 frames (Lv.1 respawn = 5s = 300 ticks) -> Yang must respawn at full HP (2000)!
    step_frames(305);
    if (state_pkt.heroes[1].alive !== 1'b1 || state_pkt.heroes[1].hp !== 14'd2000) begin
      $display("[FAIL] Yang did not respawn cleanly (alive=%0b hp=%0d)",
               state_pkt.heroes[1].alive, state_pkt.heroes[1].hp);
      errs++;
    end

    // ------------------------------------------------------------------------
    // Test 4: dyy Boss Kill -> 350 EXP + 25% Heal + dyy Vanguard Spawn
    // ------------------------------------------------------------------------
    u_eng.boss.alive = 1'b1;
    u_eng.boss.hp    = 14'd100;
    u_eng.boss.max_hp= 14'd4200;
    u_eng.heroes[0].x_fp  = px_to_fp(BOSS_SPAWN_X - 12'd30);
    u_eng.heroes[0].y_fp  = px_to_fp(BOSS_SPAWN_Y);
    u_eng.heroes[0].hp    = 14'd1500;
    u_eng.heroes[0].aa_cd = 12'd0;

    p1_in.mouse_m = 1'b1;
    step_frames(1);
    p1_in.mouse_m = 1'b0;
    step_frames(2);

    if (state_pkt.boss.alive !== 1'b0 || !state_pkt.vanguard.active ||
        state_pkt.vanguard.team !== TEAM_1P || state_pkt.heroes[0].hp <= 14'd1500) begin
      $display("[FAIL] Boss kill reward/vanguard failed: boss=%0b vang=%0b team=%0b hp=%0d",
               state_pkt.boss.alive, state_pkt.vanguard.active,
               state_pkt.vanguard.team, state_pkt.heroes[0].hp);
      errs++;
    end

    // ------------------------------------------------------------------------
    // Test 4b: Tower Minion-First Priority (even with Wang standing directly
    //          in front of Tower!) -> Switches to Wang ONLY when Wang hurts Yang
    // ------------------------------------------------------------------------
    u_eng.towers[2].alive      = 1'b1;
    u_eng.towers[2].atk_cd     = 12'd0;
    u_eng.towers[2].aggro_hero = 1'b0;
    // Place Wang right in front of 2P Left Tower (160, 552) at (160, 580)
    u_eng.heroes[0].x_fp         = px_to_fp(TOWER_X[2]);
    u_eng.heroes[0].y_fp         = px_to_fp(TOWER_Y[2] + 12'd28);
    u_eng.heroes[0].hp           = 14'd2600;
    u_eng.heroes[0].aa_cd        = 12'd0;
    u_eng.heroes[0].ammo         = WANG_MAG_SIZE;
    u_eng.heroes[0].reload_timer = 12'd0;
    // Place 1P Minion behind Wang inside Tower range at (160, 610)
    tb_m_tmp         = '0;
    tb_m_tmp.active  = 1'b1;
    tb_m_tmp.team    = TEAM_1P;
    tb_m_tmp.lane    = LANE_LEFT;
    tb_m_tmp.mtype   = MINION_MELEE;
    tb_m_tmp.x_fp    = px_to_fp(TOWER_X[2]);
    tb_m_tmp.y_fp    = px_to_fp(TOWER_Y[2] + 12'd58);
    tb_m_tmp.hp      = 14'd800;
    tb_m_tmp.max_hp  = 14'd800;
    tb_m_tmp.atk_dmg = 12'd40;
    tb_m_flat = tb_m_tmp;
    u_eng.minions_ram[0] = tb_m_flat[$bits(minion_state_t)-2:0];
    u_eng.m_active_r[0]  = 1'b1;
    // Keep Yang nearby under tower too (160, 560)
    u_eng.heroes[1].x_fp       = px_to_fp(TOWER_X[2]);
    u_eng.heroes[1].y_fp       = px_to_fp(TOWER_Y[2] + 12'd8);
    u_eng.heroes[1].hp         = 14'd2000;

    // Step 15 frames without Wang hurting Yang: Tower must shoot minion, Wang takes 0 dmg (>=2600)!
    step_frames(15);
    if (state_pkt.heroes[0].hp < 14'd2600 || state_pkt.minions[0].hp >= 12'd800) begin
      $display("[FAIL] Tower minion-first failed: wang_hp=%0d (exp >=2600) min_hp=%0d (exp <800)",
               state_pkt.heroes[0].hp, state_pkt.minions[0].hp);
      errs++;
    end

    // Now Wang hits Yang with AA (MMB) inside Tower range -> Tower MUST switch aggro to Wang!
    u_eng.towers[2].atk_cd = 12'd0;
    p1_in.mouse_m = 1'b1;
    step_frames(1);
    p1_in.mouse_m = 1'b0;
    step_frames(15);
    if (state_pkt.heroes[0].hp >= 14'd2600) begin
      $display("[FAIL] Tower did not switch aggro to Wang after Wang damaged Yang (wang_hp=%0d)",
               state_pkt.heroes[0].hp);
      errs++;
    end
    u_eng.m_active_r[0] = 1'b0;

    // ------------------------------------------------------------------------
    // Test 4c: Wang LMB Dash Knocks Up Enemy Minion (damage + airborne + stunned!)
    // ------------------------------------------------------------------------
    u_eng.heroes[0].x_fp   = px_to_fp(12'd460);
    u_eng.heroes[0].y_fp   = px_to_fp(12'd768);
    u_eng.heroes[0].lmb_cd = 12'd0;
    tb_m_tmp         = '0;
    tb_m_tmp.active  = 1'b1;
    tb_m_tmp.team    = TEAM_2P;
    tb_m_tmp.lane    = LANE_LEFT;
    tb_m_tmp.mtype   = MINION_MELEE;
    tb_m_tmp.x_fp    = px_to_fp(12'd500);
    tb_m_tmp.y_fp    = px_to_fp(12'd768);
    tb_m_tmp.hp      = 14'd800;
    tb_m_tmp.max_hp  = 14'd800;
    tb_m_tmp.atk_dmg = 12'd40;
    tb_m_flat = tb_m_tmp;
    u_eng.minions_ram[1] = tb_m_flat[$bits(minion_state_t)-2:0];
    u_eng.m_active_r[1]  = 1'b1;
    // Aim East ON the 112 px circle (screen 320 + 112 = 432, 240)
    p1_in.cursor_x = 10'd432;
    p1_in.cursor_y = 9'd240;
    step_frames(1);
    p1_in.mouse_l = 1'b1;
    step_frames(1);
    p1_in.mouse_l = 1'b0;
    step_frames(10);
    if (state_pkt.heroes[0].lmb_cd_sec !== 4'd10) begin
      $display("[FAIL] Wang LMB lmb_cd_sec=%0d (exp 10)", state_pkt.heroes[0].lmb_cd_sec);
      errs++;
    end
    if (!state_pkt.minions[1].knocked_up || state_pkt.minions[1].x < 12'd530 || state_pkt.minions[1].hp >= 12'd800) begin
      $display("[FAIL] Wang LMB did not knock back + knock up minion (ku=%0b x=%0d y=%0d hp=%0d)",
               state_pkt.minions[1].knocked_up, state_pkt.minions[1].x, state_pkt.minions[1].y, state_pkt.minions[1].hp);
      errs++;
    end
    u_eng.m_active_r[1]     = 1'b0;
    step_frames(14); // Let Wang's LMB dash finish before Test 5 AA

    // ------------------------------------------------------------------------
    // Test 4d: Overlap Towers, Skills!=Tower, AA Priority (Hero>Minion>dyy>Tower),
    //          Yang LMB Sniper Burst, and Wang SW0-7 Reload
    // ------------------------------------------------------------------------
    begin
      hp_t t0_hp0, b_hp0, w_hp0;
      logic [2:0] w_ammo0;
      // 1) Wang can walk directly onto living Tower 2 center
      u_eng.towers[2].alive = 1'b1;
      u_eng.heroes[0].x_fp  = px_to_fp(TOWER_X[2]);
      u_eng.heroes[0].y_fp  = px_to_fp(TOWER_Y[2] + 12'd4);
      u_eng.heroes[0].hp    = 14'd2600;
      u_eng.heroes[0].ammo  = WANG_MAG_SIZE;
      u_eng.heroes[0].reload_timer = 12'd0;
      p1_in.move_dy = -2'sd1;
      step_frames(2);
      p1_in.move_dy = 2'sd0;
      if (state_pkt.heroes[0].y > TOWER_Y[2] + 12'd2) begin
        $display("[FAIL] Hero blocked by Tower overlap: wang_y=%0d tower_y=%0d",
                 state_pkt.heroes[0].y, TOWER_Y[2]);
        errs++;
      end

      // 2) Wang AA in empty air does NOT waste ammo; 1-clk SW0-7 reload pulse on tick_60hz still triggers reload!
      u_eng.heroes[0].x_fp         = px_to_fp(12'd128);
      u_eng.heroes[0].y_fp         = px_to_fp(12'd768);
      u_eng.heroes[1].x_fp         = px_to_fp(12'd512);
      u_eng.heroes[1].y_fp         = px_to_fp(12'd768);
      u_eng.heroes[0].ammo         = WANG_MAG_SIZE;
      u_eng.heroes[0].aa_cd        = 12'd0;
      u_eng.heroes[0].reload_timer = 12'd0;
      p1_in.mouse_m = 1'b1;
      step_frames(1);
      p1_in.mouse_m = 1'b0;
      if (state_pkt.heroes[0].ammo !== WANG_MAG_SIZE) begin
        $display("[FAIL] Wang empty-air AA wrongly consumed ammo (%0d -> %0d)", WANG_MAG_SIZE, state_pkt.heroes[0].ammo);
        errs++;
      end
      // Now hit Tower 2 from 105 px away (verifies Wang AA 88 + Tower R 26 = 114 px < Tower range 128) -> consumes 1 ammo!
      // First verify Wang at 120 px misses Tower 2 (114 < 120 <= 128) so tank CANNOT outrange Tower!
      u_eng.heroes[0].x_fp   = px_to_fp(TOWER_X[2]);
      u_eng.heroes[0].y_fp   = px_to_fp(TOWER_Y[2] + 12'd120);
      u_eng.heroes[0].aa_cd  = 12'd0;
      u_eng.heroes[0].hp     = 14'd2600;
      u_eng.towers[2].atk_cd = 12'd0;
      w_ammo0 = state_pkt.heroes[0].ammo;
      p1_in.mouse_m = 1'b1;
      step_frames(1);
      p1_in.mouse_m = 1'b0;
      if (state_pkt.heroes[0].ammo !== w_ammo0) begin
        $display("[FAIL] Wang AA at 120px wrongly hit Tower 2 (should miss outside 114px)! ammo %0d->%0d", w_ammo0, state_pkt.heroes[0].ammo);
        errs++;
      end
      step_frames(16);
      if (u_eng.heroes[0].hp >= 14'd2600) begin
        $display("[FAIL] Tower 2 (range=128) did not shoot Wang at 120px! hp=%0d", u_eng.heroes[0].hp);
        errs++;
      end
      u_eng.heroes[0].y_fp  = px_to_fp(TOWER_Y[2] + 12'd105);
      u_eng.heroes[0].aa_cd = 12'd0;
      w_ammo0 = state_pkt.heroes[0].ammo;
      p1_in.mouse_m = 1'b1;
      step_frames(1);
      p1_in.mouse_m = 1'b0;
      if (state_pkt.heroes[0].ammo !== (w_ammo0 - 3'd1)) begin
        $display("[FAIL] Wang AA at 105px from Tower did not hit/consume ammo (%0d -> %0d)", w_ammo0, state_pkt.heroes[0].ammo);
        errs++;
      end
      // Simulate Master 1-clock reload_req pulse coincident with tick_60hz -> p1_reload_pend_r catches it!
      @(posedge clk);
      tick_60hz        = 1'b1;
      p1_in.reload_req = 1'b1;
      @(posedge clk);
      tick_60hz        = 1'b0;
      p1_in.reload_req = 1'b0;
      wait (state_pkt_ready == 1'b1);
      @(posedge clk);
      if (!state_pkt.heroes[0].reloading) begin
        $display("[FAIL] Wang 1-clk SW0-7 reload pulse on tick_60hz was missed!");
        errs++;
      end
      step_frames(72);
      if (state_pkt.heroes[0].ammo !== WANG_MAG_SIZE || state_pkt.heroes[0].reloading) begin
        $display("[FAIL] Wang reload did not restore ammo to 6 (ammo=%0d rel=%0b)",
                 state_pkt.heroes[0].ammo, state_pkt.heroes[0].reloading);
        errs++;
      end

      // 3) Wang AA priority: Minion > Boss (with Boss & Minion both inside 90 px)
      u_eng.boss.alive      = 1'b1;
      u_eng.boss.hp         = 14'd4200;
      b_hp0                 = 14'd4200;
      u_eng.heroes[0].x_fp  = px_to_fp(BOSS_SPAWN_X - 12'd40);
      u_eng.heroes[0].y_fp  = px_to_fp(BOSS_SPAWN_Y);
      u_eng.heroes[0].aa_cd = 12'd0;
      u_eng.heroes[1].x_fp  = px_to_fp(12'd192);
      u_eng.heroes[1].y_fp  = px_to_fp(12'd300);
      tb_m_tmp         = '0;
      tb_m_tmp.active  = 1'b1;
      tb_m_tmp.team    = TEAM_2P;
      tb_m_tmp.lane    = LANE_RIGHT;
      tb_m_tmp.mtype   = MINION_MELEE;
      tb_m_tmp.x_fp    = px_to_fp(BOSS_SPAWN_X - 12'd70);
      tb_m_tmp.y_fp    = px_to_fp(BOSS_SPAWN_Y);
      tb_m_tmp.hp      = 14'd800;
      tb_m_tmp.max_hp  = 14'd800;
      tb_m_tmp.atk_dmg = 12'd10;
      tb_m_flat = tb_m_tmp;
      u_eng.minions_ram[2] = tb_m_flat[$bits(minion_state_t)-2:0];
      u_eng.m_active_r[2]  = 1'b1;
      step_frames(1); // Allow minion scanner to latch wang_m_found_r
      p1_in.mouse_m = 1'b1;
      step_frames(1);
      p1_in.mouse_m = 1'b0;
      step_frames(2);
      if (u_eng.boss.hp !== b_hp0 || state_pkt.minions[2].hp >= 12'd800) begin
        $display("[FAIL] Wang AA priority Minion>Boss failed: boss_hp=%0d (exp %0d) min_hp=%0d",
                 u_eng.boss.hp, b_hp0, state_pkt.minions[2].hp);
        errs++;
      end
      u_eng.m_active_r[2] = 1'b0;

      // 4) Yang LMB sniper burst hits Wang for >= 620 dmg at Lv.1
      u_eng.subsec_cnt       = 6'd0;
      u_eng.heroes[0].x_fp   = px_to_fp(12'd512);
      u_eng.heroes[0].y_fp   = px_to_fp(12'd768);
      u_eng.heroes[0].hp     = 14'd2600;
      u_eng.heroes[0].shield = 12'd0;
      w_hp0                  = 14'd2600;
      u_eng.heroes[1].x_fp   = px_to_fp(12'd412);
      u_eng.heroes[1].y_fp   = px_to_fp(12'd768);
      u_eng.heroes[1].lmb_cd = 12'd0;
      u_eng.heroes[1].ammo   = YANG_MAG_SIZE;
      u_eng.heroes[1].reload_timer = 12'd0;
      // 2P flipped view: East (+X toward Wang) is LEFT on 2P screen (x=180, y=240)
      p2_in.cursor_x = 10'd180;
      p2_in.cursor_y = 9'd240;
      step_frames(1);
      p2_in.mouse_l = 1'b1;
      step_frames(1);
      p2_in.mouse_l = 1'b0;
      step_frames(45);
      if ((w_hp0 - u_eng.heroes[0].hp) < 14'd620) begin
        $display("[FAIL] Yang LMB sniper damage too low: dealt=%0d (exp >=620)",
                 w_hp0 - u_eng.heroes[0].hp);
        errs++;
      end

      // 5) Yang LMB skill shot aimed at Tower 0 MUST NOT damage Tower 0!
      u_eng.heroes[0].x_fp   = px_to_fp(12'd512);
      u_eng.heroes[0].y_fp   = px_to_fp(12'd1350);
      u_eng.towers[0].alive  = 1'b1;
      u_eng.towers[0].hp     = TOWER_MAX_HP;
      t0_hp0                 = TOWER_MAX_HP;
      u_eng.heroes[1].x_fp   = px_to_fp(TOWER_X[0]);
      u_eng.heroes[1].y_fp   = px_to_fp(TOWER_Y[0] - 12'd90);
      u_eng.heroes[1].lmb_cd = 12'd0;
      u_eng.heroes[1].aa_cd  = 12'd0;
      // In 2P screen (flipped), South (+Y) is UP on 2P screen -> cursor above hero (320, 100)
      p2_in.cursor_x = 10'd320;
      p2_in.cursor_y = 9'd100;
      step_frames(1);
      p2_in.mouse_l = 1'b1;
      step_frames(1);
      p2_in.mouse_l = 1'b0;
      step_frames(40);
      if (u_eng.towers[0].hp !== t0_hp0) begin
        $display("[FAIL] Yang LMB skill damaged Tower 0! hp=%0d (exp %0d)", u_eng.towers[0].hp, t0_hp0);
        errs++;
      end

      // 6) Yang AA (MMB) priority Minion>Tower, then clean transition to Tower after minion cleared
      tb_m_tmp         = '0;
      tb_m_tmp.active  = 1'b1;
      tb_m_tmp.team    = TEAM_1P;
      tb_m_tmp.lane    = LANE_LEFT;
      tb_m_tmp.mtype   = MINION_MELEE;
      tb_m_tmp.x_fp    = px_to_fp(TOWER_X[0] + 12'd40);
      tb_m_tmp.y_fp    = px_to_fp(TOWER_Y[0] - 12'd90);
      tb_m_tmp.hp      = 14'd800;
      tb_m_tmp.max_hp  = 14'd800;
      tb_m_tmp.atk_dmg = 12'd10;
      tb_m_flat = tb_m_tmp;
      u_eng.minions_ram[3] = tb_m_flat[$bits(minion_state_t)-2:0];
      u_eng.m_active_r[3]  = 1'b1;
      step_frames(1);
      p2_in.mouse_m = 1'b1;
      step_frames(1);
      p2_in.mouse_m = 1'b0;
      step_frames(15);
      if (u_eng.towers[0].hp !== t0_hp0 || state_pkt.minions[3].hp >= 12'd800) begin
        $display("[FAIL] Yang AA priority Minion>Tower failed: t0_hp=%0d (exp %0d) min_hp=%0d",
                 u_eng.towers[0].hp, t0_hp0, state_pkt.minions[3].hp);
        errs++;
      end
      u_eng.m_active_r[3] = 1'b0;
      u_eng.heroes[1].aa_cd = 12'd0;
      step_frames(2);
      p2_in.mouse_m = 1'b1;
      step_frames(1);
      p2_in.mouse_m = 1'b0;
      step_frames(20);
      if (u_eng.towers[0].hp >= t0_hp0) begin
        $display("[FAIL] Yang AA (MMB) did NOT damage Tower 0 after minion cleared! hp=%0d (before %0d)", u_eng.towers[0].hp, t0_hp0);
        errs++;
      end
    end

    // ------------------------------------------------------------------------
    // Test 4e: Fixed Hero AA Damage vs Tower (150 w/ minion, 7 no-minion 95% DR)
    //          Independent of hero level & Wang 3rd-hit proc + SW0-9 God Mode
    // ------------------------------------------------------------------------
    begin
      hp_t t_before;
      logic found_god_pop;
      // Clear any leftover minions
      for (int m = 0; m < MAX_MINIONS; m++) u_eng.m_active_r[m] = 1'b0;

      // 1) Wang Lv.1 vs Tower 2 (no_minion_dr=1 -> exact 7 dmg under 95% backdoor DR)
      u_eng.heroes[0].level        = 4'd1;
      u_eng.heroes[0].aa_hit_cnt   = 2'd0;
      u_eng.heroes[0].ammo         = WANG_MAG_SIZE;
      u_eng.heroes[0].reload_timer = 12'd0;
      u_eng.heroes[0].x_fp         = px_to_fp(TOWER_X[2]);
      u_eng.heroes[0].y_fp         = px_to_fp(TOWER_Y[2] + 12'd40);
      u_eng.heroes[0].aa_cd        = 12'd0;
      u_eng.heroes[1].x_fp         = px_to_fp(12'd192);
      u_eng.heroes[1].y_fp         = px_to_fp(12'd300);
      u_eng.towers[2].alive        = 1'b1;
      u_eng.towers[2].hp           = TOWER_MAX_HP;
      u_eng.towers[2].no_minion_dr = 1'b1;
      t_before = TOWER_MAX_HP;
      p1_in.mouse_m = 1'b1; step_frames(1); p1_in.mouse_m = 1'b0; step_frames(2);
      if ((t_before - u_eng.towers[2].hp) !== 14'd7) begin
        $display("[FAIL] Wang Lv.1 AA vs Tower (no_minion_dr=1, 95%% DR) dealt=%0d (exp 7)", t_before - u_eng.towers[2].hp);
        errs++;
      end

      // 2) Wang Lv.15 + 3rd-hit proc vs Tower 2 (with 1P minion -> no_minion_dr=0 -> exact 150 dmg!)
      tb_m_tmp        = '0;
      tb_m_tmp.active = 1'b1;
      tb_m_tmp.team   = TEAM_1P;
      tb_m_tmp.lane   = LANE_LEFT;
      tb_m_tmp.mtype  = MINION_MELEE;
      tb_m_tmp.x_fp   = px_to_fp(TOWER_X[2]);
      tb_m_tmp.y_fp   = px_to_fp(TOWER_Y[2] + 12'd30);
      tb_m_tmp.hp     = 14'd800;
      tb_m_tmp.max_hp = 14'd800;
      tb_m_flat = tb_m_tmp;
      u_eng.minions_ram[4] = tb_m_flat[$bits(minion_state_t)-2:0];
      u_eng.m_active_r[4]  = 1'b1;
      u_eng.heroes[0].level        = 4'd15;
      u_eng.heroes[0].aa_hit_cnt   = 2'd2; // 3rd-hit proc!
      u_eng.heroes[0].aa_cd        = 12'd0;
      u_eng.heroes[0].ammo         = WANG_MAG_SIZE;
      u_eng.towers[2].hp           = TOWER_MAX_HP;
      t_before = TOWER_MAX_HP;
      step_frames(1); // Update no_minion_dr <= 0
      p1_in.mouse_m = 1'b1; step_frames(1); p1_in.mouse_m = 1'b0; step_frames(2);
      if ((t_before - u_eng.towers[2].hp) !== 14'd150) begin
        $display("[FAIL] Wang Lv.15 3rd-hit AA vs Tower (w/ minion) dealt=%0d (exp 150)", t_before - u_eng.towers[2].hp);
        errs++;
      end
      u_eng.m_active_r[4] = 1'b0;

      // 3) Yang Lv.15 AA vs Tower 0 (with NO minions -> no_minion_dr=1 -> exact 7 dmg, 95.3% DR!)
      u_eng.heroes[1].level        = 4'd15;
      u_eng.heroes[1].x_fp         = px_to_fp(TOWER_X[0]);
      u_eng.heroes[1].y_fp         = px_to_fp(TOWER_Y[0] - 12'd90);
      u_eng.heroes[1].aa_cd        = 12'd0;
      u_eng.heroes[1].ammo         = YANG_MAG_SIZE;
      u_eng.towers[0].alive        = 1'b1;
      u_eng.towers[0].hp           = TOWER_MAX_HP;
      t_before = TOWER_MAX_HP;
      step_frames(1); // Update no_minion_dr <= 1
      p2_in.mouse_m = 1'b1; step_frames(1); p2_in.mouse_m = 1'b0; step_frames(16);
      if (u_eng.towers[0].no_minion_dr !== 1'b1 || (t_before - u_eng.towers[0].hp) !== 14'd7) begin
        $display("[FAIL] Yang Lv.15 AA vs Tower (NO minions, 95%% DR) dr=%0b dealt=%0d (exp 1, 7)",
                 u_eng.towers[0].no_minion_dr, t_before - u_eng.towers[0].hp);
        errs++;
      end

      // 3b) Yang Lv.15 AA vs Tower 0 with 2P minion at 136 px (OUTSIDE 128px circle)
      //     First confirm exact 136px Y-axis minion keeps no_minion_dr=1; then place at diagonal
      //     (+120, -120) (inside 128px Chebyshev square, oct_dist=165 > 128 circle!)
      //     and verify Yang AA STILL deals exact 7 dmg! Also confirm Yang at 160 px safely outranges Tower 0!
      tb_m_tmp        = '0;
      tb_m_tmp.active = 1'b1;
      tb_m_tmp.team   = TEAM_2P;
      tb_m_tmp.lane   = LANE_LEFT;
      tb_m_tmp.mtype  = MINION_MELEE;
      tb_m_tmp.x_fp   = px_to_fp(TOWER_X[0]);
      tb_m_tmp.y_fp   = px_to_fp(TOWER_Y[0] - 12'd136);
      tb_m_tmp.hp     = 14'd800;
      tb_m_tmp.max_hp = 14'd800;
      tb_m_flat = tb_m_tmp;
      u_eng.minions_ram[5] = tb_m_flat[$bits(minion_state_t)-2:0];
      u_eng.m_active_r[5]  = 1'b1;
      u_eng.towers[0].hp   = TOWER_MAX_HP;
      step_frames(1); // Refresh no_minion_dr (must STAY 1!)
      if (u_eng.towers[0].no_minion_dr !== 1'b1) begin
        $display("[FAIL] Tower no_minion_dr dropped with minion at exact 136px! dr=%0b", u_eng.towers[0].no_minion_dr);
        errs++;
      end
      tb_m_tmp.x_fp        = px_to_fp(TOWER_X[0] + 12'd120);
      tb_m_tmp.y_fp        = px_to_fp(TOWER_Y[0] - 12'd120);
      tb_m_flat            = tb_m_tmp;
      u_eng.minions_ram[5] = tb_m_flat[$bits(minion_state_t)-2:0];
      u_eng.heroes[1].x_fp   = px_to_fp(TOWER_X[0]);
      u_eng.heroes[1].y_fp   = px_to_fp(TOWER_Y[0] - 12'd160);
      u_eng.heroes[1].hp     = 14'd3940;
      u_eng.heroes[1].aa_cd  = 12'd0;
      u_eng.towers[0].atk_cd = 12'd0;
      u_eng.towers[0].hp     = TOWER_MAX_HP;
      t_before = TOWER_MAX_HP;
      step_frames(1);
      p2_in.mouse_m = 1'b1; step_frames(1); p2_in.mouse_m = 1'b0; step_frames(22);
      if (u_eng.towers[0].no_minion_dr !== 1'b1 || (t_before - u_eng.towers[0].hp) !== 14'd7) begin
        $display("[FAIL] Yang Lv.15 AA vs Tower (diag minion outside 128px circle) dr=%0b dealt=%0d (exp 1, 7)",
                 u_eng.towers[0].no_minion_dr, t_before - u_eng.towers[0].hp);
        errs++;
      end
      if (u_eng.heroes[1].hp < 14'd3940) begin
        $display("[FAIL] Tower 0 (range=128) wrongly hit Yang at 160px! yang_hp=%0d", u_eng.heroes[1].hp);
        errs++;
      end

      // 3c) Yang Lv.15 AA vs Tower 0 (with 2P minion at 60px INSIDE 80px circle -> no_minion_dr=0 -> exact 150 dmg!)
      tb_m_tmp.x_fp        = px_to_fp(TOWER_X[0]);
      tb_m_tmp.y_fp        = px_to_fp(TOWER_Y[0] - 12'd60);
      tb_m_flat            = tb_m_tmp;
      u_eng.minions_ram[5] = tb_m_flat[$bits(minion_state_t)-2:0];
      u_eng.heroes[1].aa_cd = 12'd0;
      u_eng.towers[0].hp    = TOWER_MAX_HP;
      t_before = TOWER_MAX_HP;
      step_frames(1); // Update no_minion_dr <= 0
      p2_in.mouse_m = 1'b1; step_frames(1); p2_in.mouse_m = 1'b0; step_frames(16);
      if (u_eng.towers[0].no_minion_dr !== 1'b0 || (t_before - u_eng.towers[0].hp) !== 14'd150) begin
        $display("[FAIL] Yang Lv.15 AA vs Tower (w/ minion at 60px) dr=%0b dealt=%0d (exp 0, 150)",
                 u_eng.towers[0].no_minion_dr, t_before - u_eng.towers[0].hp);
        errs++;
      end
      u_eng.m_active_r[5] = 1'b0;

      // 3d) Yang Lv.15 AA vs Nexus 0 (0 towers alive, NO minions -> exact 7 dmg, 95.3% DR!)
      u_eng.towers[0].alive       = 1'b0;
      u_eng.towers[1].alive       = 1'b0;
      u_eng.nexus[0].alive        = 1'b1;
      u_eng.nexus[0].hp           = NEXUS_MAX_HP;
      u_eng.nexus[0].alive_towers = 2'd0;
      u_eng.nexus[0].no_minion_dr = 1'b1;
      u_eng.heroes[1].x_fp        = px_to_fp(NEXUS_1P_X);
      u_eng.heroes[1].y_fp        = px_to_fp(NEXUS_1P_Y - 12'd110);
      u_eng.heroes[1].aa_cd       = 12'd0;
      t_before = NEXUS_MAX_HP;
      step_frames(1);
      p2_in.mouse_m = 1'b1; step_frames(1); p2_in.mouse_m = 1'b0; step_frames(18);
      if (u_eng.nexus[0].no_minion_dr !== 1'b1 || (t_before - u_eng.nexus[0].hp) !== 14'd7) begin
        $display("[FAIL] Yang Lv.15 AA vs Nexus (0 towers, NO minions, 95%% DR) dr=%0b dealt=%0d (exp 1, 7)",
                 u_eng.nexus[0].no_minion_dr, t_before - u_eng.nexus[0].hp);
        errs++;
      end
      u_eng.towers[0].alive = 1'b1;
      u_eng.towers[1].alive = 1'b1;

      // 4) SW0-9 God Mode (1P): invincible + auto-ammo + 1-hit Tower (4000 HP, DR=1) + popup 4095
      p1_in.god_mode               = 1'b1;
      u_eng.heroes[0].level        = 4'd1;
      u_eng.heroes[0].hp           = 14'd2600;
      u_eng.heroes[0].ammo         = 3'd1;
      u_eng.heroes[0].reload_timer = 12'd50;
      u_eng.heroes[0].x_fp         = px_to_fp(12'd512);
      u_eng.heroes[0].y_fp         = px_to_fp(12'd768);
      u_eng.heroes[0].aa_cd        = 12'd0;
      u_eng.heroes[1].x_fp         = px_to_fp(12'd412);
      u_eng.heroes[1].y_fp         = px_to_fp(12'd768);
      u_eng.heroes[1].lmb_cd       = 12'd0;
      u_eng.heroes[1].ammo         = YANG_MAG_SIZE;
      u_eng.heroes[1].reload_timer = 12'd0;
      p2_in.cursor_x = 10'd180;
      p2_in.cursor_y = 9'd240;
      step_frames(1);
      // God Mode must refill ammo & clear reload even while SW0-9 are UP
      if (state_pkt.heroes[0].ammo !== WANG_MAG_SIZE || state_pkt.heroes[0].reloading || !state_pkt.heroes[0].god_mode) begin
        $display("[FAIL] God Mode sustain failed: ammo=%0d rel=%0b god=%0b",
                 state_pkt.heroes[0].ammo, state_pkt.heroes[0].reloading, state_pkt.heroes[0].god_mode);
        errs++;
      end
      // Yang Lv.15 LMB sniper hits God Mode Wang -> Wang takes 0 dmg!
      p2_in.mouse_l = 1'b1; step_frames(1); p2_in.mouse_l = 1'b0; step_frames(40);
      if (u_eng.heroes[0].hp !== 14'd2600) begin
        $display("[FAIL] God Mode Wang took damage from Yang Lv.15 LMB! hp=%0d (exp 2600)", u_eng.heroes[0].hp);
        errs++;
      end
      // God Mode Wang 1-hits Lv.15 4800-HP Yang!
      u_eng.heroes[1].hp    = 14'd4800;
      u_eng.heroes[1].alive = 1'b1;
      u_eng.heroes[0].x_fp  = px_to_fp(12'd462);
      u_eng.heroes[0].aa_cd = 12'd0;
      p1_in.mouse_m = 1'b1; step_frames(1); p1_in.mouse_m = 1'b0; step_frames(2);
      if (u_eng.heroes[1].alive !== 1'b0) begin
        $display("[FAIL] God Mode Wang did not 1-hit Lv.15 Yang! hp=%0d", u_eng.heroes[1].hp);
        errs++;
      end
      // God Mode Wang 1-hits full 4000-HP Tower 2 even with no_minion_dr=1, popup sentinel = 4095!
      u_eng.towers[2].alive        = 1'b1;
      u_eng.towers[2].hp           = TOWER_MAX_HP;
      u_eng.towers[2].no_minion_dr = 1'b1;
      u_eng.heroes[0].x_fp         = px_to_fp(TOWER_X[2]);
      u_eng.heroes[0].y_fp         = px_to_fp(TOWER_Y[2] + 12'd40);
      u_eng.heroes[0].aa_cd        = 12'd0;
      p1_in.mouse_m = 1'b1; step_frames(1); p1_in.mouse_m = 1'b0; step_frames(2);
      found_god_pop = 1'b0;
      for (int k = 0; k < MAX_DMG_POPUPS; k++)
        if (state_pkt.dmg_popups[k].active && state_pkt.dmg_popups[k].dmg == 12'd4095) found_god_pop = 1'b1;
      if (u_eng.towers[2].alive !== 1'b0 || !found_god_pop) begin
        $display("[FAIL] God Mode 1-hit Tower failed: alive=%0b hp=%0d pop4095=%0b",
                 u_eng.towers[2].alive, u_eng.towers[2].hp, found_god_pop);
        errs++;
      end
      p1_in.god_mode = 1'b0;
    end

    // ------------------------------------------------------------------------
    // Test 4f: Strict Anti-Corner-Cut Wall Collision & No-Wall-Pass Blink/Backhop
    // ------------------------------------------------------------------------
    begin
      px_t y_pre_x;
      for (int m = 0; m < MAX_MINIONS; m++) u_eng.m_active_r[m] = 1'b0;

      // 1) Wang diagonal walk NE & SE into left curved mid-lane stone wall (rows 88..94, cols 40..45)
      u_eng.heroes[0].alive        = 1'b1;
      u_eng.heroes[0].stun_timer   = 12'd0;
      u_eng.heroes[0].x_fp         = px_to_fp(12'd312);
      u_eng.heroes[0].y_fp         = px_to_fp(12'd728); // row 91, wall at col 42..43 (x=336..351)
      u_eng.heroes[1].alive        = 1'b0;
      p1_in.move_dx = 2'sd1;
      p1_in.move_dy = -2'sd1; // NE into curved wall
      step_frames(25);
      if (state_pkt.heroes[0].x >= 12'd340) begin
        $display("[FAIL] Wang clipped NE through curved wall! x=%0d y=%0d",
                 state_pkt.heroes[0].x, state_pkt.heroes[0].y);
        errs++;
      end

      u_eng.heroes[0].x_fp = px_to_fp(12'd312);
      u_eng.heroes[0].y_fp = px_to_fp(12'd728);
      p1_in.move_dx = 2'sd1;
      p1_in.move_dy = 2'sd1; // SE into curved wall
      step_frames(25);
      p1_in.move_dx = 2'sd0;
      p1_in.move_dy = 2'sd0;
      if (state_pkt.heroes[0].x >= 12'd352 && state_pkt.heroes[0].y >= 12'd704 && state_pkt.heroes[0].y <= 12'd760) begin
        $display("[FAIL] Wang clipped SE through curved wall! x=%0d y=%0d",
                 state_pkt.heroes[0].x, state_pkt.heroes[0].y);
        errs++;
      end

      // 2) Wang LMB Dash diagonally SE into curved stone wall -> must NOT pass through wall
      u_eng.heroes[0].x_fp         = px_to_fp(12'd312);
      u_eng.heroes[0].y_fp         = px_to_fp(12'd728);
      u_eng.heroes[0].lmb_cd       = 12'd0;
      u_eng.heroes[0].ammo         = WANG_MAG_SIZE;
      u_eng.heroes[0].reload_timer = 12'd0;
      p1_in.cursor_x = 10'd420;
      p1_in.cursor_y = 9'd340;
      step_frames(1);
      p1_in.mouse_l = 1'b1; step_frames(1); p1_in.mouse_l = 1'b0;
      step_frames(18);
      if (state_pkt.heroes[0].x >= 12'd352) begin
        $display("[FAIL] Wang LMB Dash passed through curved wall! x=%0d y=%0d",
                 state_pkt.heroes[0].x, state_pkt.heroes[0].y);
        errs++;
      end

      // 3) Yang Blink (160 px) East against left curved wall -> must stop BEFORE wall (x < 336)
      u_eng.heroes[0].x_fp         = px_to_fp(12'd128);
      u_eng.heroes[0].y_fp         = px_to_fp(12'd768);
      u_eng.heroes[1].alive        = 1'b1;
      u_eng.heroes[1].level        = 4'd4;
      u_eng.heroes[1].hp           = 14'd2600;
      u_eng.heroes[1].stun_timer   = 12'd0;
      u_eng.heroes[1].mmb_cd       = 12'd0;
      u_eng.heroes[1].rmb_cd       = 12'd0;
      u_eng.heroes[1].ammo         = YANG_MAG_SIZE;
      u_eng.heroes[1].reload_timer = 12'd0;
      u_eng.heroes[1].x_fp         = px_to_fp(12'd304);
      u_eng.heroes[1].y_fp         = px_to_fp(12'd728);
      p2_in.move_dx = -2'sd1; // World East on 2P flipped view
      p2_in.move_dy = 2'sd0;
      step_frames(2);
      p2_in.move_dx = 2'sd0;
      p2_in.trigger_aa = 1'b1; step_frames(1); p2_in.trigger_aa = 1'b0; step_frames(2);
      if (state_pkt.heroes[1].x >= 12'd336) begin
        $display("[FAIL] Yang Blink passed through curved stone wall! x=%0d y=%0d",
                 state_pkt.heroes[1].x, state_pkt.heroes[1].y);
        errs++;
      end

      // 4) Yang RMB Backhop (140 px) East against left curved wall -> must stop BEFORE wall (x < 336)
      u_eng.heroes[1].x_fp   = px_to_fp(12'd304);
      u_eng.heroes[1].y_fp   = px_to_fp(12'd728);
      u_eng.heroes[1].rmb_cd = 12'd0;
      // Aim West (-X = RIGHT on 2P flipped view -> cursor 460, 240) so backhop goes East (+X) into wall
      p2_in.cursor_x = 10'd460;
      p2_in.cursor_y = 9'd240;
      step_frames(1);
      p2_in.mouse_r = 1'b1; step_frames(1); p2_in.mouse_r = 1'b0; step_frames(2);
      if (state_pkt.heroes[1].x >= 12'd336) begin
        $display("[FAIL] Yang RMB Backhop passed through curved stone wall! x=%0d y=%0d",
                 state_pkt.heroes[1].x, state_pkt.heroes[1].y);
        errs++;
      end

      // 4b) Yang Blink SE from (312, 690) toward curved mid wall (previous 16-step leak jumped to 447, 780!)
      u_eng.heroes[1].x_fp   = px_to_fp(12'd312);
      u_eng.heroes[1].y_fp   = px_to_fp(12'd690);
      u_eng.heroes[1].mmb_cd = 12'd0;
      p2_in.move_dx = -2'sd1; // World East on 2P flipped view
      p2_in.move_dy = -2'sd1; // World South on 2P flipped view -> SE
      step_frames(2);
      p2_in.move_dx = 2'sd0;
      p2_in.move_dy = 2'sd0;
      p2_in.trigger_aa = 1'b1; step_frames(1); p2_in.trigger_aa = 1'b0; step_frames(2);
      if (state_pkt.heroes[1].x >= 12'd336 && state_pkt.heroes[1].y >= 12'd704) begin
        $display("[FAIL] Yang SE Blink leaked across curved mid wall! x=%0d y=%0d",
                 state_pkt.heroes[1].x, state_pkt.heroes[1].y);
        errs++;
      end

      // 5) Yang Blink East in open mid corridor (420 -> ~580) still travels cleanly!
      u_eng.heroes[1].x_fp   = px_to_fp(12'd420);
      u_eng.heroes[1].y_fp   = px_to_fp(12'd768);
      u_eng.heroes[1].mmb_cd = 12'd0;
      y_pre_x = 12'd420;
      p2_in.move_dx = -2'sd1; // World East
      step_frames(2);
      p2_in.move_dx = 2'sd0;
      p2_in.trigger_aa = 1'b1; step_frames(1); p2_in.trigger_aa = 1'b0; step_frames(2);
      if (state_pkt.heroes[1].x < y_pre_x + 12'd140) begin
        $display("[FAIL] Yang open-lane Blink too short: %0d -> %0d", y_pre_x, state_pkt.heroes[1].x);
        errs++;
      end
    end

    // ------------------------------------------------------------------------
    // Test 5: 2P Nexus Destruction via God Mode (even with 2 towers alive!) -> PHASE_WIN_1P
    // ------------------------------------------------------------------------
    u_eng.towers[2].alive        = 1'b1;
    u_eng.towers[3].alive        = 1'b1;
    u_eng.nexus[1].alive         = 1'b1;
    u_eng.nexus[1].hp            = NEXUS_MAX_HP;
    u_eng.nexus[1].alive_towers  = 2'd2;
    u_eng.nexus[1].no_minion_dr  = 1'b1;
    u_eng.heroes[1].x_fp  = px_to_fp(12'd192); // Move Yang away so Wang hits Nexus
    u_eng.heroes[1].y_fp  = px_to_fp(12'd768);
    u_eng.heroes[0].x_fp  = px_to_fp(NEXUS_2P_X);
    u_eng.heroes[0].y_fp  = px_to_fp(NEXUS_2P_Y + 12'd40);
    u_eng.heroes[0].aa_cd = 12'd0;
    p1_in.god_mode        = 1'b1;
    step_frames(1);

    p1_in.mouse_m = 1'b1;
    step_frames(1);
    p1_in.mouse_m = 1'b0;
    step_frames(2);
    p1_in.god_mode = 1'b0;

    if (state_pkt.phase !== PHASE_WIN_1P) begin
      $display("[FAIL] Nexus destruction did not trigger PHASE_WIN_1P (phase=%0d hp=%0d)",
               state_pkt.phase, state_pkt.nexus_hp[1]);
      errs++;
    end

    if (errs == 0)
      $display("[PASS] tb_combat_e2e: Arbiter DR, Blind/Interrupt, Kill/EXP/Respawn, Boss/Vanguard & Victory verified (0 errors)!");
    else
      $fatal(1, "tb_combat_e2e failed with %0d errors", errs);

    $finish;
  end

endmodule : tb_combat_e2e
