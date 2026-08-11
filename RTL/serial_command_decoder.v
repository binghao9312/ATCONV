`timescale 1ns/10ps

// Eight-bit-wide custom command/pixel decoder.
//
// ad_sel=0: data_in is one command/address byte.
// ad_sel=1: data_in is one payload byte; two bytes form one 16-bit slot.
//
// Every input must meet setup/hold to posedge clk. No generated, falling-edge,
// or second functional clock is used.
module serial_command_decoder (
	input             clk,
	input             reset_n,
	input             count_reset_n,
	input             serial_cs_n,
	input             ad_sel,
	input      [7:0]  data_in,
	input             data_in_valid,

	output reg [1:0]  mode,
	output reg        byte_phase,
	output reg        frame_start,

	output reg        pixel_valid,
	input             pixel_ready,
	output reg [12:0] pixel_data,

	output reg        protocol_error
);

localparam MODE_COMMAND = 2'd0;
localparam MODE_STREAM  = 2'd1;
localparam MODE_DRAIN   = 2'd2;
localparam MODE_IGNORE  = 2'd3;

localparam CMD_FRAME_BEGIN  = 8'h10;
localparam CMD_PIXEL_STREAM = 8'h20;
localparam CMD_DRAIN_RESULT = 8'h30;
localparam PADDED_PIXELS    = 13'd4624;

reg [7:0]  rx_high_byte;
reg [12:0] pixel_count;
reg        frame_armed;

wire [15:0] received_word;
assign received_word = {rx_high_byte, data_in};

wire frame_begin_cmd;
wire pixel_word_accept;

assign frame_begin_cmd = !serial_cs_n && data_in_valid && !ad_sel &&
	(data_in == CMD_FRAME_BEGIN);

assign pixel_word_accept = !serial_cs_n && data_in_valid && ad_sel &&
	(mode == MODE_STREAM) && byte_phase &&
	(pixel_count < PADDED_PIXELS) && (!pixel_valid || pixel_ready);

// Keep only the pixel counter on real clear-pin flops.  In the strict T18
// mapped simulation, the synchronous reset cone for pixel_count[0] was
// optimized into reconvergent Q/~Q logic: its D input remained X throughout
// reset, then polluted the carry chain and pixel_valid.  The external reset is
// released while clk is low, and this small state bank is checked explicitly
// for mapped clear cells by SYN/dc.tcl.  All other decoder state keeps the
// synchronized functional reset below.
always @(posedge clk or negedge count_reset_n) begin
	if (!count_reset_n)
		pixel_count <= 13'd0;
	else if (frame_begin_cmd)
		pixel_count <= 13'd0;
	else if (pixel_word_accept)
		pixel_count <= pixel_count + 13'd1;
end

always @(posedge clk) begin
	if (!reset_n) begin
		mode           <= MODE_COMMAND;
		byte_phase     <= 1'b0;
		rx_high_byte   <= 8'd0;
		frame_start    <= 1'b0;
		pixel_valid    <= 1'b0;
		pixel_data     <= 13'd0;
		frame_armed    <= 1'b0;
		protocol_error <= 1'b0;
	end
	else begin
		frame_start <= 1'b0;

		if (pixel_valid && pixel_ready)
			pixel_valid <= 1'b0;

		if (serial_cs_n) begin
			// CS is synchronous. Ending a payload transaction after only
			// the high byte is a framing error.
			if (((mode == MODE_STREAM) || (mode == MODE_DRAIN)) &&
			    byte_phase)
				protocol_error <= 1'b1;
			mode         <= MODE_COMMAND;
			byte_phase   <= 1'b0;
			rx_high_byte <= 8'd0;
		end
		else if (data_in_valid) begin
			// data_in_valid is a tester-driven cycle qualifier, not one side
			// of a ready/valid handshake. The chip never asks the tester to
			// retry or wait for a ready output.
			if (!ad_sel) begin
				// A command/address byte is legal only at a 16-bit boundary.
				if (byte_phase)
					protocol_error <= 1'b1;
				byte_phase   <= 1'b0;
				rx_high_byte <= 8'd0;

				case (data_in)
					CMD_FRAME_BEGIN: begin
						frame_start    <= 1'b1;
						pixel_valid    <= 1'b0;
						frame_armed    <= 1'b1;
						protocol_error <= 1'b0;
						mode           <= MODE_IGNORE;
					end

					CMD_PIXEL_STREAM: begin
						if (!frame_armed) begin
							protocol_error <= 1'b1;
							mode           <= MODE_IGNORE;
						end
						else
							mode <= MODE_STREAM;
					end

					CMD_DRAIN_RESULT: begin
						if (!frame_armed ||
						    (pixel_count != PADDED_PIXELS)) begin
							protocol_error <= 1'b1;
							mode           <= MODE_IGNORE;
						end
						else
							mode <= MODE_DRAIN;
					end

					default: begin
						protocol_error <= 1'b1;
						mode           <= MODE_IGNORE;
					end
				endcase
			end
			else begin
				case (mode)
					MODE_STREAM: begin
						if (!byte_phase) begin
							rx_high_byte <= data_in;
							byte_phase   <= 1'b1;
						end
						else begin
							byte_phase <= 1'b0;

							if (received_word[15:13] != 3'b000)
								protocol_error <= 1'b1;

							if (pixel_count >= PADDED_PIXELS)
								protocol_error <= 1'b1;
							else if (!pixel_valid || pixel_ready) begin
								pixel_data  <= received_word[12:0];
								pixel_valid <= 1'b1;
							end
							else
								protocol_error <= 1'b1;
						end
					end

					// Output drain is autonomous. Payload bytes are not
					// required and are rejected to keep the ATE pattern
					// unambiguous.
					MODE_DRAIN: begin
						byte_phase     <= 1'b0;
						protocol_error <= 1'b1;
					end

					default: begin
						byte_phase     <= 1'b0;
						protocol_error <= 1'b1;
					end
				endcase
			end
		end
	end
end

endmodule
