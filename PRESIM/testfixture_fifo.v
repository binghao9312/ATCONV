`timescale 1ns/10ps

module testfixture_fifo;

localparam DATA_WIDTH = 8;
localparam ADDR_WIDTH = 4;
localparam DEPTH = (1 << ADDR_WIDTH);

reg clk;
reg reset_n;
reg clear;
reg wr_en;
reg [DATA_WIDTH-1:0] wr_data;
reg rd_en;
wire [DATA_WIDTH-1:0] rd_data;
wire full;
wire empty;

integer i;
integer errors;

sync_serial_fifo #(
	.DATA_WIDTH(DATA_WIDTH),
	.ADDR_WIDTH(ADDR_WIDTH)
) dut (
	.clk     (clk),
	.reset_n (reset_n),
	.clear   (clear),
	.wr_en   (wr_en),
	.wr_data (wr_data),
	.full    (full),
	.rd_en   (rd_en),
	.rd_data (rd_data),
	.empty   (empty)
);

always #5 clk = ~clk;

task check_flags;
	input expected_empty;
	input expected_full;
	begin
		if ((empty !== expected_empty) || (full !== expected_full)) begin
			$display("ERROR flags: empty=%b/%b full=%b/%b",
			         empty, expected_empty, full, expected_full);
			errors = errors + 1;
		end
		if ((^dut.wr_ptr === 1'bx) || (^dut.rd_ptr === 1'bx)) begin
			$display("ERROR pointer X: wr_ptr=%b rd_ptr=%b",
			         dut.wr_ptr, dut.rd_ptr);
			errors = errors + 1;
		end
	end
endtask

initial begin
	clk = 1'b0;
	reset_n = 1'b0;
	clear = 1'b0;
	wr_en = 1'b0;
	wr_data = {DATA_WIDTH{1'b0}};
	rd_en = 1'b0;
	errors = 0;

	repeat (3) @(posedge clk);
	#1;
	check_flags(1'b1, 1'b0);
	if ((dut.wr_ptr !== {(ADDR_WIDTH+1){1'b0}}) ||
	    (dut.rd_ptr !== {(ADDR_WIDTH+1){1'b0}})) begin
		$display("ERROR reset pointers: wr_ptr=%b rd_ptr=%b",
		         dut.wr_ptr, dut.rd_ptr);
		errors = errors + 1;
	end

	reset_n = 1'b1;
	wr_en = 1'b1;
	for (i = 0; i < DEPTH; i = i + 1) begin
		wr_data = i[DATA_WIDTH-1:0];
		@(posedge clk);
		#1;
		check_flags(1'b0, (i == (DEPTH-1)));
	end
	wr_en = 1'b0;

	// A full FIFO may accept a write when the same edge also reads. The old
	// oldest value must be observed before its slot is replaced.
	if (rd_data !== {DATA_WIDTH{1'b0}}) begin
		$display("ERROR full-boundary head: got=%0d expected=0", rd_data);
		errors = errors + 1;
	end
	rd_en = 1'b1;
	wr_en = 1'b1;
	wr_data = DEPTH[DATA_WIDTH-1:0];
	@(posedge clk);
	#1;
	check_flags(1'b0, 1'b1);
	wr_en = 1'b0;

	for (i = 1; i <= DEPTH; i = i + 1) begin
		if (rd_data !== i[DATA_WIDTH-1:0]) begin
			$display("ERROR FIFO order[%0d]: got=%0d expected=%0d",
			         i, rd_data, i);
			errors = errors + 1;
		end
		@(posedge clk);
		#1;
		check_flags((i == DEPTH), 1'b0);
	end
	rd_en = 1'b0;

	// Verify that the frame-clear input restores the same known empty state.
	wr_en = 1'b1;
	wr_data = 8'hA5;
	@(posedge clk);
	#1;
	check_flags(1'b0, 1'b0);
	wr_en = 1'b0;
	clear = 1'b1;
	@(posedge clk);
	#1;
	clear = 1'b0;
	check_flags(1'b1, 1'b0);

	if (errors == 0)
		$display("SYNC SERIAL FIFO WRAP-POINTER: PASS");
	else
		$display("SYNC SERIAL FIFO WRAP-POINTER: FAIL errors=%0d", errors);
	$finish;
end

initial begin
	#10000;
	$display("SYNC SERIAL FIFO WRAP-POINTER: TIMEOUT");
	$finish;
end

endmodule
