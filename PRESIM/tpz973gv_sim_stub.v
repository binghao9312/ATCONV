`timescale 1ns/10ps

// Functional stubs for local wrapper-level RTL simulation only.
// Do not compile this file together with the real T18 tpz973gv.v model.
`ifndef TPZ973GV_EXTERNAL_MODELS
module PDIDGZ (
	input  PAD,
	output C
);
assign C = PAD;
endmodule

module PDO16CDG (
	input  I,
	output PAD
);
assign PAD = I;
endmodule
`endif
