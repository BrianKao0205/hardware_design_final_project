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
    u_sraw_dmg = 12'd1000; u_is_nex = 1'b1; u_alive_t = 2'd2; u_no_min = 1'b1; u_scur_hp = 14'd1500;
    #2;
    // Fragile 1000 * 147 >> 7 = 1148; Shield absorbs 400 -> 748 HP dmg -> 2252 HP
    if (u_new_sh !== 12'd0 || u_new_hp !== 14'd2252 || u_kh !== 1'b0) begin
      $display("[FAIL] Arbiter Fragile+Shield: sh=%0d hp=%0d (exp 0, 2252)", u_new_sh, u_new_hp);
      errs++;
    end
    // Nexus 2-tower (90% DR -> *13>>7 = 101) * no-minion (60% DR -> *51>>7 = 40) -> 1460 HP
    if (u_snew_hp !== 14'd1460 || u_ks !== 1'b0) begin
      $display("[FAIL] Arbiter Nexus 90%%+60%% DR: hp=%0d (exp 1460)", u_snew_hp);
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

      // 2) Wang SW0-7 ammo consumption & reload back to 6
      w_ammo0 = state_pkt.heroes[0].ammo;
      u_eng.heroes[0].aa_cd = 12'd0;
      p1_in.mouse_m = 1'b1;
      step_frames(1);
      p1_in.mouse_m = 1'b0;
      if (state_pkt.heroes[0].ammo !== (w_ammo0 - 3'd1)) begin
        $display("[FAIL] Wang AA did not consume ammo (%0d -> %0d)", w_ammo0, state_pkt.heroes[0].ammo);
        errs++;
      end
      p1_in.reload_req = 1'b1;
      step_frames(1);
      p1_in.reload_req = 1'b0;
      if (!state_pkt.heroes[0].reloading) begin
        $display("[FAIL] Wang SW0-7 reload did not start!");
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
    // Test 5: 2P Nexus Destruction -> PHASE_WIN_1P
    // ------------------------------------------------------------------------
    u_eng.towers[2].alive = 1'b0;
    u_eng.towers[3].alive = 1'b0;
    u_eng.nexus[1].hp     = 14'd50;
    u_eng.heroes[1].x_fp  = px_to_fp(12'd192); // Move Yang away so Wang hits Nexus
    u_eng.heroes[1].y_fp  = px_to_fp(12'd768);
    u_eng.heroes[0].x_fp  = px_to_fp(NEXUS_2P_X);
    u_eng.heroes[0].y_fp  = px_to_fp(NEXUS_2P_Y + 12'd40);
    u_eng.heroes[0].aa_cd = 12'd0;

    p1_in.mouse_m = 1'b1;
    step_frames(1);
    p1_in.mouse_m = 1'b0;
    step_frames(2);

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
