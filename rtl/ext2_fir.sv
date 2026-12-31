// EE3201 - Extension 2: 63-tap FIR filter folded onto one MAC
//   y[n] = sat16( ( sum h[k]*x[n-k] + 2^14 ) >>> 15 ),  k = 0..62, all in Q1.15
// One sample: IDLE -> RUN (63 pairs) -> WAIT (last result) -> OUT -> IDLE
`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Controller: states, tap index, both handshakes
// ---------------------------------------------------------------------------
module ext2_ctrl #(
  parameter int MAC_LATENCY = 1            // L of the MAC in the filter
) (
  input  logic       clk_i,
  input  logic       rst_ni,
  input  logic       smp_vld_i,
  output logic       smp_rdy_o,
  output logic       rsp_vld_o,
  input  logic       rsp_rdy_i,
  output logic       smp_take_o,           // shift the sample into the buffer
  output logic [5:0] idx_o,                // k of the pair being selected
  output logic       op_vld_o,             // registered with the operands
  output logic       op_clr_o,
  output logic       rsp_load_o            // MAC shows the final sum now
);

  typedef enum logic [1:0] {IDLE, RUN, WAIT, OUT} state_e;
  state_e state_q, state_d;

  logic [5:0]           idx_q;
  logic                 last_pair;
  logic [MAC_LATENCY:0] last_q;            // follows the last pair through the MAC

  assign last_pair  = (state_q == RUN) && (idx_q == 6'd62);
  assign smp_rdy_o  = (state_q == IDLE);   // depends on registers only
  assign rsp_vld_o  = (state_q == OUT);
  assign smp_take_o = smp_rdy_o && smp_vld_i;
  assign rsp_load_o = last_q[MAC_LATENCY];
  assign idx_o      = idx_q;

  always_comb begin
    state_d = state_q;
    case (state_q)
      IDLE:    if (smp_vld_i)  state_d = RUN;
      RUN:     if (last_pair)  state_d = WAIT;
      WAIT:    if (rsp_load_o) state_d = OUT;
      OUT:     if (rsp_rdy_i)  state_d = IDLE;
      default:                 state_d = IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q  <= IDLE;
      idx_q    <= '0;
      op_vld_o <= 1'b0;
      op_clr_o <= 1'b0;
      last_q   <= '0;
    end else begin
      state_q  <= state_d;
      idx_q    <= (state_q == RUN && !last_pair) ? idx_q + 6'd1 : 6'd0;
      op_vld_o <= (state_q == RUN);
      op_clr_o <= (state_q == RUN) && (idx_q == 6'd0);
      last_q   <= {last_q[MAC_LATENCY-1:0], last_pair};
    end
  end

endmodule

// ---------------------------------------------------------------------------
// Sample buffer: x[n] at index 0, x[n-62] at index 62
// ---------------------------------------------------------------------------
module ext2_sample_buf (
  input  logic              clk_i,
  input  logic              rst_ni,
  input  logic              shift_i,
  input  logic [15:0]       dat_i,
  output logic [62:0][15:0] buf_o
);
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)      buf_o <= '0;
    else if (shift_i) buf_o <= {buf_o[61:0], dat_i};
  end
endmodule

// ---------------------------------------------------------------------------
// Operand select: two 63:1 multiplexers and the operand registers
// ---------------------------------------------------------------------------
module ext2_op_sel (
  input  logic               clk_i,
  input  logic               rst_ni,
  input  logic [5:0]         idx_i,
  input  logic [62:0][15:0]  coef_i,
  input  logic [62:0][15:0]  smp_i,
  output logic signed [15:0] op_a_o,       // h[k]
  output logic signed [15:0] op_b_o        // x[n-k]
);
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      op_a_o <= '0;
      op_b_o <= '0;
    end else begin
      op_a_o <= coef_i[idx_i];
      op_b_o <= smp_i[idx_i];
    end
  end
endmodule

// ---------------------------------------------------------------------------
// Q2.30 -> Q1.15: round to nearest (half goes towards +inf), then saturate
// ---------------------------------------------------------------------------
module ext2_round_sat (
  input  logic               clk_i,
  input  logic               rst_ni,
  input  logic               load_i,
  input  logic signed [31:0] acc_i,
  output logic signed [15:0] dat_o
);
  logic signed [32:0] rounded;             // one guard bit: +2^14 cannot wrap
  logic signed [17:0] shifted;
  logic signed [15:0] result;

  assign rounded = {acc_i[31], acc_i} + 33'sd16384;
  assign shifted = rounded[32:15];

  assign result = (shifted >  18'sd32767) ? 16'sh7FFF :
                  (shifted < -18'sd32768) ? 16'sh8000 :
                                            $signed(shifted[15:0]);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)     dat_o <= '0;
    else if (load_i) dat_o <= result;
  end
endmodule

// ---------------------------------------------------------------------------
// Top
// ---------------------------------------------------------------------------
module ext2_fir #(
  parameter int MAC_LATENCY = 1
) (
  input  logic               clk_i,
  input  logic               rst_ni,
  input  logic signed [15:0] smp_dat_i,
  input  logic               smp_vld_i,
  output logic               smp_rdy_o,
  output logic signed [15:0] rsp_dat_o,
  output logic               rsp_vld_o,
  input  logic               rsp_rdy_i,
  input  logic [62:0][15:0]  coef_dat_i    // element k is h[k]
);

  logic               smp_take, rsp_load, op_vld, op_clr;
  logic [5:0]         idx;
  logic [62:0][15:0]  smp_buf;
  logic signed [15:0] op_a, op_b;
  logic signed [31:0] mac_dat;
  logic               mac_vld, mac_ovf;    // read by the testbench only

  ext2_ctrl #(.MAC_LATENCY(MAC_LATENCY)) u_ctrl (
    .clk_i, .rst_ni,
    .smp_vld_i, .smp_rdy_o, .rsp_vld_o, .rsp_rdy_i,
    .smp_take_o (smp_take),
    .idx_o      (idx),
    .op_vld_o   (op_vld),
    .op_clr_o   (op_clr),
    .rsp_load_o (rsp_load)
  );

  ext2_sample_buf u_buf (
    .clk_i, .rst_ni,
    .shift_i (smp_take),
    .dat_i   (smp_dat_i),
    .buf_o   (smp_buf)
  );

  ext2_op_sel u_sel (
    .clk_i, .rst_ni,
    .idx_i  (idx),
    .coef_i (coef_dat_i),
    .smp_i  (smp_buf),
    .op_a_o (op_a),
    .op_b_o (op_b)
  );

  mac u_mac (
    .clk_i, .rst_ni,
    .op_adat_i (op_a),
    .op_bdat_i (op_b),
    .op_vld_i  (op_vld),
    .op_clr_i  (op_clr),
    .mac_dat_o (mac_dat),
    .mac_vld_o (mac_vld),
    .mac_ovf_o (mac_ovf)
  );

  ext2_round_sat u_round (
    .clk_i, .rst_ni,
    .load_i (rsp_load),
    .acc_i  (mac_dat),
    .dat_o  (rsp_dat_o)
  );

endmodule
