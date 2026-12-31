// EE3201 - MAC, second version for Level 3: multiplier in three stages, L = 6
//   stage 1: input registers
//   stage 2: A times each octal digit of B (3 rows each), and -A for the sign bit
//   stage 3: two sums of three terms
//   stage 4: 32-bit product
//   stage 5: accumulator, lower 16 bits, carry registered
//   stage 6: accumulator, upper 16 bits with that carry, and the overflow flag
// Every stage of the multiplier adds at most three numbers, so it holds one
// carry-save level and one adder. The accumulator is that of mac_l3.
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
  logic [5:1] vld_q, clr_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      vld_q <= '0;
      clr_q <= '0;
    end else begin
      vld_q <= {vld_q[4:1], op_vld_i};
      clr_q <= {clr_q[4:1], op_clr_i};
    end
  end

  // Stages 1 to 4: multiplier
  //   B = d0 + 8*d1 + 64*d2 + 512*(d3 + 8*d4 - 64*B[15]),  d = 0..7
  logic signed [15:0] a1_q, b1_q;                       // stage 1
  logic signed [18:0] q0_q, q1_q, q2_q, q3_q, q4_q;     // stage 2: A*d
  logic signed [16:0] qn_q;                             // stage 2: -A or 0
  logic signed [24:0] lo3_q;                            // stage 3: A*B[8:0]
  logic signed [22:0] hi3_q;                            // stage 3: A*B[15:9]
  logic signed [22:0] p_hi;
  logic        [31:0] p4_q;                             // stage 4

  assign p_hi = hi3_q + $signed({{7{lo3_q[24]}}, lo3_q[24:9]});

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      a1_q  <= '0;
      b1_q  <= '0;
      q0_q  <= '0;
      q1_q  <= '0;
      q2_q  <= '0;
      q3_q  <= '0;
      q4_q  <= '0;
      qn_q  <= '0;
      lo3_q <= '0;
      hi3_q <= '0;
      p4_q  <= '0;
    end else begin
      a1_q  <= op_adat_i;
      b1_q  <= op_bdat_i;
      q0_q  <= a1_q * $signed({1'b0, b1_q[2:0]});
      q1_q  <= a1_q * $signed({1'b0, b1_q[5:3]});
      q2_q  <= a1_q * $signed({1'b0, b1_q[8:6]});
      q3_q  <= a1_q * $signed({1'b0, b1_q[11:9]});
      q4_q  <= a1_q * $signed({1'b0, b1_q[14:12]});
      qn_q  <= b1_q[15] ? -17'(a1_q) : 17'sd0;
      lo3_q <= 25'(q0_q) + (25'(q1_q) <<< 3) + (25'(q2_q) <<< 6);
      hi3_q <= 23'(q3_q) + (23'(q4_q) <<< 3) + (23'(qn_q) <<< 6);
      p4_q  <= {p_hi, lo3_q[8:0]};
    end
  end

  // Stage 5: lower half of the accumulator
  logic [15:0] lo_q;
  logic        carry_q;
  logic [15:0] p5_hi_q;                   // upper half of the product waits here
  logic [16:0] lo_sum;

  assign lo_sum = {1'b0, clr_q[4] ? 16'd0 : lo_q} + {1'b0, p4_q[15:0]};

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      lo_q    <= '0;
      carry_q <= 1'b0;
      p5_hi_q <= '0;
    end else begin
      p5_hi_q <= p4_q[31:16];
      if (vld_q[4]) begin
        lo_q    <= lo_sum[15:0];
        carry_q <= lo_sum[16];
      end
    end
  end

  // Stage 6: upper half, overflow flag, aligned output
  logic [15:0] hi_q, lo_out_q;
  logic [15:0] hi_old, hi_sum;
  logic        add_ovf;

  assign hi_old  = clr_q[5] ? 16'd0 : hi_q;
  assign hi_sum  = hi_old + p5_hi_q + {15'd0, carry_q};
  // Sign test on the upper halves. After a clear hi_old is 0 and the carry is 0,
  // so the product alone can never set the flag.
  assign add_ovf = (hi_old[15] == p5_hi_q[15]) && (hi_sum[15] != p5_hi_q[15]);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      hi_q      <= '0;
      lo_out_q  <= '0;
      mac_ovf_o <= 1'b0;
      mac_vld_o <= 1'b0;
    end else begin
      mac_vld_o <= vld_q[5];
      if (vld_q[5]) begin
        hi_q      <= hi_sum;
        lo_out_q  <= lo_q;
        mac_ovf_o <= (clr_q[5] ? 1'b0 : mac_ovf_o) | add_ovf;
      end
    end
  end

  assign mac_dat_o = {hi_q, lo_out_q};    // straight from registers

endmodule
