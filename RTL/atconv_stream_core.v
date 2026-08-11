`timescale 1ns/10ps

module atconv_stream_core (
	input              clk,
	input              reset_n,
	input              frame_start,

	input              in_valid,
	output             in_ready,
	input      [12:0]  in_data,

	output reg         out_valid,
	input              out_ready,
	output reg [9:0]   out_addr,
	output reg [12:0]  out_data,

	output reg         busy,
	output reg         done,

	// Internal verification-only observation point. These signals are not
	// connected to chip pads in serial_atconv_top.
	output reg         l0_valid,
	output reg [11:0]  l0_addr,
	output reg [12:0]  l0_data
);

localparam ST_IDLE   = 2'd0;
localparam ST_STREAM = 2'd1;
localparam ST_FINISH = 2'd2;

localparam PADDED_SIZE = 7'd68;
localparam LAST_PADDED = 7'd67;

reg [1:0] state;
reg [6:0] proc_row;
reg [6:0] proc_col;

// One local input stage terminates decoder/state control before it reaches
// the high-fanout line-delay clock-enable muxes. The decoder can supply at
// most one accepted pixel per cycle, so this stage preserves throughput.
reg        pixel_step_q;
reg [12:0] pixel_data_q;

// The external tester supplies a complete 68x68 replicate-padded frame.
// A fixed 272-pixel delay line provides the two required vertical taps:
// 136 accepted pixels is y-2 and 272 accepted pixels is y-4. Unlike an
// addressed row array, these taps do not pass through proc_col-dependent
// 68-entry read muxes. Every delay register captures only its immediate
// predecessor, so the physical data path remains one FF-to-FF hop.
reg [12:0] line_delay [0:271];
integer line_delay_index;

// Horizontal delays for padded columns c-1 through c-4.
reg signed [12:0] top_d1, top_d2, top_d3, top_d4;
reg signed [12:0] mid_d1, mid_d2, mid_d3, mid_d4;
reg signed [12:0] bot_d1, bot_d2, bot_d3, bot_d4;

// Pipeline stage 1: an explicit dilation-2 3x3 window. Registering the
// selected line-buffer values breaks the proc_col/address-mux path before
// the convolution arithmetic.
reg               window_valid;
reg [5:0]         window_x;
reg [5:0]         window_y;
reg signed [12:0] window_tl;
reg signed [12:0] window_tm;
reg signed [12:0] window_tr;
reg signed [12:0] window_ml;
reg signed [12:0] window_mc;
reg signed [12:0] window_mr;
reg signed [12:0] window_bl;
reg signed [12:0] window_bm;
reg signed [12:0] window_br;

// Pipeline stage 2: registered convolution partial sums. This splits the
// balanced adder tree before the final bias/add/subtract/ReLU logic.
reg               partial_valid_q;
reg [5:0]         partial_x_q;
reg [5:0]         partial_y_q;
reg signed [19:0] negative_group_a_q;
reg signed [19:0] negative_group_b_q;
reg signed [19:0] bot_mid_weight_q;
reg signed [19:0] positive_center_q;

// Pipeline stage 3: register the completed negative sum and carry the positive
// center across the same boundary. This prevents one path from crossing the
// partial-sum adders, final subtract, sign test, and ReLU mux in one cycle.
reg               conv_sum_valid_q;
reg [5:0]         conv_sum_x_q;
reg [5:0]         conv_sum_y_q;
reg signed [19:0] negative_sum_q;
reg signed [19:0] positive_center_qq;

// Pipeline stage 4: registered ReLU result and matching output coordinate.
reg               relu_valid_q;
reg [5:0]         relu_x_q;
reg [5:0]         relu_y_q;
reg [12:0]        relu_data_q;

// Fused 2x2 max-pooling state. Layer 0 itself is never stored.
reg [12:0] pair_first;
reg [12:0] pool_row [0:31];

// Pipeline stage 5: register each horizontal 2-pixel maximum before the
// vertical compare and ceiling operation. This prevents the path to out_data
// from crossing two cascaded 13-bit compare/mux trees in one clock cycle.
reg        pool_pair_valid_q;
reg        pool_pair_row_odd_q;
reg [4:0]  pool_pair_x_q;
reg [4:0]  pool_pair_y_q;
reg [12:0] pool_pair_data_q;

// Pipeline stage 6: register both operands of the vertical maximum. In
// particular, pool_vertical_top_q terminates the 32-entry pool_row address
// mux before the vertical compare and Q9.4 ceiling logic.
reg        pool_vertical_valid_q;
reg [4:0]  pool_vertical_x_q;
reg [4:0]  pool_vertical_y_q;
reg [12:0] pool_vertical_top_q;
reg [12:0] pool_vertical_bottom_q;

// Pipeline stage 7: register the vertical maximum before the Q9.4 ceiling
// increment. This separates the 13-bit compare/mux from the rounding adder.
reg        pool_max_valid_q;
reg [4:0]  pool_max_x_q;
reg [4:0]  pool_max_y_q;
reg [12:0] pool_max_data_q;

wire can_advance;
wire input_accept;
wire stream_step;
wire window_capture;

wire signed [12:0] current_pixel;
wire signed [12:0] row_d2;
wire signed [12:0] row_d4;

// Explicit 20-bit versions of the signed 13-bit window samples.
// Assigning a signed value to a wider signed wire preserves its sign.
wire signed [19:0] window_tl_20bit;
wire signed [19:0] window_tm_20bit;
wire signed [19:0] window_tr_20bit;
wire signed [19:0] window_ml_20bit;
wire signed [19:0] window_mc_20bit;
wire signed [19:0] window_mr_20bit;
wire signed [19:0] window_bl_20bit;
wire signed [19:0] window_bm_20bit;
wire signed [19:0] window_br_20bit;

wire signed [19:0] top_edge_sum;
wire signed [19:0] top_mid_weight;
wire signed [19:0] mid_edge_sum;
wire signed [19:0] bot_edge_sum;
wire signed [19:0] bot_mid_weight;
wire signed [19:0] negative_group_a;
wire signed [19:0] negative_group_b;
wire signed [19:0] negative_sum;
wire signed [19:0] positive_center;
wire signed [19:0] conv_value;
wire [12:0] relu_value;

wire [4:0] relu_pool_x;
wire [12:0] horizontal_max;
wire [12:0] vertical_max_q;
wire [12:0] rounded_value_q;

assign can_advance = ~out_valid | out_ready;
assign in_ready = (state == ST_STREAM) && can_advance;
assign input_accept = in_valid && in_ready;
assign stream_step = pixel_step_q;
assign window_capture = stream_step &&
	                   (proc_row >= 7'd4) && (proc_col >= 7'd4);

assign current_pixel = $signed(pixel_data_q);
// Before an accepted pixel shifts the line, element 135 is exactly 136
// accepted pixels old and element 271 is exactly 272 accepted pixels old.
assign row_d2 = $signed(line_delay[135]);
assign row_d4 = $signed(line_delay[271]);

assign window_tl_20bit = window_tl;
assign window_tm_20bit = window_tm;
assign window_tr_20bit = window_tr;
assign window_ml_20bit = window_ml;
assign window_mc_20bit = window_mc;
assign window_mr_20bit = window_mr;
assign window_bl_20bit = window_bl;
assign window_bm_20bit = window_bm;
assign window_br_20bit = window_br;

// Balanced fixed-width adder tree for
// [-1 -2 -1; -4 16 -4; -1 -2 -1], bias=-192 in Q18.8.
// Each expression is explicitly 20 bits so synthesis does not build an
// unnecessarily long left-associative add/subtract chain.
assign top_edge_sum   = window_tl_20bit + window_tr_20bit;
assign top_mid_weight = window_tm_20bit <<< 1;
assign mid_edge_sum   = (window_ml_20bit + window_mr_20bit) <<< 2;
assign bot_edge_sum   = window_bl_20bit + window_br_20bit;
assign bot_mid_weight = window_bm_20bit <<< 1;

assign negative_group_a = top_edge_sum + top_mid_weight;
assign negative_group_b = mid_edge_sum + bot_edge_sum;
assign positive_center = window_mc_20bit <<< 4;

// Stage 3 finishes the negative accumulation from registered stage-2 values.
assign negative_sum = (negative_group_a_q + negative_group_b_q) +
	                  (bot_mid_weight_q + 20'sd192);
// Stage 4 uses only registered stage-3 operands.
assign conv_value = positive_center_qq - negative_sum_q;
assign relu_value = (conv_value > 20'sd0) ? conv_value[16:4] : 13'd0;

assign relu_pool_x = relu_x_q[5:1];
assign horizontal_max = (pair_first > relu_data_q) ? pair_first : relu_data_q;
assign vertical_max_q = (pool_vertical_top_q > pool_vertical_bottom_q) ?
	                    pool_vertical_top_q : pool_vertical_bottom_q;
assign rounded_value_q = {
	(pool_max_data_q[12:4] + {8'd0, |pool_max_data_q[3:0]}), 4'b0000
};

// The bulk line-delay storage intentionally has no reset or frame-start mux.
// Four complete padded rows overwrite every element before the first valid
// window, so old contents are unobservable. Keeping this in its own block
// prevents frame_start/reset from becoming a 3,536-FF high-fanout D control.
always @(posedge clk) begin
	if (pixel_step_q) begin
		for (line_delay_index = 271; line_delay_index > 0;
		     line_delay_index = line_delay_index - 1)
			line_delay[line_delay_index] <=
				line_delay[line_delay_index - 1];
		line_delay[0] <= current_pixel;
	end
end

// Every functional register uses this one posedge clock. reset_n is already
// synchronously released by serial_atconv_top; there is no data CDC.
always @(posedge clk) begin
	if (!reset_n) begin
		state        <= ST_IDLE;
		proc_row     <= 7'd0;
		proc_col     <= 7'd0;
		pixel_step_q <= 1'b0;
		pixel_data_q <= 13'd0;
		busy         <= 1'b0;
		done         <= 1'b0;
		out_valid    <= 1'b0;
		out_addr     <= 10'd0;
		out_data     <= 13'd0;
		l0_valid     <= 1'b0;
		l0_addr      <= 12'd0;
		l0_data      <= 13'd0;
		window_valid <= 1'b0;
		window_x     <= 6'd0;
		window_y     <= 6'd0;
		window_tl    <= 13'sd0;
		window_tm    <= 13'sd0;
		window_tr    <= 13'sd0;
		window_ml    <= 13'sd0;
		window_mc    <= 13'sd0;
		window_mr    <= 13'sd0;
		window_bl    <= 13'sd0;
		window_bm    <= 13'sd0;
		window_br    <= 13'sd0;
		partial_valid_q     <= 1'b0;
		partial_x_q         <= 6'd0;
		partial_y_q         <= 6'd0;
		negative_group_a_q  <= 20'sd0;
		negative_group_b_q  <= 20'sd0;
		bot_mid_weight_q    <= 20'sd0;
		positive_center_q   <= 20'sd0;
		conv_sum_valid_q <= 1'b0;
		conv_sum_x_q     <= 6'd0;
		conv_sum_y_q     <= 6'd0;
		negative_sum_q   <= 20'sd0;
		positive_center_qq <= 20'sd0;
		relu_valid_q <= 1'b0;
		relu_x_q     <= 6'd0;
		relu_y_q     <= 6'd0;
		relu_data_q  <= 13'd0;
		top_d1       <= 13'sd0;
		top_d2       <= 13'sd0;
		top_d3       <= 13'sd0;
		top_d4       <= 13'sd0;
		mid_d1       <= 13'sd0;
		mid_d2       <= 13'sd0;
		mid_d3       <= 13'sd0;
		mid_d4       <= 13'sd0;
		bot_d1       <= 13'sd0;
		bot_d2       <= 13'sd0;
		bot_d3       <= 13'sd0;
		bot_d4       <= 13'sd0;
		pair_first   <= 13'd0;
		pool_pair_valid_q   <= 1'b0;
		pool_pair_row_odd_q <= 1'b0;
		pool_pair_x_q       <= 5'd0;
		pool_pair_y_q       <= 5'd0;
		pool_pair_data_q    <= 13'd0;
		pool_vertical_valid_q  <= 1'b0;
		pool_vertical_x_q      <= 5'd0;
		pool_vertical_y_q      <= 5'd0;
		pool_vertical_top_q    <= 13'd0;
		pool_vertical_bottom_q <= 13'd0;
		pool_max_valid_q <= 1'b0;
		pool_max_x_q     <= 5'd0;
		pool_max_y_q     <= 5'd0;
		pool_max_data_q  <= 13'd0;
	end
	else begin
		done     <= 1'b0;
		l0_valid <= 1'b0;

		if (out_valid && out_ready)
			out_valid <= 1'b0;

		if (frame_start) begin
			state        <= ST_STREAM;
			proc_row     <= 7'd0;
			proc_col     <= 7'd0;
			pixel_step_q <= 1'b0;
			busy         <= 1'b1;
			out_valid    <= 1'b0;
			window_valid <= 1'b0;
			partial_valid_q <= 1'b0;
			conv_sum_valid_q <= 1'b0;
			relu_valid_q <= 1'b0;
			pair_first   <= 13'd0;
			pool_pair_valid_q <= 1'b0;
			pool_vertical_valid_q <= 1'b0;
			pool_max_valid_q <= 1'b0;
		end
		else if (can_advance) begin
			// Capture the next accepted input while the previous registered
			// pixel advances through the fixed delay and convolution pipeline.
			pixel_step_q <= input_accept;
			if (input_accept)
				pixel_data_q <= in_data;

			// Pipeline stage 8: Q9.4 ceiling and output register.
			if (pool_max_valid_q) begin
				out_valid <= 1'b1;
				out_addr  <= {pool_max_y_q, pool_max_x_q};
				out_data  <= rounded_value_q;
			end
			pool_max_valid_q <= 1'b0;

			// Pipeline stage 7: vertical compare/mux result register.
			if (pool_vertical_valid_q) begin
				pool_max_valid_q <= 1'b1;
				pool_max_x_q     <= pool_vertical_x_q;
				pool_max_y_q     <= pool_vertical_y_q;
				pool_max_data_q  <= vertical_max_q;
			end
			pool_vertical_valid_q <= 1'b0;

			// Consume one registered horizontal pair. Even Layer 0 rows
			// populate the row buffer. Odd rows register the selected top-row
			// value so the pool_row address mux ends at a pipeline boundary.
			if (pool_pair_valid_q) begin
				if (!pool_pair_row_odd_q)
					pool_row[pool_pair_x_q] <= pool_pair_data_q;
				else begin
					pool_vertical_valid_q  <= 1'b1;
					pool_vertical_x_q      <= pool_pair_x_q;
					pool_vertical_y_q      <= pool_pair_y_q;
					pool_vertical_top_q    <= pool_row[pool_pair_x_q];
					pool_vertical_bottom_q <= pool_pair_data_q;
				end
			end
			pool_pair_valid_q <= 1'b0;

			// Pipeline stage 5: observe Layer 0 and register each horizontal
			// pair maximum. Odd x completes one 2-pixel pair.
			if (relu_valid_q) begin
				l0_valid <= 1'b1;
				l0_addr  <= {relu_y_q, relu_x_q};
				l0_data  <= relu_data_q;

				if (!relu_x_q[0])
					pair_first <= relu_data_q;
				else begin
					pool_pair_valid_q   <= 1'b1;
					pool_pair_row_odd_q <= relu_y_q[0];
					pool_pair_x_q       <= relu_pool_x;
					pool_pair_y_q       <= relu_y_q[5:1];
					pool_pair_data_q    <= horizontal_max;
				end
			end

			// Pipeline stage 4: final subtract, sign test, and ReLU.
			relu_valid_q <= conv_sum_valid_q;
			if (conv_sum_valid_q) begin
				relu_x_q    <= conv_sum_x_q;
				relu_y_q    <= conv_sum_y_q;
				relu_data_q <= relu_value;
			end

			// Pipeline stage 3: finish and register the negative sum.
			conv_sum_valid_q <= partial_valid_q;
			if (partial_valid_q) begin
				conv_sum_x_q       <= partial_x_q;
				conv_sum_y_q       <= partial_y_q;
				negative_sum_q     <= negative_sum;
				positive_center_qq <= positive_center_q;
			end

			// Pipeline stage 2: register the balanced-tree partial sums.
			partial_valid_q <= window_valid;
			if (window_valid) begin
				partial_x_q        <= window_x;
				partial_y_q        <= window_y;
				negative_group_a_q <= negative_group_a;
				negative_group_b_q <= negative_group_b;
				bot_mid_weight_q   <= bot_mid_weight;
				positive_center_q  <= positive_center;
			end

			// Pipeline stage 1: capture only windows whose centers belong to
			// the original 64x64 image. Padded row/column 4 maps to output 0.
			window_valid <= window_capture;
			if (window_capture) begin
				window_x  <= proc_col[5:0] - 6'd4;
				window_y  <= proc_row[5:0] - 6'd4;
				window_tl <= top_d4;
				window_tm <= top_d2;
				window_tr <= row_d4;
				window_ml <= mid_d4;
				window_mc <= mid_d2;
				window_mr <= row_d2;
				window_bl <= bot_d4;
				window_bm <= bot_d2;
				window_br <= current_pixel;
			end

			if (stream_step) begin
				// Start each padded row with a replicated horizontal history.
				// By column 4, d4/d2/current are exactly columns c-4/c-2/c.
				if (proc_col == 7'd0) begin
					top_d1 <= row_d4;
					top_d2 <= row_d4;
					top_d3 <= row_d4;
					top_d4 <= row_d4;
					mid_d1 <= row_d2;
					mid_d2 <= row_d2;
					mid_d3 <= row_d2;
					mid_d4 <= row_d2;
					bot_d1 <= current_pixel;
					bot_d2 <= current_pixel;
					bot_d3 <= current_pixel;
					bot_d4 <= current_pixel;
				end
				else begin
					top_d4 <= top_d3;
					top_d3 <= top_d2;
					top_d2 <= top_d1;
					top_d1 <= row_d4;
					mid_d4 <= mid_d3;
					mid_d3 <= mid_d2;
					mid_d2 <= mid_d1;
					mid_d1 <= row_d2;
					bot_d4 <= bot_d3;
					bot_d3 <= bot_d2;
					bot_d2 <= bot_d1;
					bot_d1 <= current_pixel;
				end

				if (proc_col == LAST_PADDED) begin
					proc_col <= 7'd0;

					if (proc_row == LAST_PADDED) begin
						state <= ST_FINISH;
					end
					else
						proc_row <= proc_row + 7'd1;
				end
				else
					proc_col <= proc_col + 7'd1;
			end

			// Wait until all explicit pipeline stages and any held output have
			// drained before reporting frame completion.
			if ((state == ST_FINISH) && !window_valid &&
			    !partial_valid_q && !conv_sum_valid_q && !relu_valid_q &&
			    !pool_pair_valid_q &&
			    !pool_vertical_valid_q && !pool_max_valid_q &&
			    (!out_valid || out_ready)) begin
				state <= ST_IDLE;
				busy  <= 1'b0;
				done  <= 1'b1;
			end
		end
	end
end

endmodule
