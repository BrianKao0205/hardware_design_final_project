// ============================================================================
// Project : 王廷基大戰楊舜仁 (Basys 3 Dual-Board FPGA MOBA)
// Module  : uart_rx
// File    : final.srcs/sources_1/new/comm/uart_rx.sv
// Author  : 蘇昱亘 (Group 13)
// Desc    : 8N1 UART Receiver with 2-FF CDC + 3-tap majority glitch filter +
//           3-point mid-bit majority voting (3/8, 4/8, 5/8) for robust
//           DuPont-wire reception across independent Basys 3 clocks.
// ============================================================================
`timescale 1ns / 1ps

module uart_rx #(
  parameter int unsigned CLKS_PER_BIT = 400 // 250 kbps @ 100 MHz
)(
  input  logic       clk,
  input  logic       rst_n,
  input  logic       rx_pin,
  output logic       rx_valid,
  output logic [7:0] rx_data
);

  // 2-FF CDC synchronizer + 3-tap majority glitch filter
  logic rx_s1, rx_s2, rx_f1, rx_f2, rx_filt, rx_prev;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rx_s1   <= 1'b1;
      rx_s2   <= 1'b1;
      rx_f1   <= 1'b1;
      rx_f2   <= 1'b1;
      rx_filt <= 1'b1;
      rx_prev <= 1'b1;
    end else begin
      rx_s1   <= rx_pin;
      rx_s2   <= rx_s1;
      rx_f1   <= rx_s2;
      rx_f2   <= rx_f1;
      rx_filt <= (rx_s2 & rx_f1) | (rx_f1 & rx_f2) | (rx_s2 & rx_f2);
      rx_prev <= rx_filt;
    end
  end

  typedef enum logic [1:0] {
    ST_IDLE,
    ST_START,
    ST_DATA,
    ST_STOP
  } state_e;

  state_e      state;
  logic [15:0] clk_cnt;
  logic [2:0]  bit_idx;
  logic [7:0]  shreg;
  logic [1:0]  vote_cnt;

  localparam logic [15:0] SAMPLE_Q1 = 16'((CLKS_PER_BIT * 3) / 8);
  localparam logic [15:0] SAMPLE_Q2 = 16'(CLKS_PER_BIT / 2);
  localparam logic [15:0] SAMPLE_Q3 = 16'((CLKS_PER_BIT * 5) / 8);
  localparam logic [15:0] BIT_END   = 16'(CLKS_PER_BIT - 1);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state    <= ST_IDLE;
      clk_cnt  <= 16'd0;
      bit_idx  <= 3'd0;
      shreg    <= 8'h00;
      vote_cnt <= 2'd0;
      rx_valid <= 1'b0;
      rx_data  <= 8'h00;
    end else begin
      rx_valid <= 1'b0;

      case (state)
        ST_IDLE: begin
          // Falling edge on filtered RX starts frame
          if (rx_prev && !rx_filt) begin
            clk_cnt  <= 16'd0;
            vote_cnt <= 2'd0;
            state    <= ST_START;
          end
        end

        ST_START: begin
          if (clk_cnt == SAMPLE_Q1 || clk_cnt == SAMPLE_Q2 || clk_cnt == SAMPLE_Q3) begin
            if (!rx_filt) vote_cnt <= vote_cnt + 2'd1;
          end

          if (clk_cnt == SAMPLE_Q3 + 16'd1 && vote_cnt < 2'd2) begin
            // False start glitch -> abort immediately
            clk_cnt  <= 16'd0;
            vote_cnt <= 2'd0;
            state    <= ST_IDLE;
          end else if (clk_cnt >= BIT_END) begin
            clk_cnt  <= 16'd0;
            bit_idx  <= 3'd0;
            vote_cnt <= 2'd0;
            state    <= ST_DATA;
          end else begin
            clk_cnt <= clk_cnt + 16'd1;
          end
        end

        ST_DATA: begin
          if (clk_cnt == SAMPLE_Q1 || clk_cnt == SAMPLE_Q2 || clk_cnt == SAMPLE_Q3) begin
            if (rx_filt) vote_cnt <= vote_cnt + 2'd1;
          end

          if (clk_cnt >= BIT_END) begin
            clk_cnt        <= 16'd0;
            shreg[bit_idx] <= (vote_cnt >= 2'd2);
            vote_cnt       <= 2'd0;
            if (bit_idx == 3'd7) begin
              state <= ST_STOP;
            end else begin
              bit_idx <= bit_idx + 3'd1;
            end
          end else begin
            clk_cnt <= clk_cnt + 16'd1;
          end
        end

        ST_STOP: begin
          if (clk_cnt == SAMPLE_Q1 || clk_cnt == SAMPLE_Q2 || clk_cnt == SAMPLE_Q3) begin
            if (rx_filt) vote_cnt <= vote_cnt + 2'd1;
          end

          if (clk_cnt >= SAMPLE_Q3 + 16'd1) begin
            clk_cnt  <= 16'd0;
            vote_cnt <= 2'd0;
            if (vote_cnt >= 2'd2) begin // Valid majority stop bit
              rx_data  <= shreg;
              rx_valid <= 1'b1;
            end
            state <= ST_IDLE;
          end else begin
            clk_cnt <= clk_cnt + 16'd1;
          end
        end

        default: state <= ST_IDLE;
      endcase
    end
  end

endmodule : uart_rx
