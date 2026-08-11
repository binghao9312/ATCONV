`timescale 1ns/10ps

// Fixed-format, valid-only result encoder.
//
// Each accepted FIFO record is emitted as four consecutive bytes:
//   byte 0 = {6'b0, result_addr[9:8]}
//   byte 1 = result_addr[7:0]
//   byte 2 = {3'b0, result_data[12:8]}
//   byte 3 = result_data[7:0]
//
// There is deliberately no output-ready input. data_out_valid is a
// deterministic qualifier for an ATE compare vector, not a handshake.
module serial_result_encoder (
	input             clk,
	input             reset_n,
	input             clear,

	input             tx_empty,
	input      [22:0] tx_data,
	output            tx_rd_en,
	output reg [7:0]  data_out,
	output reg        data_out_valid,
	output            idle
);

reg        active;
reg [1:0]  byte_index;
reg [22:0] packet_reg;

wire [7:0] packet_byte_0;
wire [7:0] packet_byte_1;
wire [7:0] packet_byte_2;
wire [7:0] packet_byte_3;

assign packet_byte_0 = {6'b000000, packet_reg[22:21]};
assign packet_byte_1 = packet_reg[20:13];
assign packet_byte_2 = {3'b000, packet_reg[12:8]};
assign packet_byte_3 = packet_reg[7:0];

// Pop the first record while idle. At the final byte of a packet, pop the
// following record early so back-to-back packets have no invalid bubble.
assign tx_rd_en = !clear && !tx_empty &&
	              (!active || (byte_index == 2'd3));
assign idle = !active && !data_out_valid;

// Map every encoder state bit to a real asynchronous-clear flip-flop. A
// D-input-only synchronous reset left byte_index unknown in strict mapped
// simulation even while active and data_out_valid appeared reset. The top
// level supplies tester-timed reset_n, released while clk is low.
always @(posedge clk or negedge reset_n) begin
	if (!reset_n) begin
		active        <= 1'b0;
		byte_index    <= 2'd0;
		packet_reg    <= 23'd0;
		data_out      <= 8'd0;
		data_out_valid <= 1'b0;
	end
	else if (clear) begin
		active        <= 1'b0;
		byte_index    <= 2'd0;
		packet_reg    <= 23'd0;
		data_out      <= 8'd0;
		data_out_valid <= 1'b0;
	end
	else begin
		data_out_valid <= 1'b0;

		if (!active) begin
			if (!tx_empty) begin
				packet_reg     <= tx_data;
				active         <= 1'b1;
				byte_index     <= 2'd1;
				data_out       <= {6'b000000, tx_data[22:21]};
				data_out_valid <= 1'b1;
			end
			else
				data_out <= 8'd0;
		end
		else begin
			data_out_valid <= 1'b1;
			case (byte_index)
				2'd0: begin
					data_out   <= packet_byte_0;
					byte_index <= 2'd1;
				end
				2'd1: begin
					data_out   <= packet_byte_1;
					byte_index <= 2'd2;
				end
				2'd2: begin
					data_out   <= packet_byte_2;
					byte_index <= 2'd3;
				end
				default: begin
					data_out <= packet_byte_3;
					if (!tx_empty) begin
						packet_reg <= tx_data;
						byte_index <= 2'd0;
					end
					else begin
						active     <= 1'b0;
						byte_index <= 2'd0;
					end
				end
			endcase
		end
	end
end

endmodule
