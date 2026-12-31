// EE3201 - MAC, version for Level 3: split multiplier and split accumulator, L = 5
//   stage 1: input registers
//   stage 2: two 16x8 products   A*B = A*B[15:8]*2^8 + A*B[7:0]
//   stage 3: 32-bit product
//   stage 4: accumulator, lower 16 bits, carry registered
//   stage 5: accumulator, upper 16 bits with that carry, and the overflow flag
// Each half is a loop of its own with a 16-bit adder, so the loop is about half
// as deep as a 32-bit one. The lower half waits one cycle at the output, so
// both halves, the flag and the valid leave together.
`timescale 1ns/1ps

module mac (
  input  logic               clk_i,
  input  logic               rst_ni,
  input  logic signed [15:0] op_adat_i,
  input  logic signed [15:0] op_bdat_i,
  input  logic               op_vld_i,
  input  logic               op_clr_i,
  output logic signed [31:0] mac_dat_o,
  output logic               mac_vld_o,
  output logic               mac_ovf_o
);

  // Valid and clear of the pair in each stage: index = stage number
  logic [4:1] vld_q, clr_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      vld_q <= '0;
      clr_q <= '0;
    end else begin
      vld_q <= {vld_q[3:1], op_vld_i};
      clr_q <= {clr_q[3:1], op_clr_i};
    end
  end

  // Stages 1 to 3: multiplier
  logic signed [15:0] a1_q, b1_q;
  logic signed [8:0]  b_lo;               // lower byte of B, always >= 0
  logic signed [7:0]  b_hi;               // upper byte of B, signed
  logic signed [23:0] pp_lo_q, pp_hi_q;   // stage 2
  logic signed [23:0] pp_sum;
  logic        [31:0] p3_q;               // stage 3

  assign b_lo   = $signed({1'b0, b1_q[7:0]});
  assign b_hi   = $signed(b1_q[15:8]);
  // pp_lo_q >>> 8: the lower byte of the product comes from pp_lo_q alone
  assign pp_sum = pp_hi_q + $signed({{8{pp_lo_q[23]}}, pp_lo_q[23:8]});

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      a1_q    <= '0;
      b1_q    <= '0;
      pp_lo_q <= '0;
      pp_hi_q <= '0;
      p3_q    <= '0;
    end else begin
      a1_q    <= op_adat_i;
      b1_q    <= op_bdat_i;
      pp_lo_q <= a1_q * b_lo;
      pp_hi_q <= a1_q * b_hi;
      p3_q    <= {pp_sum, pp_lo_q[7:0]};
    end
  end

  // Stage 4: lower half of the accumulator
  logic [15:0] lo_q;
  logic        carry_q;
  logic [15:0] p4_hi_q;                   // upper half of the product waits here
  logic [16:0] lo_sum;

  assign lo_sum = {1'b0, clr_q[3] ? 16'd0 : lo_q} + {1'b0, p3_q[15:0]};

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      lo_q    <= '0;
      carry_q <= 1'b0;
      p4_hi_q <= '0;
    end else begin
      p4_hi_q <= p3_q[31:16];
      if (vld_q[3]) begin
        lo_q    <= lo_sum[15:0];
        carry_q <= lo_sum[16];
      end
    end
  end

  // Stage 5: upper half, overflow flag, aligned output
  logic [15:0] hi_q, lo_out_q;
  logic [15:0] hi_old, hi_sum;
  logic        add_ovf;

  assign hi_old  = clr_q[4] ? 16'd0 : hi_q;
  assign hi_sum  = hi_old + p4_hi_q + {15'd0, carry_q};
  // Sign test on the upper halves. After a clear hi_old is 0 and the carry is 0,
  // so the product alone can never set the flag.
  assign add_ovf = (hi_old[15] == p4_hi_q[15]) && (hi_sum[15] != p4_hi_q[15]);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      hi_q      <= '0;
      lo_out_q  <= '0;
      mac_ovf_o <= 1'b0;
      mac_vld_o <= 1'b0;
    end else begin
      mac_vld_o <= vld_q[4];
      if (vld_q[4]) begin
        hi_q      <= hi_sum;
        lo_out_q  <= lo_q;
        mac_ovf_o <= (clr_q[4] ? 1'b0 : mac_ovf_o) | add_ovf;
      end
    end
  end

  assign mac_dat_o = {hi_q, lo_out_q};    // straight from registers

endmodule
