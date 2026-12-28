// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Test    : tb_pmod_comm
// File    : final.srcs/sim_1/new/tb_pmod_comm.sv
// Desc    : Full-duplex back-to-back verification of pmod_comm_master,
//           pmod_comm_slave, and state_buffer over simulated Pmod UART wires.
// ============================================================================
`timescale 1ns / 1ps

module tb_pmod_comm;
  import game_pkg::*;

  logic clk = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk; // 100 MHz

  // Crossed UART wires
  logic master_to_slave_wire;
  logic slave_to_master_wire;

  // Master ports
  logic            send_state_pulse;
  game_state_pkt_t master_tx_state;
  logic            master_tx_busy;
  player_input_t   master_rx_p2_in;
  logic            p2_link_ok;

  pmod_comm_master #(.CLKS_PER_BIT(8)) u_master (
    .clk              (clk),
    .rst_n            (rst_n),
    .send_state_pulse (send_state_pulse),
    .state_pkt_in     (master_tx_state),
    .tx_busy          (master_tx_busy),
    .p2_input         (master_rx_p2_in),
    .p2_link_ok       (p2_link_ok),
    .pmod_tx          (master_to_slave_wire),
    .pmod_rx          (slave_to_master_wire)
  );

  // Slave ports
  logic            send_input_pulse;
  player_input_t   slave_tx_p2_in;
  logic            slave_rx_valid;
  game_state_pkt_t slave_rx_state;
  logic            master_link_ok;

  pmod_comm_slave #(.CLKS_PER_BIT(8)) u_slave (
    .clk              (clk),
    .rst_n            (rst_n),
    .send_input_pulse (send_input_pulse),
    .p2_input_in      (slave_tx_p2_in),
    .state_valid      (slave_rx_valid),
    .state_pkt_out    (slave_rx_state),
    .master_link_ok   (master_link_ok),
    .pmod_tx          (slave_to_master_wire),
    .pmod_rx          (master_to_slave_wire)
  );

  // Slave State Buffer
  logic            vga_frame_start;
  game_state_pkt_t display_state;
  logic [9:0]      merged_cx;
  logic [8:0]      merged_cy;
  hp_t             p2_hp;
  logic [2:0]      p2_ammo;
  logic            p2_blinded, p2_reloading;

  state_buffer u_buf (
    .clk                 (clk),
    .rst_n               (rst_n),
    .rx_state_valid      (slave_rx_valid),
    .rx_state_pkt        (slave_rx_state),
    .vga_frame_start     (vga_frame_start),
    .local_cursor_x      (10'd412),
    .local_cursor_y      (9'd277),
    .display_state       (display_state),
    .merged_cursor_x     (merged_cx),
    .merged_cursor_y     (merged_cy),
    .p2_hp               (p2_hp),
    .p2_ammo             (p2_ammo),
    .p2_blinded          (p2_blinded),
    .p2_reloading        (p2_reloading),
    .p2_skill_ready_mask ()
  );

  int errs = 0;

  task automatic send_bogus_byte_m2s(input logic [7:0] b);
    force master_to_slave_wire = 1'b0; // start bit
    repeat (8) @(posedge clk);
    for (int i = 0; i < 8; i++) begin
      if (b[i]) force master_to_slave_wire = 1'b1;
      else      force master_to_slave_wire = 1'b0;
      repeat (8) @(posedge clk);
    end
    force master_to_slave_wire = 1'b1; // stop bit
    repeat (8) @(posedge clk);
    release master_to_slave_wire;
  endtask

  task automatic send_bogus_byte_s2m(input logic [7:0] b);
    force slave_to_master_wire = 1'b0; // start bit
    repeat (8) @(posedge clk);
    for (int i = 0; i < 8; i++) begin
      if (b[i]) force slave_to_master_wire = 1'b1;
      else      force slave_to_master_wire = 1'b0;
      repeat (8) @(posedge clk);
    end
    force slave_to_master_wire = 1'b1; // stop bit
    repeat (8) @(posedge clk);
    release slave_to_master_wire;
  endtask

  initial begin
    send_state_pulse = 1'b0;
    send_input_pulse = 1'b0;
    vga_frame_start  = 1'b0;
    master_tx_state  = '0;
    slave_tx_p2_in   = '0;

    repeat (5) @(posedge clk);
    rst_n = 1'b1;
    repeat (5) @(posedge clk);

    // 0. Check default Slave power-on cover screen state (before any Master packet)
    if (display_state.phase !== PHASE_WAIT || display_state.boss.respawn_sec !== 7'd127) begin
      $display("[FAIL] Default state_buffer cover screen mismatch: phase=%0d respawn_sec=%0d",
               display_state.phase, display_state.boss.respawn_sec);
      errs++;
    end

    // 1. Test Slave -> Master 7-byte 2P Input Packet
    slave_tx_p2_in.move_dx    = -2'sd1;
    slave_tx_p2_in.move_dy    =  2'sd1;
    slave_tx_p2_in.cursor_x   = 10'd515;
    slave_tx_p2_in.cursor_y   = 9'd312;
    slave_tx_p2_in.trigger_aa = 1'b1;
    slave_tx_p2_in.mouse_l    = 1'b1;
    slave_tx_p2_in.reload_req = 1'b1;
    slave_tx_p2_in.sw_all_up  = 1'b1;

    // 2. Simultaneously Test Master -> Slave 301-byte Game State Packet
    master_tx_state.sync              = PKT_SYNC_STATE;
    master_tx_state.frame_seq         = 8'h3C;
    master_tx_state.phase             = PHASE_PLAY;
    master_tx_state.game_sec          = 12'd125;
    master_tx_state.nexus_hp[0]       = 12'd1450;
    master_tx_state.nexus_hp[1]       = 12'd1200;
    master_tx_state.heroes[1].alive   = 1'b1;
    master_tx_state.heroes[1].x       = 12'd610;
    master_tx_state.heroes[1].y       = 12'd720;
    master_tx_state.heroes[1].hp      = 14'd3940;
    master_tx_state.heroes[1].ammo    = 3'd4;
    master_tx_state.heroes[1].blinded = 1'b1;
    master_tx_state.boss.alive        = 1'b1;
    master_tx_state.boss.hp           = 14'd5000;
    master_tx_state.minions[7].active = 1'b1;
    master_tx_state.minions[7].x      = 12'd192;
    master_tx_state.minions[7].y      = 12'd800;

    @(posedge clk);
    send_input_pulse = 1'b1;
    send_state_pulse = 1'b1;
    @(posedge clk);
    send_input_pulse = 1'b0;
    send_state_pulse = 1'b0;

    // Wait for full state packet reception (with timeout)
    begin
      int tmo;
      tmo = 0;
      while (!slave_rx_valid && tmo < 40000) begin
        @(posedge clk);
        tmo++;
      end
      if (!slave_rx_valid) begin
        $display("[FAIL] Timeout waiting for initial slave_rx_valid!");
        errs++;
      end
    end
    repeat (5) @(posedge clk);

    // Commit to display buffer at VSync
    vga_frame_start = 1'b1;
    @(posedge clk);
    vga_frame_start = 1'b0;
    @(posedge clk);

    // Check Master received 2P input
    if (!p2_link_ok || master_rx_p2_in.move_dx !== -2'sd1 || master_rx_p2_in.move_dy !== 2'sd1 ||
        master_rx_p2_in.cursor_x !== 10'd515 || master_rx_p2_in.cursor_y !== 9'd312 ||
        !master_rx_p2_in.mouse_l || !master_rx_p2_in.reload_req) begin
      $display("[FAIL] Master 2P input mismatch!");
      errs++;
    end

    // Check Slave received state & State Buffer extracted fields + merged local cursor
    if (!master_link_ok || display_state.frame_seq !== 8'h3C || display_state.game_sec !== 12'd125 ||
        p2_hp !== 14'd3940 || p2_ammo !== 3'd4 || !p2_blinded ||
        display_state.boss.hp !== 14'd5000 || display_state.minions[7].y !== 12'd800 ||
        merged_cx !== 10'd412 || merged_cy !== 9'd277) begin
      $display("[FAIL] Slave state_buffer mismatch!");
      errs++;
    end

    // 3. Inject bogus false-sync bytes (0x5A to Slave, 0xA5 to Master), wait > RX_IDLE_CLKS (320 clks),
    //    and verify BOTH framers auto-resync to byte 0 and recover on the very first real packet!
    fork
      send_bogus_byte_m2s(PKT_SYNC_STATE);
      send_bogus_byte_s2m(PKT_SYNC_INPUT);
    join
    repeat (20) @(posedge clk);
    if (u_slave.rx_byte_cnt !== 9'd1 || u_master.rx_byte_cnt !== 3'd1) begin
      $display("[FAIL] Bogus sync bytes did not enter framing state: slave_cnt=%0d master_cnt=%0d",
               u_slave.rx_byte_cnt, u_master.rx_byte_cnt);
      errs++;
    end

    repeat (360) @(posedge clk); // > CLKS_PER_BIT * 40 = 320 clks
    if (u_slave.rx_byte_cnt !== 9'd0 || u_master.rx_byte_cnt !== 3'd0) begin
      $display("[FAIL] Idle timeout did not reset rx_byte_cnt: slave_cnt=%0d master_cnt=%0d",
               u_slave.rx_byte_cnt, u_master.rx_byte_cnt);
      errs++;
    end

    // Send real packet with 2P SKIP button click coordinates (560, 450)
    slave_tx_p2_in           = '0;
    slave_tx_p2_in.cursor_x  = 10'd560;
    slave_tx_p2_in.cursor_y  = 9'd450;
    slave_tx_p2_in.mouse_l   = 1'b1;
    master_tx_state.frame_seq = 8'h7E;
    master_tx_state.phase     = PHASE_WAIT;
    master_tx_state.game_sec  = 12'd120;

    @(posedge clk);
    send_input_pulse = 1'b1;
    send_state_pulse = 1'b1;
    @(posedge clk);
    send_input_pulse = 1'b0;
    send_state_pulse = 1'b0;

    begin
      int tmo;
      tmo = 0;
      while (!slave_rx_valid && tmo < 40000) begin
        @(posedge clk);
        tmo++;
      end
      if (!slave_rx_valid) begin
        $display("[FAIL] Timeout waiting for post-recovery slave_rx_valid!");
        errs++;
      end
    end
    repeat (5) @(posedge clk);

    vga_frame_start = 1'b1;
    @(posedge clk);
    vga_frame_start = 1'b0;
    @(posedge clk);

    if (display_state.frame_seq !== 8'h7E || display_state.phase !== PHASE_WAIT ||
        display_state.game_sec !== 12'd120) begin
      $display("[FAIL] Slave failed to recover cleanly on first packet after idle timeout!");
      errs++;
    end

    if (master_rx_p2_in.cursor_x !== 10'd560 || master_rx_p2_in.cursor_y !== 9'd450 ||
        !master_rx_p2_in.mouse_l) begin
      $display("[FAIL] Master failed to receive 2P SKIP click after idle timeout! cx=%0d cy=%0d ml=%0b",
               master_rx_p2_in.cursor_x, master_rx_p2_in.cursor_y, master_rx_p2_in.mouse_l);
      errs++;
    end

    if (errs == 0)
      $display("[PASS] tb_pmod_comm: Cover default, full-duplex %0dB/%0dB, idle-timeout resync & 2P SKIP click verified (0 errors)!", INPUT_PKT_BYTES, STATE_PKT_BYTES);
    else
      $fatal(1, "tb_pmod_comm failed with %0d errors", errs);

    $finish;
  end

endmodule : tb_pmod_comm
