// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : board_ui (+ embedded audio_synth)
// File    : final.srcs/sources_1/new/ui/board_ui.sv
// Author  : 高全懋 / 蘇昱亘 (Group 13)
// Desc    : Drives Basys 3 Onboard UI & Pmod AMP2 Audio:
//           - 4-Digit 7-Seg: Hero Current HP
//           - LED0-15: 2P Ammo Gauge (LED0-5), Skill Ready, Reload/Blind, Link OK
//           - Multi-channel Chiptune BGM + 16 Distinct Skill/Combat/UI SFX
//             (SW12 = Mute toggle; works identically on BOTH Master & Slave!)
// ============================================================================
`timescale 1ns / 1ps

module board_ui #(
  parameter bit IS_SLAVE_2P = 1'b0 // 0: Master 1P, 1: Slave 2P (LED0-5 Ammo)
)(
  input  logic                  clk,
  input  logic                  rst_n,
  input  game_pkg::hp_t         hero_hp,
  input  logic [2:0]            ammo_cnt,
  input  logic [2:0]            skill_ready_mask,
  input  logic                  reloading,
  input  logic                  sw_all_up,
  input  logic                  blinded,
  input  logic                  boss_alive,
  input  logic                  link_ok,
  input  logic                  sfx_attack,
  input  logic                  sfx_skill,
  input  logic                  sfx_kill,
  input  logic [2:0]            mouse_btns, // {MMB, RMB, LMB} live indicator on Master LED13..11
  input  logic                  mute_sw       = 1'b0,
  input  game_pkg::game_phase_e game_phase    = game_pkg::PHASE_PLAY,
  input  logic                  viewer_alive  = 1'b1,
  input  game_pkg::hero_anim_e  h0_anim       = game_pkg::ANIM_IDLE,
  input  logic [1:0]            h0_aa_cnt     = 2'd0,
  input  game_pkg::hero_anim_e  h1_anim       = game_pkg::ANIM_IDLE,
  input  logic                  h1_reloading  = 1'b0,
  input  logic [3:0]            towers_alive  = 4'b1111,
  input  logic [2:0]            pop_active    = 3'b000,
  input  logic                  ui_click      = 1'b0,
  output logic [3:0]            seg7_an,
  output logic [6:0]            seg7_seg,
  output logic [15:0]           led,
  output logic                  audio_mclk,
  output logic                  audio_lrck,
  output logic                  audio_sck,
  output logic                  audio_sdin
);
  import game_pkg::*;

  // 7-Segment HP Display
  seg7_driver u_seg7 (
    .clk   (clk),
    .rst_n (rst_n),
    .value (hero_hp),
    .an    (seg7_an),
    .seg   (seg7_seg)
  );

  // Blink clock (~6 Hz) for reload / blind status LEDs
  logic [23:0] blink_cnt;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) blink_cnt <= 24'd0;
    else        blink_cnt <= blink_cnt + 24'd1;
  end
  logic blink_bit;
  assign blink_bit = blink_cnt[23];

  // LED Status Mapping (Unified across 1P Master & 2P Slave: both use SW0-7 6-charge reload)
  always_comb begin
    led       = 16'd0;
    led[0]    = (ammo_cnt >= 3'd1);
    led[1]    = (ammo_cnt >= 3'd2);
    led[2]    = (ammo_cnt >= 3'd3);
    led[3]    = (ammo_cnt >= 3'd4);
    led[4]    = (ammo_cnt >= 3'd5);
    led[5]    = (ammo_cnt >= 3'd6);
    led[6]    = reloading ? blink_bit : 1'b0;
    led[7]    = sw_all_up;
    led[10:8] = skill_ready_mask;
    led[11]   = blinded ? blink_bit : 1'b0;
    led[12]   = boss_alive;
    led[13]   = mouse_btns[0]; // Live LMB indicator for quick mouse sanity check
    led[14]   = mute_sw;
    led[15]   = link_ok;
  end

  // Multi-channel Hardware BGM + 16-SFX Chiptune Synth (0 BRAM, 0 DSPs!)
  audio_synth #(
    .IS_PLAYER_2P (IS_SLAVE_2P)
  ) u_audio (
    .clk          (clk),
    .rst_n        (rst_n),
    .mute         (mute_sw),
    .game_phase   (game_phase),
    .viewer_alive (viewer_alive),
    .h0_anim      (h0_anim),
    .h0_aa_cnt    (h0_aa_cnt),
    .h1_anim      (h1_anim),
    .h1_reloading (h1_reloading),
    .towers_alive (towers_alive),
    .boss_alive   (boss_alive),
    .pop_active   (pop_active),
    .sfx_kill_in  (sfx_kill),
    .sfx_atk_in   (sfx_attack),
    .sfx_skl_in   (sfx_skill),
    .ui_click_in  (ui_click),
    .audio_mclk   (audio_mclk),
    .audio_lrck   (audio_lrck),
    .audio_sck    (audio_sck),
    .audio_sdin   (audio_sdin)
  );

endmodule : board_ui

// ============================================================================
// Pure-RTL Chiptune BGM + 16-SFX Synthesizer (48.8 kHz sample / Pmod I2S CS4344)
// Voices: Lead pulse + Bass square + LFSR percussion/noise + SFX pitch sweep
// Output: 25 MHz MCLK, 195.3 kHz LRCK (128x Quad-Speed), Internal SCK=1, 16-bit I2S
// ============================================================================
module audio_synth #(
  parameter bit IS_PLAYER_2P = 1'b0
)(
  input  logic                  clk,
  input  logic                  rst_n,
  input  logic                  mute,
  input  game_pkg::game_phase_e game_phase,
  input  logic                  viewer_alive,
  input  game_pkg::hero_anim_e  h0_anim,
  input  logic [1:0]            h0_aa_cnt,
  input  game_pkg::hero_anim_e  h1_anim,
  input  logic                  h1_reloading,
  input  logic [3:0]            towers_alive,
  input  logic                  boss_alive,
  input  logic [2:0]            pop_active,
  input  logic                  sfx_kill_in,
  input  logic                  sfx_atk_in,
  input  logic                  sfx_skl_in,
  input  logic                  ui_click_in,
  output logic                  audio_mclk,
  output logic                  audio_lrck,
  output logic                  audio_sck,
  output logic                  audio_sdin
);
  import game_pkg::*;

  // Sample tick: 100 MHz / 2048 = 48,828 Hz
  logic [10:0] samp_div_r;
  logic        samp_en;
  assign samp_en = (samp_div_r == 11'd2047);

  // Edge detection registers
  hero_anim_e  prev_h0_anim_r, prev_h1_anim_r;
  game_phase_e prev_phase_r;
  logic        prev_alive_r, prev_reload_r, prev_boss_r, prev_ui_r;
  logic [3:0]  prev_towers_r;
  logic [2:0]  prev_pop_r;

  // BGM sequencer (32 sixteenth-note steps @ ~138 BPM = 5280 samples/step)
  logic [12:0] step_cnt_r;
  logic [4:0]  step_idx_r;
  logic [15:0] lead_ph_r, bass_ph_r, sfx_ph_r;
  logic [15:0] lfsr_r;
  logic [14:0] sfx_len_r;     // Remaining samples (up to 32767 = 0.67 s)
  logic [11:0] sfx_inc_r;     // Live 12-bit phase increment (max 4000)
  logic signed [7:0] sfx_swp_r; // Sweep delta applied every 16 samples
  logic [3:0]  sfx_swp_div_r;
  logic        sfx_noise_r;
  logic [7:0]  sfx_vol_r;
  logic [7:0]  dac_lvl_r;     // Signed 8-bit PCM (-128..+112) mapped to 16-bit [-0x2000..+0x1C00]
  logic        audio_sdin_r;

  // Helper: 11-bit phase inc for MIDI note (freq * 65536 / 48828)
  // 0 = REST
  function automatic logic [10:0] note_inc(input logic [4:0] nid);
    case (nid)
      5'd1:  return 11'd117;  // A2  110 Hz
      5'd2:  return 11'd131;  // B2  123 Hz
      5'd3:  return 11'd139;  // C3  131 Hz
      5'd4:  return 11'd156;  // D3  147 Hz
      5'd5:  return 11'd175;  // E3  165 Hz
      5'd6:  return 11'd185;  // F3  175 Hz
      5'd7:  return 11'd208;  // G3  196 Hz
      5'd8:  return 11'd234;  // A3  220 Hz
      5'd9:  return 11'd248;  // Bb3 233 Hz
      5'd10: return 11'd262;  // B3  247 Hz
      5'd11: return 11'd278;  // C4  262 Hz
      5'd12: return 11'd312;  // D4  294 Hz
      5'd13: return 11'd350;  // E4  330 Hz
      5'd14: return 11'd371;  // F4  349 Hz
      5'd15: return 11'd416;  // G4  392 Hz
      5'd16: return 11'd467;  // A4  440 Hz
      5'd17: return 11'd495;  // Bb4 466 Hz
      5'd18: return 11'd525;  // B4  494 Hz
      5'd19: return 11'd556;  // C5  523 Hz
      5'd20: return 11'd624;  // D5  587 Hz
      5'd21: return 11'd701;  // E5  659 Hz
      5'd22: return 11'd742;  // F5  698 Hz
      5'd23: return 11'd833;  // G5  784 Hz
      5'd24: return 11'd935;  // A5  880 Hz
      5'd25: return 11'd1112; // C6 1047 Hz
      default: return 11'd0;  // REST
    endcase
  endfunction

  // Lead & Bass note ROMs by game phase
  logic [4:0]  lead_nid_w, bass_nid_w;
  logic [10:0] lead_inc_w, bass_inc_w;
  logic        hat_en_w, viewer_won_w;

  always_comb begin
    viewer_won_w = (game_phase == PHASE_WIN_1P && !IS_PLAYER_2P) ||
                   (game_phase == PHASE_WIN_2P &&  IS_PLAYER_2P);
    lead_nid_w = 5'd0;
    bass_nid_w = 5'd0;
    hat_en_w   = 1'b0;

    if (game_phase == PHASE_WAIT) begin
      // Tense Eva-inspired D-minor intro ostinato
      case (step_idx_r[3:0])
        4'd0:  begin lead_nid_w = 5'd12; bass_nid_w = 5'd4;  hat_en_w = 1'b1; end
        4'd1:  begin lead_nid_w = 5'd0;  bass_nid_w = 5'd4;  end
        4'd2:  begin lead_nid_w = 5'd14; bass_nid_w = 5'd0;  hat_en_w = 1'b1; end
        4'd3:  begin lead_nid_w = 5'd15; bass_nid_w = 5'd4;  end
        4'd4:  begin lead_nid_w = 5'd16; bass_nid_w = 5'd6;  hat_en_w = 1'b1; end
        4'd5:  begin lead_nid_w = 5'd0;  bass_nid_w = 5'd6;  end
        4'd6:  begin lead_nid_w = 5'd17; bass_nid_w = 5'd0;  hat_en_w = 1'b1; end
        4'd7:  begin lead_nid_w = 5'd16; bass_nid_w = 5'd6;  end
        4'd8:  begin lead_nid_w = 5'd15; bass_nid_w = 5'd7;  hat_en_w = 1'b1; end
        4'd9:  begin lead_nid_w = 5'd14; bass_nid_w = 5'd7;  end
        4'd10: begin lead_nid_w = 5'd13; bass_nid_w = 5'd0;  hat_en_w = 1'b1; end
        4'd11: begin lead_nid_w = 5'd12; bass_nid_w = 5'd7;  end
        4'd12: begin lead_nid_w = 5'd13; bass_nid_w = 5'd1;  hat_en_w = 1'b1; end
        4'd13: begin lead_nid_w = 5'd16; bass_nid_w = 5'd0;  end
        4'd14: begin lead_nid_w = 5'd14; bass_nid_w = 5'd1;  hat_en_w = 1'b1; end
        default: begin lead_nid_w = 5'd13; bass_nid_w = 5'd5; end
      endcase
    end else if (game_phase == PHASE_PLAY) begin
      // Energetic 32-step MOBA battle loop (Am -> F -> C -> G)
      hat_en_w = viewer_alive && (step_idx_r[0] == 1'b0);
      case (step_idx_r)
        5'd0:  begin lead_nid_w = 5'd16; bass_nid_w = 5'd1; end
        5'd1:  begin lead_nid_w = 5'd0;  bass_nid_w = 5'd8; end
        5'd2:  begin lead_nid_w = 5'd19; bass_nid_w = 5'd1; end
        5'd3:  begin lead_nid_w = 5'd21; bass_nid_w = 5'd0; end
        5'd4:  begin lead_nid_w = 5'd20; bass_nid_w = 5'd1; end
        5'd5:  begin lead_nid_w = 5'd19; bass_nid_w = 5'd8; end
        5'd6:  begin lead_nid_w = 5'd16; bass_nid_w = 5'd1; end
        5'd7:  begin lead_nid_w = 5'd0;  bass_nid_w = 5'd0; end
        5'd8:  begin lead_nid_w = 5'd22; bass_nid_w = 5'd6; end
        5'd9:  begin lead_nid_w = 5'd0;  bass_nid_w = 5'd6; end
        5'd10: begin lead_nid_w = 5'd21; bass_nid_w = 5'd3; end
        5'd11: begin lead_nid_w = 5'd19; bass_nid_w = 5'd0; end
        5'd12: begin lead_nid_w = 5'd16; bass_nid_w = 5'd6; end
        5'd13: begin lead_nid_w = 5'd14; bass_nid_w = 5'd6; end
        5'd14: begin lead_nid_w = 5'd16; bass_nid_w = 5'd3; end
        5'd15: begin lead_nid_w = 5'd0;  bass_nid_w = 5'd0; end
        5'd16: begin lead_nid_w = 5'd23; bass_nid_w = 5'd3; end
        5'd17: begin lead_nid_w = 5'd0;  bass_nid_w = 5'd11; end
        5'd18: begin lead_nid_w = 5'd21; bass_nid_w = 5'd3; end
        5'd19: begin lead_nid_w = 5'd19; bass_nid_w = 5'd0; end
        5'd20: begin lead_nid_w = 5'd21; bass_nid_w = 5'd3; end
        5'd21: begin lead_nid_w = 5'd23; bass_nid_w = 5'd11; end
        5'd22: begin lead_nid_w = 5'd24; bass_nid_w = 5'd3; end
        5'd23: begin lead_nid_w = 5'd0;  bass_nid_w = 5'd0; end
        5'd24: begin lead_nid_w = 5'd23; bass_nid_w = 5'd7; end
        5'd25: begin lead_nid_w = 5'd21; bass_nid_w = 5'd7; end
        5'd26: begin lead_nid_w = 5'd20; bass_nid_w = 5'd2; end
        5'd27: begin lead_nid_w = 5'd18; bass_nid_w = 5'd0; end
        5'd28: begin lead_nid_w = 5'd19; bass_nid_w = 5'd7; end
        5'd29: begin lead_nid_w = 5'd18; bass_nid_w = 5'd7; end
        5'd30: begin lead_nid_w = 5'd16; bass_nid_w = 5'd5; end
        default: begin lead_nid_w = 5'd0; bass_nid_w = 5'd5; end
      endcase
    end else if (viewer_won_w) begin
      // Victory Fanfare (C major ascending arpeggio)
      case (step_idx_r[2:0])
        3'd0: begin lead_nid_w = 5'd19; bass_nid_w = 5'd3; end
        3'd1: begin lead_nid_w = 5'd21; bass_nid_w = 5'd3; end
        3'd2: begin lead_nid_w = 5'd23; bass_nid_w = 5'd7; end
        3'd3: begin lead_nid_w = 5'd25; bass_nid_w = 5'd11; end
        3'd4: begin lead_nid_w = 5'd23; bass_nid_w = 5'd7; end
        3'd5: begin lead_nid_w = 5'd25; bass_nid_w = 5'd11; end
        default: begin lead_nid_w = 5'd25; bass_nid_w = 5'd3; end
      endcase
    end else begin
      // Defeat Cadence (solemn descending minor)
      case (step_idx_r[2:0])
        3'd0: begin lead_nid_w = 5'd16; bass_nid_w = 5'd1; end
        3'd1: begin lead_nid_w = 5'd14; bass_nid_w = 5'd1; end
        3'd2: begin lead_nid_w = 5'd13; bass_nid_w = 5'd5; end
        3'd3: begin lead_nid_w = 5'd12; bass_nid_w = 5'd4; end
        default: begin lead_nid_w = 5'd8; bass_nid_w = 5'd1; end
      endcase
    end

    lead_inc_w = note_inc(lead_nid_w);
    bass_inc_w = note_inc(bass_nid_w);
    if (game_phase == PHASE_PLAY && !viewer_alive)
      lead_inc_w = lead_inc_w >> 1; // Drop octave when dead!
  end

  // Mixer: 25% pulse lead + square bass + short hat noise + SFX pitch sweep
  logic [6:0] bgm_mix_w, sfx_mix_w;
  logic [7:0] total_mix_w;
  logic       hat_gate_w;
  assign hat_gate_w = hat_en_w && (step_cnt_r < 13'd700);
  always_comb begin
    bgm_mix_w = 7'd0;
    if (!mute) begin
      if (lead_inc_w != 11'd0 && lead_ph_r[15:14] == 2'b00 && step_cnt_r < 13'd4300)
        bgm_mix_w = bgm_mix_w + (viewer_alive ? 7'd24 : 7'd12);
      if (bass_inc_w != 11'd0 && bass_ph_r[15])
        bgm_mix_w = bgm_mix_w + (viewer_alive ? 7'd22 : 7'd14);
      if (hat_gate_w && lfsr_r[0])
        bgm_mix_w = bgm_mix_w + 7'd12;
    end
    sfx_mix_w = 7'd0;
    if (!mute && sfx_len_r != 15'd0) begin
      if (sfx_noise_r ? (sfx_ph_r[15] ^ lfsr_r[1]) : sfx_ph_r[15])
        sfx_mix_w = sfx_vol_r[6:0];
    end
    total_mix_w = {1'b0, bgm_mix_w} + {1'b0, sfx_mix_w};
    if (total_mix_w > 8'd240) total_mix_w = 8'd240;
  end

  // Pmod I2S (CS4344) 16-bit stereo serializer (identical timing to Lab 4 speaker_control):
  //   - MCLK = samp_div_r[1] (25.0 MHz), LRCK = samp_div_r[8] (195.3125 kHz, MCLK/LRCK = 128)
  //   - SCK  = 1'b1 (CS4344 Internal Serial Clock Mode -> 32x LRCK, 16-bit Philips I2S)
  //   - 16-bit signed PCM = {{2{dac_lvl_r[7]}}, dac_lvl_r[7:0], 6'd0} (range [-0x2000, +0x1C00],
  //     comfortable headphone level matching Lab 4; lower 6 bits are 0 -> tiny 4-bit LUT mux!)
  logic sdin_w;
  always_comb begin
    if (mute) begin
      sdin_w = 1'b0;
    end else begin
      case (samp_div_r[7:4])
        4'd1, 4'd2, 4'd3: sdin_w = dac_lvl_r[7]; // bits [15:13] (sign-extended)
        4'd4:             sdin_w = dac_lvl_r[6]; // bit 12
        4'd5:             sdin_w = dac_lvl_r[5]; // bit 11
        4'd6:             sdin_w = dac_lvl_r[4]; // bit 10
        4'd7:             sdin_w = dac_lvl_r[3]; // bit 9
        4'd8:             sdin_w = dac_lvl_r[2]; // bit 8
        4'd9:             sdin_w = dac_lvl_r[1]; // bit 7
        4'd10:            sdin_w = dac_lvl_r[0]; // bit 6
        default:          sdin_w = 1'b0;         // slot 0 (prev LSB=0) & bits [5:1]=0
      endcase
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      samp_div_r     <= 11'd0;
      dac_lvl_r      <= 8'd0;
      audio_sdin_r   <= 1'b0;
      prev_h0_anim_r <= ANIM_IDLE;
      prev_h1_anim_r <= ANIM_IDLE;
      prev_phase_r   <= PHASE_WAIT;
      prev_alive_r   <= 1'b1;
      prev_reload_r  <= 1'b0;
      prev_boss_r    <= 1'b0;
      prev_towers_r  <= 4'b1111;
      prev_pop_r     <= 3'b000;
      prev_ui_r      <= 1'b0;
      step_cnt_r     <= 13'd0;
      step_idx_r     <= 5'd0;
      lead_ph_r      <= 16'd0;
      bass_ph_r      <= 16'd0;
      sfx_ph_r       <= 16'd0;
      lfsr_r         <= 16'hACE1;
      sfx_len_r      <= 15'd0;
      sfx_inc_r      <= 12'd0;
      sfx_swp_r      <= 8'sd0;
      sfx_swp_div_r  <= 4'd0;
      sfx_noise_r    <= 1'b0;
      sfx_vol_r      <= 8'd0;
    end else begin
      samp_div_r   <= samp_div_r + 11'd1;
      audio_sdin_r <= sdin_w;

      // Priority SFX trigger detection (100 MHz edge detect across both Master & Slave!)
      if (prev_phase_r == PHASE_WAIT && game_phase == PHASE_PLAY) begin
        // Battle-start gong / fanfare!
        sfx_len_r <= 15'd16000; sfx_inc_r <= 12'd556; sfx_swp_r <=  8'sd6; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd104;
      end else if (towers_alive != prev_towers_r && ((towers_alive & ~prev_towers_r) == 4'd0)) begin
        // Tower destroyed boom!
        sfx_len_r <= 15'd28000; sfx_inc_r <= 12'd220; sfx_swp_r <= -8'sd1; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd110;
      end else if (prev_alive_r && !viewer_alive && game_phase == PHASE_PLAY) begin
        // Player death descending toll!
        sfx_len_r <= 15'd26000; sfx_inc_r <= 12'd460; sfx_swp_r <= -8'sd1; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd104;
      end else if (sfx_kill_in || (prev_boss_r && !boss_alive && game_phase == PHASE_PLAY)) begin
        // Kill / Boss slain triumphant chime!
        sfx_len_r <= 15'd19000; sfx_inc_r <= 12'd701; sfx_swp_r <= 8'sd3;  sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd100;
      end else if (h0_anim != prev_h0_anim_r) begin
        case (h0_anim)
          ANIM_MMB_CAST:  begin sfx_len_r <= 15'd21000; sfx_inc_r <= 12'd590; sfx_swp_r <= -8'sd2; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd106; end // 停機 EMP
          ANIM_LMB_CAST:  begin sfx_len_r <= 15'd14000; sfx_inc_r <= 12'd215; sfx_swp_r <=  8'sd4; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd96;  end // 匯流排衝撞
          ANIM_RMB_CAST:  begin sfx_len_r <= 15'd12000; sfx_inc_r <= 12'd886; sfx_swp_r <=  8'sd6; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd82;  end // 計算機解構
          ANIM_AA:        begin
            if (h0_aa_cnt == 2'd0) begin sfx_len_r <= 15'd7800; sfx_inc_r <= 12'd1230; sfx_swp_r <= -8'sd8;  sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd90; end // 3rd cleave
            else                   begin sfx_len_r <= 15'd4400; sfx_inc_r <= 12'd940;  sfx_swp_r <= -8'sd12; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd70; end // Slash
          end
          default: ;
        endcase
      end else if (h1_anim != prev_h1_anim_r) begin
        case (h1_anim)
          ANIM_LMB_CHARGE: begin sfx_len_r <= 15'd22000; sfx_inc_r <= 12'd430;  sfx_swp_r <=  8'sd5;  sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd76;  end // 新官上任 charge whine
          ANIM_LMB_CAST:   begin sfx_len_r <= 15'd18000; sfx_inc_r <= 12'd2150; sfx_swp_r <= -8'sd12; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd112; end // 死亡綻放 railgun crack!
          ANIM_RMB_CAST:   begin sfx_len_r <= 15'd10500; sfx_inc_r <= 12'd1410; sfx_swp_r <= -8'sd10; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd88;  end // 指數退避
          ANIM_MMB_CAST:   begin sfx_len_r <= 15'd10000; sfx_inc_r <= 12'd540;  sfx_swp_r <=  8'sd12; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd90;  end // 舜人 warp zip
          ANIM_AA:         begin sfx_len_r <= 15'd3900;  sfx_inc_r <= 12'd1810; sfx_swp_r <= -8'sd24; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd66;  end // Plasma pew
          default: ;
        endcase
      end else if (h1_reloading && !prev_reload_r) begin
        sfx_len_r <= 15'd9000; sfx_inc_r <= 12'd1310; sfx_swp_r <= -8'sd6; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd72; // 排隊理論 reload click
      end else if (ui_click_in && !prev_ui_r) begin
        sfx_len_r <= 15'd2600; sfx_inc_r <= 12'd1610; sfx_swp_r <= 8'sd10; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd70; // UI blip
      end else if (((pop_active & ~prev_pop_r) != 3'b000) && sfx_len_r < 15'd1200) begin
        sfx_len_r <= 15'd2600; sfx_inc_r <= 12'd320;  sfx_swp_r <= -8'sd6; sfx_noise_r <= 1'b1; sfx_vol_r <= 8'd56; // Hit thud
      end else if (sfx_skl_in && sfx_len_r == 15'd0) begin
        sfx_len_r <= 15'd6000; sfx_inc_r <= 12'd790;  sfx_swp_r <= 8'sd4;  sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd76;
      end else if (sfx_atk_in && sfx_len_r == 15'd0) begin
        sfx_len_r <= 15'd3200; sfx_inc_r <= 12'd590;  sfx_swp_r <= -8'sd8; sfx_noise_r <= 1'b0; sfx_vol_r <= 8'd60;
      end

      prev_h0_anim_r <= h0_anim;
      prev_h1_anim_r <= h1_anim;
      prev_phase_r   <= game_phase;
      prev_alive_r   <= viewer_alive;
      prev_reload_r  <= h1_reloading;
      prev_boss_r    <= boss_alive;
      prev_towers_r  <= towers_alive;
      prev_pop_r     <= pop_active;
      prev_ui_r      <= ui_click_in;

      // Advance synthesis at 48.8 kHz
      if (samp_en) begin
        lfsr_r    <= {lfsr_r[14:0], lfsr_r[15] ^ lfsr_r[13] ^ lfsr_r[12] ^ lfsr_r[10]};
        lead_ph_r <= lead_ph_r + {5'd0, lead_inc_w};
        bass_ph_r <= bass_ph_r + {5'd0, bass_inc_w};
        sfx_ph_r  <= sfx_ph_r  + {4'd0, sfx_inc_r};
        // Updated at samp_div_r == 2047 (exact LRCK 511->0 frame boundary):
        // Flipping MSB converts unsigned 0..240 -> signed -128..+112 with 0 adders!
        dac_lvl_r <= mute ? 8'd0 : {~total_mix_w[7], total_mix_w[6:0]};

        if (step_cnt_r >= 13'd5279) begin
          step_cnt_r <= 13'd0;
          step_idx_r <= step_idx_r + 5'd1;
        end else begin
          step_cnt_r <= step_cnt_r + 13'd1;
        end

        if (sfx_len_r > 15'd0) begin
          sfx_len_r <= sfx_len_r - 15'd1;
          if (sfx_swp_div_r == 4'd15) begin
            sfx_swp_div_r <= 4'd0;
            if (sfx_swp_r < 0 && sfx_inc_r > 12'd80)
              sfx_inc_r <= sfx_inc_r - {4'd0, (-sfx_swp_r)};
            else if (sfx_swp_r > 0 && sfx_inc_r < 12'd4000)
              sfx_inc_r <= sfx_inc_r + {4'd0, sfx_swp_r};
          end else begin
            sfx_swp_div_r <= sfx_swp_div_r + 4'd1;
          end
        end
      end
    end
  end

  assign audio_mclk = samp_div_r[1];
  assign audio_lrck = samp_div_r[8];
  assign audio_sck  = 1'b1; // CS4344 internal serial clock mode (matches Lab 4 speaker_control)
  assign audio_sdin = audio_sdin_r;

endmodule : audio_synth
