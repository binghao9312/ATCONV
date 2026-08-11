`timescale 1ns/10ps

// Small single-clock first-word-fall-through FIFO.
module sync_serial_fifo #(
	parameter DATA_WIDTH = 16,
	parameter ADDR_WIDTH = 4,
	// Set to zero only when the surrounding fixed-rate protocol proves that
	// full is unreachable. The default keeps the general-purpose protection.
	parameter GUARD_FULL = 1
) (
	input                       clk,
	input                       reset_n,
	input                       clear,
	input                       wr_en,
	input      [DATA_WIDTH-1:0] wr_data,
	output                      full,
	input                       rd_en,
	output     [DATA_WIDTH-1:0] rd_data,
	output                      empty
);

localparam DEPTH = (1 << ADDR_WIDTH);
localparam PTR_WIDTH = ADDR_WIDTH + 1;

reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
// The extra MSB is a wrap/phase bit. Equal pointers mean empty; equal address
// bits with opposite phase bits mean full. This avoids a separate occupancy
// counter, whose mapped state was observed remaining X in gate-level reset
// simulation even though both pointers reset correctly.
reg [PTR_WIDTH-1:0] wr_ptr;
reg [PTR_WIDTH-1:0] rd_ptr;

wire read_do;
wire write_do;
wire address_equal;

assign address_equal =
	(wr_ptr[ADDR_WIDTH-1:0] == rd_ptr[ADDR_WIDTH-1:0]);
assign empty = (wr_ptr == rd_ptr);
assign full = address_equal &&
	(wr_ptr[ADDR_WIDTH] != rd_ptr[ADDR_WIDTH]);
assign rd_data = mem[rd_ptr[ADDR_WIDTH-1:0]];

assign read_do = rd_en && !empty;
// A simultaneous read frees one slot, so a guarded full FIFO may still accept
// a write. The fixed-rate TX instance disables this guard after PRESIM proves
// full unreachable, removing rd_ptr/full comparison from its write-data path.
assign write_do = wr_en && (!GUARD_FULL || !full || read_do);

// Use reset_n as the flip-flop clear pin so gate-level reset cannot be hidden
// behind X-pessimistic D-input logic. In serial_atconv_top this is the external
// reset request, released by the tester while clk is low. Functional enables
// remain under the two-stage core reset, so the pointers cannot advance until
// well after asynchronous-clear recovery/removal has been satisfied.
always @(posedge clk or negedge reset_n) begin
	if (!reset_n) begin
		wr_ptr <= {PTR_WIDTH{1'b0}};
		rd_ptr <= {PTR_WIDTH{1'b0}};
	end
	else if (clear) begin
		wr_ptr <= {PTR_WIDTH{1'b0}};
		rd_ptr <= {PTR_WIDTH{1'b0}};
	end
	else begin
		if (write_do)
			wr_ptr <= wr_ptr + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
		if (read_do)
			rd_ptr <= rd_ptr + {{(PTR_WIDTH-1){1'b0}}, 1'b1};
	end
end

// FIFO storage is intentionally not reset; rd_data is ignored while empty.
// Keeping the RAM write out of the asynchronous pointer-reset block also
// allows synthesis to retain ordinary memory/register implementations.
always @(posedge clk) begin
	if (write_do)
		mem[wr_ptr[ADDR_WIDTH-1:0]] <= wr_data;
end

endmodule
