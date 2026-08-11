`timescale 1ns/10ps

// Single-clock, eight-bit-wide custom serial ATCONV top. clk is simultaneously
// the interface clock and the core clock. All functional registers use posedge.
module serial_atconv_top (
	input         clk,
	input         reset_n,
	input         serial_cs_n,
	input         ad_sel,
	input  [7:0]  data_in,
	input         data_in_valid,
	output [7:0]  data_out,
	output        data_out_valid,
	output reg    irq
);

reg [1:0] reset_sync;
wire core_reset_n;

// The external interface is constrained from the falling edge to the
// following rising edge.  Register every serial qualifier and data bit
// together at the chip boundary so the pad/input path ends at a shallow
// staging register and byte alignment is preserved.
reg       serial_cs_n_q;
reg       ad_sel_q;
reg [7:0] data_in_q;
reg       data_in_valid_q;

wire [1:0] mode;
wire byte_phase;
wire frame_start;
wire pixel_valid;
wire pixel_ready;
wire [12:0] pixel_data;
wire protocol_error;

wire core_out_valid;
wire core_out_ready;
wire [9:0] core_out_addr;
wire [12:0] core_out_data;
wire core_busy;
wire core_done;
wire l0_valid_unused;
wire [11:0] l0_addr_unused;
wire [12:0] l0_data_unused;

wire tx_full;
wire tx_empty;
wire tx_wr_en;
wire [22:0] tx_wr_data;
wire tx_rd_en;
wire [22:0] tx_rd_data;
wire encoder_idle;

reg core_done_seen;

// reset_n is sampled by these posedge synchronizer registers. The first stage
// may become metastable if reset_n changes near an edge; the second stage
// prevents that state from entering the functional clock domain. The same pin
// clears the small, explicitly checked FIFO/encoder/decoder-counter banks.
always @(posedge clk) begin
	if (!reset_n)
		reset_sync <= 2'b00;
	else
		reset_sync <= {reset_sync[0], 1'b1};
end

assign core_reset_n = reset_sync[1];

always @(posedge clk) begin
	if (!core_reset_n) begin
		serial_cs_n_q   <= 1'b1;
		ad_sel_q        <= 1'b0;
		data_in_q       <= 8'd0;
		data_in_valid_q <= 1'b0;
	end
	else begin
		serial_cs_n_q   <= serial_cs_n;
		ad_sel_q        <= ad_sel;
		data_in_q       <= data_in;
		data_in_valid_q <= data_in_valid;
	end
end

serial_command_decoder u_decoder (
	.clk            (clk),
	.reset_n        (core_reset_n),
	// Only the decoder pixel counter uses this tester-timed clear.  Decoder
	// control state remains on the synchronized functional reset above.
	.count_reset_n  (reset_n),
	.serial_cs_n    (serial_cs_n_q),
	.ad_sel         (ad_sel_q),
	.data_in        (data_in_q),
	.data_in_valid  (data_in_valid_q),
	.mode           (mode),
	.byte_phase     (byte_phase),
	.frame_start    (frame_start),
	.pixel_valid    (pixel_valid),
	.pixel_ready    (pixel_ready),
	.pixel_data     (pixel_data),
	.protocol_error (protocol_error)
);

// The external format needs two input bytes per pixel. A pooled result can be
// produced no faster than once every four interface clocks, while the encoder
// consumes one FIFO record every four clocks. The 16-entry TX FIFO therefore
// cannot fill under the fixed valid-only ATE schedule (verified in PRESIM).
// Keeping the core always ready removes the FIFO/occupancy-to-core global
// enable path that dominated synthesis and is especially costly after route.
assign core_out_ready = 1'b1;
assign tx_wr_en   = core_out_valid;
assign tx_wr_data = {core_out_addr, core_out_data};

sync_serial_fifo #(
	.DATA_WIDTH (23),
	.ADDR_WIDTH (4),
	.GUARD_FULL (0)
) u_tx_fifo (
	.clk      (clk),
	// The FIFO pointer flops use real asynchronous-clear cells.  Release their
	// clear from the tester-driven reset while clk is low, rather than from
	// reset_sync[1] immediately after a rising edge; the latter can violate a
	// mapped cell's recovery/removal check and drive the pointer state to X.
	// Functional enables remain held inactive by core_reset_n for two clocks.
	.reset_n  (reset_n),
	.clear    (frame_start),
	.wr_en    (tx_wr_en),
	.wr_data  (tx_wr_data),
	.full     (tx_full),
	.rd_en    (tx_rd_en),
	.rd_data  (tx_rd_data),
	.empty    (tx_empty)
);

serial_result_encoder u_encoder (
	.clk            (clk),
	// Like the FIFO pointers, encoder state must map to real clear-flops.
	// Tester-timed reset_n releases while clk is low; tx_empty remains asserted
	// and the synchronized core reset prevents any producer activity meanwhile.
	.reset_n        (reset_n),
	.clear          (frame_start),
	.tx_empty       (tx_empty),
	.tx_data        (tx_rd_data),
	.tx_rd_en       (tx_rd_en),
	.data_out       (data_out),
	.data_out_valid (data_out_valid),
	.idle           (encoder_idle)
);

atconv_stream_core u_core (
	.clk         (clk),
	.reset_n     (core_reset_n),
	.frame_start (frame_start),
	.in_valid    (pixel_valid),
	.in_ready    (pixel_ready),
	.in_data     (pixel_data),
	.out_valid   (core_out_valid),
	.out_ready   (core_out_ready),
	.out_addr    (core_out_addr),
	.out_data    (core_out_data),
	.busy        (core_busy),
	.done        (core_done),
	.l0_valid    (l0_valid_unused),
	.l0_addr     (l0_addr_unused),
	.l0_data     (l0_data_unused)
);

always @(posedge clk) begin
	if (!core_reset_n) begin
		core_done_seen <= 1'b0;
		irq            <= 1'b0;
	end
	else begin
		if (frame_start) begin
			core_done_seen <= 1'b0;
			irq            <= 1'b0;
		end
		else begin
			if (core_done)
				core_done_seen <= 1'b1;

			// irq is a sticky frame-complete level. It rises only after the
			// core has finished and the final four-byte packet has left the
			// output encoder.
			if ((core_done_seen || core_done) &&
			    tx_empty && encoder_idle && !core_out_valid)
				irq <= 1'b1;
		end
	end
end

endmodule
