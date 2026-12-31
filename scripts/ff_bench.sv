// Flip-flop bench (Section 3.1 b): one register with asynchronous reset.
// ff_syn.tcl forces it to DFFRHQX1; run.sh checks the netlist.
module ff_bench (
  input  logic clk_i,
  input  logic rst_ni,
  input  logic d_i,
  output logic q_o
);
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) q_o <= 1'b0;
    else         q_o <= d_i;
endmodule
