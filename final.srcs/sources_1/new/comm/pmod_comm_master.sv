// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : pmod_comm_master
// File    : final.srcs/sources_1/new/comm/pmod_comm_master.sv
// Author  : 蘇昱亘 (Group 13)
// Desc    : Master-side Pmod Full-Duplex Transceiver (1 Mbps UART + 2-FF CDC).
// ============================================================================
`timescale 1ns / 1ps

module pmod_comm_master #(
  parameter int unsigned CLKS_PER_BIT = game_pkg::PMOD_CLKS_PER_BIT // 250 kbps @ 100 MHz
)(
  input  logic                      clk,
  input  logic                      rst_n,
  input  logic                      send_state_pulse,
  input  game_pkg::game_state_pkt_t state_pkt_in,
  output logic                      tx_busy,
  output game_pkg::player_input_t   p2_input,
  output logic                      p2_link_ok,
  output logic                      pmod_tx,
  input  logic                      pmod_rx
);
  import game_pkg::*;

  // Local timed reset-release synchronizer (eliminates recovery/removal skew)
  (* ASYNC_REG = "TRUE" *) logic loc_rst1, loc_rst2;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      loc_rst1 <= 1'b0;
      loc_rst2 <= 1'b0;
    end else begin
      loc_rst1 <= 1'b1;
      loc_rst2 <= loc_rst1;
    end
  end

  // TX Path: Direct byte-indexed read from stable state_pkt_in + live XOR (saves 1,904 FFs & muxes!)
  logic [STATE_PKT_BITS-1:0] tx_pkt_flat;
  logic [7:0]                tx_pkt_bytes [0:STATE_PKT_BYTES-1];
  logic [8:0]                tx_byte_cnt;
  logic [7:0]                tx_xor;
  logic                      tx_active;
  logic                      uart_tx_valid, uart_tx_ready;
  logic [7:0]                uart_tx_data;
  logic [7:0]                tx_cur_byte;

  assign tx_pkt_flat = state_pkt_in;
  always_comb begin
    for (int i = 0; i < STATE_PKT_BYTES; i++)
      tx_pkt_bytes[i] = tx_pkt_flat[STATE_PKT_BITS-1 - i*8 -: 8];
    tx_cur_byte = (tx_byte_cnt == 9'd0) ? PKT_SYNC_STATE : tx_pkt_bytes[tx_byte_cnt];
  end

  uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
    .clk      (clk),
    .rst_n    (loc_rst2),
    .tx_valid (uart_tx_valid),
    .tx_data  (uart_tx_data),
    .tx_ready (uart_tx_ready),
    .tx_pin   (pmod_tx)
  );

  assign tx_busy = tx_active;

  always_ff @(posedge clk or negedge loc_rst2) begin
    if (!loc_rst2) begin
      tx_byte_cnt   <= 9'd0;
      tx_xor        <= 8'h00;
      tx_active     <= 1'b0;
      uart_tx_valid <= 1'b0;
      uart_tx_data  <= 8'h00;
    end else begin
      uart_tx_valid <= 1'b0;

      if (!tx_active) begin
        if (send_state_pulse) begin
          tx_byte_cnt <= 9'd0;
          tx_xor      <= 8'h00;
          tx_active   <= 1'b1;
        end
      end else if (uart_tx_ready && !uart_tx_valid) begin
        if (tx_byte_cnt == STATE_PKT_BYTES[8:0] - 9'd1) begin
          uart_tx_data  <= tx_xor;
          uart_tx_valid <= 1'b1;
          tx_active     <= 1'b0;
        end else begin
          uart_tx_data  <= tx_cur_byte;
          uart_tx_valid <= 1'b1;
          tx_xor        <= tx_xor ^ tx_cur_byte;
          tx_byte_cnt   <= tx_byte_cnt + 9'd1;
        end
      end
    end
  end

  // RX Path: 7-byte input_pkt_t deserializer with Sync + XOR verification
  logic       uart_rx_valid;
  logic [7:0] uart_rx_data;

  uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
    .clk      (clk),
    .rst_n    (loc_rst2),
    .rx_pin   (pmod_rx),
    .rx_valid (uart_rx_valid),
    .rx_data  (uart_rx_data)
  );

  localparam logic [15:0] RX_IDLE_CLKS = 16'(CLKS_PER_BIT * 40);

  logic [INPUT_PKT_BITS-1:0] rx_shreg;
  logic [2:0]                rx_byte_cnt;
  logic [7:0]                rx_xor;
  logic [15:0]               rx_idle_cnt;
  logic [23:0]               link_wdog;
  input_pkt_t                rx_pkt_cand;

  assign rx_pkt_cand = {rx_shreg[INPUT_PKT_BITS-9:0], uart_rx_data};

  always_ff @(posedge clk or negedge loc_rst2) begin
    if (!loc_rst2) begin
      rx_shreg          <= '0;
      rx_byte_cnt       <= 3'd0;
      rx_xor            <= 8'h00;
      rx_idle_cnt       <= 16'd0;
      p2_input          <= '0;
      p2_input.cursor_x <= 10'd320;
      p2_input.cursor_y <= 9'd240;
      p2_link_ok        <= 1'b0;
      link_wdog         <= 24'd0;
    end else begin
      if (link_wdog < 24'd15_000_000) begin
        link_wdog <= link_wdog + 24'd1;
      end else begin
        p2_link_ok          <= 1'b0;
        p2_input.move_dx    <= 2'sd0;
        p2_input.move_dy    <= 2'sd0;
        p2_input.trigger_aa <= 1'b0;
        p2_input.mouse_l    <= 1'b0;
        p2_input.mouse_r    <= 1'b0;
        p2_input.mouse_m    <= 1'b0;
        p2_input.reload_req <= 1'b0;
        p2_input.sw_all_up  <= 1'b0;
        p2_input.cover_btn  <= 1'b0;
        p2_input.god_mode   <= 1'b0;
      end

      if (uart_rx_valid) begin
        rx_idle_cnt <= 16'd0;
        if (rx_byte_cnt == 3'd0) begin
          if (uart_rx_data == PKT_SYNC_INPUT) begin
            rx_shreg    <= {rx_shreg[INPUT_PKT_BITS-9:0], uart_rx_data};
            rx_xor      <= uart_rx_data;
            rx_byte_cnt <= 3'd1;
          end
        end else if (rx_byte_cnt == INPUT_PKT_BYTES[2:0] - 3'd1) begin
          if (uart_rx_data == rx_xor) begin
            p2_input.move_dx    <= rx_pkt_cand.move_dx;
            p2_input.move_dy    <= rx_pkt_cand.move_dy;
            p2_input.cursor_x   <= rx_pkt_cand.cursor_x;
            p2_input.cursor_y   <= rx_pkt_cand.cursor_y;
            p2_input.trigger_aa <= rx_pkt_cand.trigger_aa;
            p2_input.mouse_l    <= rx_pkt_cand.mouse_l;
            p2_input.mouse_r    <= rx_pkt_cand.mouse_r;
            p2_input.mouse_m    <= rx_pkt_cand.mouse_m;
            p2_input.reload_req <= rx_pkt_cand.reload_req;
            p2_input.sw_all_up  <= rx_pkt_cand.sw_all_up;
            p2_input.cover_btn  <= rx_pkt_cand.cover_btn;
            p2_input.god_mode   <= rx_pkt_cand.god_mode;
            p2_link_ok          <= 1'b1;
            link_wdog           <= 24'd0;
          end
          rx_byte_cnt <= 3'd0;
        end else begin
          rx_shreg    <= {rx_shreg[INPUT_PKT_BITS-9:0], uart_rx_data};
          rx_xor      <= rx_xor ^ uart_rx_data;
          rx_byte_cnt <= rx_byte_cnt + 3'd1;
        end
      end else if (rx_byte_cnt != 3'd0) begin
        if (rx_idle_cnt >= RX_IDLE_CLKS) begin
          rx_byte_cnt <= 3'd0;
          rx_idle_cnt <= 16'd0;
        end else begin
          rx_idle_cnt <= rx_idle_cnt + 16'd1;
        end
      end
    end
  end

endmodule : pmod_comm_master
