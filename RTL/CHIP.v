`timescale 1ns/10ps

// TSMC T18 wrapper for the 23-pad, single-clock, valid-only interface.
module CHIP (
	input         clk,
	input         reset_n,
	input         serial_cs_n,
	input         ad_sel,
	input  [7:0]  data_in,
	input         data_in_valid,
	output [7:0]  data_out,
	output        data_out_valid,
	output        irq
);

wire clk_i;
wire reset_n_i;
wire serial_cs_n_i;
wire ad_sel_i;
wire [7:0] data_in_i;
wire data_in_valid_i;
wire [7:0] data_out_o;
wire data_out_valid_o;
wire irq_o;

PDIDGZ PAD_clk         (.PAD(clk),         .C(clk_i));
PDIDGZ PAD_reset_n     (.PAD(reset_n),     .C(reset_n_i));
PDIDGZ PAD_serial_cs_n (.PAD(serial_cs_n), .C(serial_cs_n_i));
PDIDGZ PAD_ad_sel      (.PAD(ad_sel),      .C(ad_sel_i));
PDIDGZ PAD_data_in_0   (.PAD(data_in[0]),  .C(data_in_i[0]));
PDIDGZ PAD_data_in_1   (.PAD(data_in[1]),  .C(data_in_i[1]));
PDIDGZ PAD_data_in_2   (.PAD(data_in[2]),  .C(data_in_i[2]));
PDIDGZ PAD_data_in_3   (.PAD(data_in[3]),  .C(data_in_i[3]));
PDIDGZ PAD_data_in_4   (.PAD(data_in[4]),  .C(data_in_i[4]));
PDIDGZ PAD_data_in_5   (.PAD(data_in[5]),  .C(data_in_i[5]));
PDIDGZ PAD_data_in_6   (.PAD(data_in[6]),  .C(data_in_i[6]));
PDIDGZ PAD_data_in_7   (.PAD(data_in[7]),  .C(data_in_i[7]));
PDIDGZ PAD_data_in_valid (.PAD(data_in_valid), .C(data_in_valid_i));

PDO16CDG PAD_data_out_0 (.I(data_out_o[0]), .PAD(data_out[0]));
PDO16CDG PAD_data_out_1 (.I(data_out_o[1]), .PAD(data_out[1]));
PDO16CDG PAD_data_out_2 (.I(data_out_o[2]), .PAD(data_out[2]));
PDO16CDG PAD_data_out_3 (.I(data_out_o[3]), .PAD(data_out[3]));
PDO16CDG PAD_data_out_4 (.I(data_out_o[4]), .PAD(data_out[4]));
PDO16CDG PAD_data_out_5 (.I(data_out_o[5]), .PAD(data_out[5]));
PDO16CDG PAD_data_out_6 (.I(data_out_o[6]), .PAD(data_out[6]));
PDO16CDG PAD_data_out_7 (.I(data_out_o[7]), .PAD(data_out[7]));
PDO16CDG PAD_data_out_valid (.I(data_out_valid_o), .PAD(data_out_valid));
PDO16CDG PAD_irq        (.I(irq_o),         .PAD(irq));

serial_atconv_top u_atconv (
	.clk         (clk_i),
	.reset_n     (reset_n_i),
	.serial_cs_n (serial_cs_n_i),
	.ad_sel      (ad_sel_i),
	.data_in     (data_in_i),
	.data_in_valid (data_in_valid_i),
	.data_out    (data_out_o),
	.data_out_valid (data_out_valid_o),
	.irq         (irq_o)
);

endmodule
