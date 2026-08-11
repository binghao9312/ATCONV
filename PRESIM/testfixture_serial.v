`timescale 1ns/10ps

module testfixture_serial;

localparam HALF_CYCLE = 7.5; // 66.67 MHz single clock (15 ns period)
localparam MAX_DRAIN_CYCLES = 20000;
localparam PADDED_PIXELS = 4624;

reg clk;
reg reset_n;
reg serial_cs_n;
reg ad_sel;
reg [7:0] data_in;
reg data_in_valid;
wire [7:0] data_out;
wire data_out_valid;
wire irq;

reg [12:0] img_data [0:4095];
reg [12:0] padded_img [0:PADDED_PIXELS-1];
reg [12:0] layer0_golden [0:4095];
reg [12:0] layer1_golden [0:1023];

integer pixel_index;
integer pad_row;
integer pad_col;
integer source_row;
integer source_col;
integer result_count;
integer output_byte_count;
integer l0_count;
integer err0;
integer err1;
integer drain_cycles;
integer early_irq_errors;
integer cycle_count;
integer trace_fd;
reg [1:0] packet_phase;
reg [9:0] packet_addr;
reg [12:0] packet_data;

`ifdef T18_PAD_SIM
CHIP dut (
	.clk            (clk),
	.reset_n        (reset_n),
	.serial_cs_n    (serial_cs_n),
	.ad_sel         (ad_sel),
	.data_in        (data_in),
	.data_in_valid  (data_in_valid),
	.data_out       (data_out),
	.data_out_valid (data_out_valid),
	.irq            (irq)
);
`define CORE_DUT dut.u_atconv
`else
serial_atconv_top dut (
	.clk            (clk),
	.reset_n        (reset_n),
	.serial_cs_n    (serial_cs_n),
	.ad_sel         (ad_sel),
	.data_in        (data_in),
	.data_in_valid  (data_in_valid),
	.data_out       (data_out),
	.data_out_valid (data_out_valid),
	.irq            (irq)
);
`define CORE_DUT dut
`endif

task drive_byte;
	input select_data;
	input [7:0] tx_data;
	begin
		ad_sel = select_data;
		data_in = tx_data;
		data_in_valid = 1'b1;
		#HALF_CYCLE clk = 1'b1;
		#HALF_CYCLE clk = 1'b0;
	end
endtask

