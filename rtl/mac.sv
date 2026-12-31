// EE3201 - Extended Module: MAC, direct architecture, latency L = 1
//   op_clr_i = 1 : Y <- A*B        (new sum starts with this pair)
//   op_clr_i = 0 : Y <- Y + A*B    (modulo 2^32)
// Critical loop: mac_dat_o -> adder -> clear mux -> valid mux -> mac_dat_o
`timescale 1ns/1ps

module mac (
  input  logic               clk_i,
  input  logic               rst_ni,      // asynchronous, active low

  input  logic signed [15:0] op_adat_i,
  input  logic signed [15:0] op_bdat_i,
  input  logic               op_vld_i,
  input  logic               op_clr_i,    // meaningful only when op_vld_i = 1

  output logic signed [31:0] mac_dat_o,
  output logic               mac_vld_o,
  output logic               mac_ovf_o    // sticky until the next clearing pair
);

  logic signed [31:0] prod;      // 16x16 signed always fits in 32 bits
  logic signed [31:0] sum;       // wraps modulo 2^32
  logic               add_ovf;   // this addition overflows
  logic signed [31:0] acc_next;
  logic               ovf_next;

  assign prod = op_adat_i * op_bdat_i;
  assign sum  = mac_dat_o + prod;

  // Overflow: both addends have the same sign, the sum has the other one
  assign add_ovf = (mac_dat_o[31] == prod[31]) && (sum[31] != prod[31]);

  // A clearing pair loads its own product and cannot overflow
  assign acc_next = op_clr_i ? prod : sum;
  assign ovf_next = op_clr_i ? 1'b0 : (mac_ovf_o | add_ovf);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      mac_dat_o <= 32'sd0;
      mac_ovf_o <= 1'b0;
      mac_vld_o <= 1'b0;
    end else begin
      mac_vld_o <= op_vld_i;
      if (op_vld_i) begin        // no valid pair: sum and flag hold
        mac_dat_o <= acc_next;
        mac_ovf_o <= ovf_next;
      end
    end
  end

endmodule
