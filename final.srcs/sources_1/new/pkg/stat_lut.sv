// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : stat_lut
// File    : rtl/pkg/stat_lut.sv
// Author  : 高全懋 (Group 13)
// Tool    : Xilinx Vivado 2022.1+ (SystemVerilog-2012)
// Desc    : Pure combinational Lv.1-15 Hero Stat, Skill Cooldown, EXP Curve,
//           and Precomputed Percentage Heal/Shield LUT.
//           Zero latency, zero DSP dividers — synthesizes to small Artix-7 LUTs.
// ============================================================================

`timescale 1ns / 1ps

module stat_lut (
  input  game_pkg::hero_id_e    hero_id, // HERO_WANG (1P) or HERO_YANG (2P)
  input  game_pkg::level_t      level,   // 1..15 (0 is safely clamped to 1)
  output game_pkg::hero_stats_t stats    // Full packed stat bundle for requested hero/level
);
  import game_pkg::*;

  level_t lvl_safe;
  always_comb begin
    lvl_safe = (level == 4'd0) ? MIN_LEVEL : level;
  end

  exp_t    exp_next_val;
  exp_t    kill_exp_val;
  tick12_t respawn_val;

  always_comb begin
    unique case (lvl_safe)
      4'd1:  begin exp_next_val = 12'd180; kill_exp_val = 12'd235; respawn_val = 12'd300; end // 5s
      4'd2:  begin exp_next_val = 12'd240; kill_exp_val = 12'd270; respawn_val = 12'd360; end // 6s
      4'd3:  begin exp_next_val = 12'd300; kill_exp_val = 12'd305; respawn_val = 12'd420; end // 7s
      4'd4:  begin exp_next_val = 12'd360; kill_exp_val = 12'd340; respawn_val = 12'd480; end // 8s
      4'd5:  begin exp_next_val = 12'd420; kill_exp_val = 12'd375; respawn_val = 12'd540; end // 9s
      4'd6:  begin exp_next_val = 12'd480; kill_exp_val = 12'd410; respawn_val = 12'd600; end // 10s
      4'd7:  begin exp_next_val = 12'd540; kill_exp_val = 12'd445; respawn_val = 12'd660; end // 11s
      4'd8:  begin exp_next_val = 12'd600; kill_exp_val = 12'd480; respawn_val = 12'd720; end // 12s
      4'd9:  begin exp_next_val = 12'd660; kill_exp_val = 12'd515; respawn_val = 12'd780; end // 13s
      4'd10:  begin exp_next_val = 12'd720; kill_exp_val = 12'd550; respawn_val = 12'd840; end // 14s
      4'd11:  begin exp_next_val = 12'd780; kill_exp_val = 12'd585; respawn_val = 12'd900; end // 15s
      4'd12:  begin exp_next_val = 12'd840; kill_exp_val = 12'd620; respawn_val = 12'd960; end // 16s
      4'd13:  begin exp_next_val = 12'd900; kill_exp_val = 12'd655; respawn_val = 12'd1020; end // 17s
      4'd14:  begin exp_next_val = 12'd980; kill_exp_val = 12'd690; respawn_val = 12'd1080; end // 18s
      4'd15:  begin exp_next_val = 12'd0; kill_exp_val = 12'd725; respawn_val = 12'd1140; end // 19s
      default: begin exp_next_val = 12'd180; kill_exp_val = 12'd235; respawn_val = 12'd300; end
    endcase
  end

  // Per-level linear formulas (d = lvl - 1):
  //   Wang: HP=2600+260*d (2600..6240), Regen=6+d, AA=240+28*d,
  //         LMB=380+42*d, RMB_burn=120+18*d, 6% maxHP burst, 8% shield
  //   Yang: HP=2000+200*d (2000..4800), Regen=5+d, AA=160+20*d,
  //         LMB=620+68*d (sniper), RMB=480+52*d
  //   Shared: Fountain=18%/s, Medpack=12%, BossKill=15%
  always_comb begin
    stats = '0;
    stats.rmb_unlocked    = (lvl_safe >= RMB_UNLOCK_LEVEL);
    stats.exp_to_next     = exp_next_val;
    stats.kill_exp_reward = kill_exp_val;
    stats.respawn_ticks   = respawn_val;

    if (hero_id == HERO_WANG) begin
      stats.mmb_cd_ticks = WANG_MMB_CD_TICKS; // 35.0s = 2100 ticks
      unique case (lvl_safe)
        4'd1: begin
          stats.max_hp               = 14'd2600;
          stats.hp_regen_ps          = 8'd6;
          stats.aa_dmg               = 12'd240;
          stats.lmb_dmg              = 12'd380;
          stats.lmb_cd_ticks         = 12'd600;
          stats.rmb_dmg              = 12'd120;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd156;
          stats.wang_shield_hp       = 12'd208;
          stats.wang_burn_minion_dmg = 12'd156;
          stats.fountain_heal_ps     = 14'd468;
          stats.medpack_heal         = 14'd312;
          stats.boss_kill_heal       = 14'd390;
        end
        4'd2: begin
          stats.max_hp               = 14'd2860;
          stats.hp_regen_ps          = 8'd7;
          stats.aa_dmg               = 12'd268;
          stats.lmb_dmg              = 12'd422;
          stats.lmb_cd_ticks         = 12'd600;
          stats.rmb_dmg              = 12'd138;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd171;
          stats.wang_shield_hp       = 12'd228;
          stats.wang_burn_minion_dmg = 12'd179;
          stats.fountain_heal_ps     = 14'd514;
          stats.medpack_heal         = 14'd343;
          stats.boss_kill_heal       = 14'd429;
        end
        4'd3: begin
          stats.max_hp               = 14'd3120;
          stats.hp_regen_ps          = 8'd8;
          stats.aa_dmg               = 12'd296;
          stats.lmb_dmg              = 12'd464;
          stats.lmb_cd_ticks         = 12'd600;
          stats.rmb_dmg              = 12'd156;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd187;
          stats.wang_shield_hp       = 12'd249;
          stats.wang_burn_minion_dmg = 12'd202;
          stats.fountain_heal_ps     = 14'd561;
          stats.medpack_heal         = 14'd374;
          stats.boss_kill_heal       = 14'd468;
        end
        4'd4: begin
          stats.max_hp               = 14'd3380;
          stats.hp_regen_ps          = 8'd9;
          stats.aa_dmg               = 12'd324;
          stats.lmb_dmg              = 12'd506;
          stats.lmb_cd_ticks         = 12'd552;
          stats.rmb_dmg              = 12'd174;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd202;
          stats.wang_shield_hp       = 12'd270;
          stats.wang_burn_minion_dmg = 12'd226;
          stats.fountain_heal_ps     = 14'd608;
          stats.medpack_heal         = 14'd405;
          stats.boss_kill_heal       = 14'd507;
        end
        4'd5: begin
          stats.max_hp               = 14'd3640;
          stats.hp_regen_ps          = 8'd10;
          stats.aa_dmg               = 12'd352;
          stats.lmb_dmg              = 12'd548;
          stats.lmb_cd_ticks         = 12'd552;
          stats.rmb_dmg              = 12'd192;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd218;
          stats.wang_shield_hp       = 12'd291;
          stats.wang_burn_minion_dmg = 12'd249;
          stats.fountain_heal_ps     = 14'd655;
          stats.medpack_heal         = 14'd436;
          stats.boss_kill_heal       = 14'd546;
        end
        4'd6: begin
          stats.max_hp               = 14'd3900;
          stats.hp_regen_ps          = 8'd11;
          stats.aa_dmg               = 12'd380;
          stats.lmb_dmg              = 12'd590;
          stats.lmb_cd_ticks         = 12'd552;
          stats.rmb_dmg              = 12'd210;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd234;
          stats.wang_shield_hp       = 12'd312;
          stats.wang_burn_minion_dmg = 12'd273;
          stats.fountain_heal_ps     = 14'd702;
          stats.medpack_heal         = 14'd468;
          stats.boss_kill_heal       = 14'd585;
        end
        4'd7: begin
          stats.max_hp               = 14'd4160;
          stats.hp_regen_ps          = 8'd12;
          stats.aa_dmg               = 12'd408;
          stats.lmb_dmg              = 12'd632;
          stats.lmb_cd_ticks         = 12'd552;
          stats.rmb_dmg              = 12'd228;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd249;
          stats.wang_shield_hp       = 12'd332;
          stats.wang_burn_minion_dmg = 12'd296;
          stats.fountain_heal_ps     = 14'd748;
          stats.medpack_heal         = 14'd499;
          stats.boss_kill_heal       = 14'd624;
        end
        4'd8: begin
          stats.max_hp               = 14'd4420;
          stats.hp_regen_ps          = 8'd13;
          stats.aa_dmg               = 12'd436;
          stats.lmb_dmg              = 12'd674;
          stats.lmb_cd_ticks         = 12'd504;
          stats.rmb_dmg              = 12'd246;
          stats.rmb_cd_ticks         = 12'd540;
          stats.wang_pct4_hp         = 12'd265;
          stats.wang_shield_hp       = 12'd353;
          stats.wang_burn_minion_dmg = 12'd319;
          stats.fountain_heal_ps     = 14'd795;
          stats.medpack_heal         = 14'd530;
          stats.boss_kill_heal       = 14'd663;
        end
        4'd9: begin
          stats.max_hp               = 14'd4680;
          stats.hp_regen_ps          = 8'd14;
          stats.aa_dmg               = 12'd464;
          stats.lmb_dmg              = 12'd716;
          stats.lmb_cd_ticks         = 12'd504;
          stats.rmb_dmg              = 12'd264;
          stats.rmb_cd_ticks         = 12'd540;
          stats.wang_pct4_hp         = 12'd280;
          stats.wang_shield_hp       = 12'd374;
          stats.wang_burn_minion_dmg = 12'd343;
          stats.fountain_heal_ps     = 14'd842;
          stats.medpack_heal         = 14'd561;
          stats.boss_kill_heal       = 14'd702;
        end
        4'd10: begin
          stats.max_hp               = 14'd4940;
          stats.hp_regen_ps          = 8'd15;
          stats.aa_dmg               = 12'd492;
          stats.lmb_dmg              = 12'd758;
          stats.lmb_cd_ticks         = 12'd504;
          stats.rmb_dmg              = 12'd282;
          stats.rmb_cd_ticks         = 12'd540;
          stats.wang_pct4_hp         = 12'd296;
          stats.wang_shield_hp       = 12'd395;
          stats.wang_burn_minion_dmg = 12'd366;
          stats.fountain_heal_ps     = 14'd889;
          stats.medpack_heal         = 14'd592;
          stats.boss_kill_heal       = 14'd741;
        end
        4'd11: begin
          stats.max_hp               = 14'd5200;
          stats.hp_regen_ps          = 8'd16;
          stats.aa_dmg               = 12'd520;
          stats.lmb_dmg              = 12'd800;
          stats.lmb_cd_ticks         = 12'd504;
          stats.rmb_dmg              = 12'd300;
          stats.rmb_cd_ticks         = 12'd540;
          stats.wang_pct4_hp         = 12'd312;
          stats.wang_shield_hp       = 12'd416;
          stats.wang_burn_minion_dmg = 12'd390;
          stats.fountain_heal_ps     = 14'd936;
          stats.medpack_heal         = 14'd624;
          stats.boss_kill_heal       = 14'd780;
        end
        4'd12: begin
          stats.max_hp               = 14'd5460;
          stats.hp_regen_ps          = 8'd17;
          stats.aa_dmg               = 12'd548;
          stats.lmb_dmg              = 12'd842;
          stats.lmb_cd_ticks         = 12'd456;
          stats.rmb_dmg              = 12'd318;
          stats.rmb_cd_ticks         = 12'd492;
          stats.wang_pct4_hp         = 12'd327;
          stats.wang_shield_hp       = 12'd436;
          stats.wang_burn_minion_dmg = 12'd413;
          stats.fountain_heal_ps     = 14'd982;
          stats.medpack_heal         = 14'd655;
          stats.boss_kill_heal       = 14'd819;
        end
        4'd13: begin
          stats.max_hp               = 14'd5720;
          stats.hp_regen_ps          = 8'd18;
          stats.aa_dmg               = 12'd576;
          stats.lmb_dmg              = 12'd884;
          stats.lmb_cd_ticks         = 12'd456;
          stats.rmb_dmg              = 12'd336;
          stats.rmb_cd_ticks         = 12'd492;
          stats.wang_pct4_hp         = 12'd343;
          stats.wang_shield_hp       = 12'd457;
          stats.wang_burn_minion_dmg = 12'd436;
          stats.fountain_heal_ps     = 14'd1029;
          stats.medpack_heal         = 14'd686;
          stats.boss_kill_heal       = 14'd858;
        end
        4'd14: begin
          stats.max_hp               = 14'd5980;
          stats.hp_regen_ps          = 8'd19;
          stats.aa_dmg               = 12'd604;
          stats.lmb_dmg              = 12'd926;
          stats.lmb_cd_ticks         = 12'd456;
          stats.rmb_dmg              = 12'd354;
          stats.rmb_cd_ticks         = 12'd492;
          stats.wang_pct4_hp         = 12'd358;
          stats.wang_shield_hp       = 12'd478;
          stats.wang_burn_minion_dmg = 12'd460;
          stats.fountain_heal_ps     = 14'd1076;
          stats.medpack_heal         = 14'd717;
          stats.boss_kill_heal       = 14'd897;
        end
        4'd15: begin
          stats.max_hp               = 14'd6240;
          stats.hp_regen_ps          = 8'd20;
          stats.aa_dmg               = 12'd632;
          stats.lmb_dmg              = 12'd968;
          stats.lmb_cd_ticks         = 12'd420;
          stats.rmb_dmg              = 12'd372;
          stats.rmb_cd_ticks         = 12'd450;
          stats.wang_pct4_hp         = 12'd374;
          stats.wang_shield_hp       = 12'd499;
          stats.wang_burn_minion_dmg = 12'd483;
          stats.fountain_heal_ps     = 14'd1123;
          stats.medpack_heal         = 14'd748;
          stats.boss_kill_heal       = 14'd936;
        end
        default: begin
          stats.max_hp               = 14'd2600;
          stats.hp_regen_ps          = 8'd6;
          stats.aa_dmg               = 12'd240;
          stats.lmb_dmg              = 12'd380;
          stats.lmb_cd_ticks         = 12'd600;
          stats.rmb_dmg              = 12'd120;
          stats.rmb_cd_ticks         = 12'd600;
          stats.wang_pct4_hp         = 12'd156;
          stats.wang_shield_hp       = 12'd208;
          stats.wang_burn_minion_dmg = 12'd156;
          stats.fountain_heal_ps     = 14'd468;
          stats.medpack_heal         = 14'd312;
          stats.boss_kill_heal       = 14'd390;
        end
      endcase
    end else begin
      stats.mmb_cd_ticks = YANG_MMB_CD_TICKS; // 30.0s = 1800 ticks
      unique case (lvl_safe)
        4'd1: begin
          stats.max_hp           = 14'd2000;
          stats.hp_regen_ps      = 8'd5;
          stats.aa_dmg           = 12'd160;
          stats.lmb_dmg          = 12'd620;
          stats.lmb_cd_ticks     = 12'd108;
          stats.rmb_dmg          = 12'd480;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd360;
          stats.medpack_heal     = 14'd240;
          stats.boss_kill_heal   = 14'd300;
        end
        4'd2: begin
          stats.max_hp           = 14'd2200;
          stats.hp_regen_ps      = 8'd6;
          stats.aa_dmg           = 12'd180;
          stats.lmb_dmg          = 12'd688;
          stats.lmb_cd_ticks     = 12'd108;
          stats.rmb_dmg          = 12'd532;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd396;
          stats.medpack_heal     = 14'd264;
          stats.boss_kill_heal   = 14'd330;
        end
        4'd3: begin
          stats.max_hp           = 14'd2400;
          stats.hp_regen_ps      = 8'd7;
          stats.aa_dmg           = 12'd200;
          stats.lmb_dmg          = 12'd756;
          stats.lmb_cd_ticks     = 12'd108;
          stats.rmb_dmg          = 12'd584;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd432;
          stats.medpack_heal     = 14'd288;
          stats.boss_kill_heal   = 14'd360;
        end
        4'd4: begin
          stats.max_hp           = 14'd2600;
          stats.hp_regen_ps      = 8'd8;
          stats.aa_dmg           = 12'd220;
          stats.lmb_dmg          = 12'd824;
          stats.lmb_cd_ticks     = 12'd96;
          stats.rmb_dmg          = 12'd636;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd468;
          stats.medpack_heal     = 14'd312;
          stats.boss_kill_heal   = 14'd390;
        end
        4'd5: begin
          stats.max_hp           = 14'd2800;
          stats.hp_regen_ps      = 8'd9;
          stats.aa_dmg           = 12'd240;
          stats.lmb_dmg          = 12'd892;
          stats.lmb_cd_ticks     = 12'd96;
          stats.rmb_dmg          = 12'd688;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd504;
          stats.medpack_heal     = 14'd336;
          stats.boss_kill_heal   = 14'd420;
        end
        4'd6: begin
          stats.max_hp           = 14'd3000;
          stats.hp_regen_ps      = 8'd10;
          stats.aa_dmg           = 12'd260;
          stats.lmb_dmg          = 12'd960;
          stats.lmb_cd_ticks     = 12'd96;
          stats.rmb_dmg          = 12'd740;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd540;
          stats.medpack_heal     = 14'd360;
          stats.boss_kill_heal   = 14'd450;
        end
        4'd7: begin
          stats.max_hp           = 14'd3200;
          stats.hp_regen_ps      = 8'd11;
          stats.aa_dmg           = 12'd280;
          stats.lmb_dmg          = 12'd1028;
          stats.lmb_cd_ticks     = 12'd96;
          stats.rmb_dmg          = 12'd792;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd576;
          stats.medpack_heal     = 14'd384;
          stats.boss_kill_heal   = 14'd480;
        end
        4'd8: begin
          stats.max_hp           = 14'd3400;
          stats.hp_regen_ps      = 8'd12;
          stats.aa_dmg           = 12'd300;
          stats.lmb_dmg          = 12'd1096;
          stats.lmb_cd_ticks     = 12'd84;
          stats.rmb_dmg          = 12'd844;
          stats.rmb_cd_ticks     = 12'd720;
          stats.fountain_heal_ps = 14'd612;
          stats.medpack_heal     = 14'd408;
          stats.boss_kill_heal   = 14'd510;
        end
        4'd9: begin
          stats.max_hp           = 14'd3600;
          stats.hp_regen_ps      = 8'd13;
          stats.aa_dmg           = 12'd320;
          stats.lmb_dmg          = 12'd1164;
          stats.lmb_cd_ticks     = 12'd84;
          stats.rmb_dmg          = 12'd896;
          stats.rmb_cd_ticks     = 12'd720;
          stats.fountain_heal_ps = 14'd648;
          stats.medpack_heal     = 14'd432;
          stats.boss_kill_heal   = 14'd540;
        end
        4'd10: begin
          stats.max_hp           = 14'd3800;
          stats.hp_regen_ps      = 8'd14;
          stats.aa_dmg           = 12'd340;
          stats.lmb_dmg          = 12'd1232;
          stats.lmb_cd_ticks     = 12'd84;
          stats.rmb_dmg          = 12'd948;
          stats.rmb_cd_ticks     = 12'd720;
          stats.fountain_heal_ps = 14'd684;
          stats.medpack_heal     = 14'd456;
          stats.boss_kill_heal   = 14'd570;
        end
        4'd11: begin
          stats.max_hp           = 14'd4000;
          stats.hp_regen_ps      = 8'd15;
          stats.aa_dmg           = 12'd360;
          stats.lmb_dmg          = 12'd1300;
          stats.lmb_cd_ticks     = 12'd84;
          stats.rmb_dmg          = 12'd1000;
          stats.rmb_cd_ticks     = 12'd720;
          stats.fountain_heal_ps = 14'd720;
          stats.medpack_heal     = 14'd480;
          stats.boss_kill_heal   = 14'd600;
        end
        4'd12: begin
          stats.max_hp           = 14'd4200;
          stats.hp_regen_ps      = 8'd16;
          stats.aa_dmg           = 12'd380;
          stats.lmb_dmg          = 12'd1368;
          stats.lmb_cd_ticks     = 12'd72;
          stats.rmb_dmg          = 12'd1052;
          stats.rmb_cd_ticks     = 12'd630;
          stats.fountain_heal_ps = 14'd756;
          stats.medpack_heal     = 14'd504;
          stats.boss_kill_heal   = 14'd630;
        end
        4'd13: begin
          stats.max_hp           = 14'd4400;
          stats.hp_regen_ps      = 8'd17;
          stats.aa_dmg           = 12'd400;
          stats.lmb_dmg          = 12'd1436;
          stats.lmb_cd_ticks     = 12'd72;
          stats.rmb_dmg          = 12'd1104;
          stats.rmb_cd_ticks     = 12'd630;
          stats.fountain_heal_ps = 14'd792;
          stats.medpack_heal     = 14'd528;
          stats.boss_kill_heal   = 14'd660;
        end
        4'd14: begin
          stats.max_hp           = 14'd4600;
          stats.hp_regen_ps      = 8'd18;
          stats.aa_dmg           = 12'd420;
          stats.lmb_dmg          = 12'd1504;
          stats.lmb_cd_ticks     = 12'd72;
          stats.rmb_dmg          = 12'd1156;
          stats.rmb_cd_ticks     = 12'd630;
          stats.fountain_heal_ps = 14'd828;
          stats.medpack_heal     = 14'd552;
          stats.boss_kill_heal   = 14'd690;
        end
        4'd15: begin
          stats.max_hp           = 14'd4800;
          stats.hp_regen_ps      = 8'd19;
          stats.aa_dmg           = 12'd440;
          stats.lmb_dmg          = 12'd1572;
          stats.lmb_cd_ticks     = 12'd72;
          stats.rmb_dmg          = 12'd1208;
          stats.rmb_cd_ticks     = 12'd540;
          stats.fountain_heal_ps = 14'd864;
          stats.medpack_heal     = 14'd576;
          stats.boss_kill_heal   = 14'd720;
        end
        default: begin
          stats.max_hp           = 14'd2000;
          stats.hp_regen_ps      = 8'd5;
          stats.aa_dmg           = 12'd160;
          stats.lmb_dmg          = 12'd620;
          stats.lmb_cd_ticks     = 12'd108;
          stats.rmb_dmg          = 12'd480;
          stats.rmb_cd_ticks     = 12'd840;
          stats.fountain_heal_ps = 14'd360;
          stats.medpack_heal     = 14'd240;
          stats.boss_kill_heal   = 14'd300;
        end
      endcase
    end
  end

endmodule : stat_lut