task drive_command;
	input [7:0] command;
	begin
		drive_byte(1'b0, command);
	end
endtask

task drive_word;
	input [15:0] tx_data;
	begin
		drive_byte(1'b1, tx_data[15:8]);
		drive_byte(1'b1, tx_data[7:0]);
	end
endtask

task idle_clock;
	begin
		data_in_valid = 1'b0;
		data_in = 8'd0;
		#HALF_CYCLE clk = 1'b1;
		#HALF_CYCLE clk = 1'b0;
	end
endtask

always @(negedge clk) begin
	if (reset_n) begin
		if (data_out_valid === 1'b1) begin
			output_byte_count = output_byte_count + 1;
			case (packet_phase)
				2'd0: begin
					if (data_out[7:2] !== 6'b000000) begin
						err1 = err1 + 1;
						$display("ERROR: reserved address-header bits are %b",
						         data_out[7:2]);
					end
					packet_addr = 10'd0;
					packet_addr[9:8] = data_out[1:0];
					packet_phase = 2'd1;
				end
				2'd1: begin
					packet_addr[7:0] = data_out;
					packet_phase = 2'd2;
				end
				2'd2: begin
					if (data_out[7:5] !== 3'b000) begin
						err1 = err1 + 1;
						$display("ERROR: reserved result-data bits are %b",
						         data_out[7:5]);
					end
					packet_data = 13'd0;
					packet_data[12:8] = data_out[4:0];
					packet_phase = 2'd3;
				end
				default: begin
					packet_data[7:0] = data_out;
					if (result_count >= 1024) begin
						err1 = err1 + 1;
						$display("ERROR: unexpected extra result addr=%0d data=%h",
						         packet_addr, packet_data);
					end
					else begin
						if (packet_addr !== result_count[9:0]) begin
							err1 = err1 + 1;
							if (err1 <= 20)
								$display("ERROR L1 address: got %0d expected %0d",
								         packet_addr, result_count);
						end
						if (packet_data !== layer1_golden[result_count]) begin
							err1 = err1 + 1;
							if (err1 <= 20)
								$display("ERROR L1[%0d]: got %h expected %h",
								         result_count, packet_data,
								         layer1_golden[result_count]);
						end
						result_count = result_count + 1;
					end
					packet_phase = 2'd0;
				end
			endcase
		end
		else if (data_out_valid !== 1'b0) begin
			err1 = err1 + 1;
			if (err1 <= 20)
				$display("ERROR: data_out_valid is unknown");
		end
		else if (packet_phase != 2'd0) begin
			err1 = err1 + 1;
			$display("ERROR: data_out_valid dropped inside a four-byte packet");
		end

		if (irq && (result_count < 1024)) begin
			early_irq_errors = early_irq_errors + 1;
			if (early_irq_errors <= 4)
				$display("ERROR: irq asserted before all result bytes completed");
		end
	end
end

always @(negedge clk) begin
	cycle_count = cycle_count + 1;
	if (trace_fd != 0)
		$fwrite(trace_fd, "%0d,%b,%b,%b,%b,%02h,%b,%02h,%b\n",
		        cycle_count, reset_n, serial_cs_n, ad_sel,
		        data_in_valid, data_in, data_out_valid, data_out, irq);
end

always @(negedge clk) begin
	if (`CORE_DUT.u_core.l0_valid === 1'b1) begin
		if (l0_count >= 4096) begin
			err0 = err0 + 1;
			$display("ERROR: unexpected extra Layer 0 result");
		end
		else begin
			if (`CORE_DUT.u_core.l0_addr !== l0_count[11:0]) begin
				err0 = err0 + 1;
				if (err0 <= 20)
					$display("ERROR L0 address: got %0d expected %0d",
					         `CORE_DUT.u_core.l0_addr, l0_count);
			end
			if (`CORE_DUT.u_core.l0_data !== layer0_golden[l0_count]) begin
				err0 = err0 + 1;
				if (err0 <= 20)
					$display("ERROR L0[%0d]: got %h expected %h",
					         l0_count, `CORE_DUT.u_core.l0_data,
					         layer0_golden[l0_count]);
			end
			l0_count = l0_count + 1;
		end
	end
end

initial begin
	clk = 1'b0;
	reset_n = 1'b0;
	serial_cs_n = 1'b1;
	ad_sel = 1'b0;
	data_in = 8'd0;
	data_in_valid = 1'b0;
	result_count = 0;
	output_byte_count = 0;
	l0_count = 0;
	err0 = 0;
	err1 = 0;
	drain_cycles = 0;
	early_irq_errors = 0;
	cycle_count = 0;
	packet_phase = 2'd0;
	packet_addr = 10'd0;
	packet_data = 13'd0;

	$readmemb("./data/img.dat", img_data);
	$readmemb("./data/layer0_golden.dat", layer0_golden);
	$readmemb("./data/layer1_golden.dat", layer1_golden);

	// The tester, not the DUT, constructs the two-pixel replicate border.
	// The transmitted frame is therefore 68x68 in padded row-major order.
	for (pad_row = 0; pad_row < 68; pad_row = pad_row + 1) begin
		if (pad_row < 2)
			source_row = 0;
		else if (pad_row > 65)
			source_row = 63;
		else
			source_row = pad_row - 2;

		for (pad_col = 0; pad_col < 68; pad_col = pad_col + 1) begin
			if (pad_col < 2)
				source_col = 0;
			else if (pad_col > 65)
				source_col = 63;
			else
				source_col = pad_col - 2;

			padded_img[(pad_row * 68) + pad_col] =
				img_data[(source_row * 64) + source_col];
		end
	end
`ifdef T18_PAD_SIM
	trace_fd = $fopen("PRESIM/build/pad_stub/ate_cycle_trace.csv", "w");
`else
	trace_fd = $fopen("PRESIM/build/core/ate_cycle_trace.csv", "w");
`endif
	if (trace_fd == 0) begin
		$display("ERROR: cannot create PRESIM ATE cycle trace");
		$finish;
	end
	$fwrite(trace_fd,
	        "cycle,reset_n,serial_cs_n,ad_sel,data_in_valid,data_in,data_out_valid,data_out,irq\n");

	$display("-----------------------------------------------------");
	$display("8-bit fixed-cycle valid-only ATCONV simulation");
	$display("-----------------------------------------------------");

	repeat (8) idle_clock;
	if (`CORE_DUT.reset_sync !== 2'b00) begin
		$display("ERROR: PRESIM reset synchronizer did not assert: reset_sync=%b",
		         `CORE_DUT.reset_sync);
		$finish;
	end
	reset_n = 1'b1;
	repeat (4) idle_clock;
	if (`CORE_DUT.reset_sync !== 2'b11) begin
		$display("ERROR: PRESIM reset synchronizer did not release: reset_sync=%b",
		         `CORE_DUT.reset_sync);
		$finish;
	end
	if ((data_out_valid !== 1'b0) || (irq !== 1'b0)) begin
		$display("ERROR: PRESIM outputs are unknown/non-idle after reset: valid=%b irq=%b",
		         data_out_valid, irq);
		$finish;
	end

	serial_cs_n = 1'b0;
	drive_command(8'h10);
	serial_cs_n = 1'b1;
	idle_clock;

	serial_cs_n = 1'b0;
	drive_command(8'h20);
	for (pixel_index = 0; pixel_index < PADDED_PIXELS;
	     pixel_index = pixel_index + 1)
		drive_word({3'b000, padded_img[pixel_index]});
	serial_cs_n = 1'b1;
	idle_clock;

	serial_cs_n = 1'b0;
	drive_command(8'h30);
	serial_cs_n = 1'b1;
	while ((irq !== 1'b1) && (drain_cycles < MAX_DRAIN_CYCLES)) begin
		idle_clock;
		drain_cycles = drain_cycles + 1;
	end

	repeat (4) idle_clock;

	$display("-----------------------------------------------------");
	$display("Layer 0 count=%0d errors=%0d", l0_count, err0);
	$display("Layer 1 count=%0d errors=%0d bytes=%0d",
	         result_count, err1, output_byte_count);
	$display("Drain cycles=%0d irq=%0d early_irq_errors=%0d",
	         drain_cycles, irq, early_irq_errors);
	$display("Decoder pixels=%0d protocol_error=%0d packet_phase=%0d",
	         `CORE_DUT.u_decoder.pixel_count,
	         `CORE_DUT.protocol_error, packet_phase);

	if ((`CORE_DUT.u_decoder.pixel_count == 13'd4624) &&
	    (l0_count == 4096) && (result_count == 1024) &&
	    (output_byte_count == 4096) &&
	    (err0 == 0) && (err1 == 0) &&
	    (early_irq_errors == 0) && (packet_phase == 2'd0) &&
	    (`CORE_DUT.protocol_error == 1'b0) && irq)
		$display("8-BIT FIXED-CYCLE VALID-ONLY ATCONV: PASS");
	else
		$display("8-BIT FIXED-CYCLE VALID-ONLY ATCONV: FAIL");
	$display("-----------------------------------------------------");
	if (trace_fd != 0)
		$fclose(trace_fd);
	$finish;
end

initial begin
	#1000000;
	$display("ERROR: 8-bit fixed-cycle simulation timeout");
	$finish;
end

endmodule

`undef CORE_DUT
