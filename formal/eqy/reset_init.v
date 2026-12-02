// Gives every async-reset flop the power-up value it has after reset, so that
// flops that exist on only one side (e.g. re-encoded FSM state) start in the
// same state in the proof instead of an arbitrary one. The output wire keeps its name.
(* techmap_celltype = "$adff" *)
module reset_init_adff (CLK, ARST, D, Q);
  parameter WIDTH = 1, CLK_POLARITY = 1, ARST_POLARITY = 1;
  parameter [WIDTH-1:0] ARST_VALUE = 0;
  input CLK, ARST;
  input [WIDTH-1:0] D;
  output reg [WIDTH-1:0] Q = ARST_VALUE;
  wire c = CLK_POLARITY ? CLK : ~CLK;
  wire r = ARST_POLARITY ? ARST : ~ARST;
  always @(posedge c, posedge r) if (r) Q <= ARST_VALUE; else Q <= D;
endmodule

(* techmap_celltype = "$adffe" *)
module reset_init_adffe (CLK, ARST, EN, D, Q);
  parameter WIDTH = 1, CLK_POLARITY = 1, EN_POLARITY = 1, ARST_POLARITY = 1;
  parameter [WIDTH-1:0] ARST_VALUE = 0;
  input CLK, ARST, EN;
  input [WIDTH-1:0] D;
  output reg [WIDTH-1:0] Q = ARST_VALUE;
  wire c = CLK_POLARITY ? CLK : ~CLK;
  wire r = ARST_POLARITY ? ARST : ~ARST;
  wire e = EN_POLARITY ? EN : ~EN;
  always @(posedge c, posedge r) if (r) Q <= ARST_VALUE; else if (e) Q <= D;
endmodule
