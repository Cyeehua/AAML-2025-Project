// Copyright 2021 The CFU-Playground Authors
// Fixed version - Added delay after TPU completion

`include "hw/global_buffer_bram.v"
`include "hw/TPU.v"

module Cfu (
  input               cmd_valid,
  output              cmd_ready,
  input      [9:0]    cmd_payload_function_id,
  input      [31:0]   cmd_payload_inputs_0,
  input      [31:0]   cmd_payload_inputs_1,
  output reg          rsp_valid,
  input               rsp_ready,
  output     [31:0]   rsp_payload_outputs_0,
  input               reset,
  input               clk
);

// =====================================================
// ===  TPU Interface Wires  ===========================
// =====================================================
wire        A_wr_en;
wire [15:0] A_index;
wire [31:0] A_data_in;
wire [31:0] A_data_out;

wire        B_wr_en;
wire [15:0] B_index;
wire [31:0] B_data_in;
wire [31:0] B_data_out;

wire        C_wr_en;
wire [15:0] C_index;
wire [127:0] C_data_in;
wire [127:0] C_data_out;

// TPU control signals
reg        tpu_in_valid;
reg [7:0]  M_reg, N_reg, K_reg;
wire       tpu_busy;

wire        TPU_A_wr_en;
wire [15:0] TPU_A_index;
wire [31:0] TPU_A_data_in;
wire [31:0] TPU_A_data_out;

wire        TPU_B_wr_en;
wire [15:0] TPU_B_index;
wire [31:0] TPU_B_data_in;
wire [31:0] TPU_B_data_out;

wire        TPU_C_wr_en;
wire [15:0] TPU_C_index;
wire [127:0] TPU_C_data_in;

wire rst_n = ~reset;

// =====================================================
// ===  Function ID definitions  =======================
// =====================================================
localparam [6:0] OP_TPU_WRITE_A   = 7'h00;
localparam [6:0] OP_TPU_WRITE_B   = 7'h01;
localparam [6:0] OP_TPU_WRITE_KMN = 7'h02;
localparam [6:0] OP_TPU_WRITE_M   = 7'h03;
localparam [6:0] OP_TPU_WRITE_N   = 7'h04;
localparam [6:0] OP_TPU_START     = 7'h05;
localparam [6:0] OP_TPU_READ_C    = 7'h06;
localparam [6:0] OP_TPU_Check_A   = 7'h07;
localparam [6:0] OP_TPU_Check_B   = 7'h08;

// =====================================================
// ===  Register declarations  =========================
// =====================================================
reg [9:0]  funct;
reg [31:0] rs1_data, rs2_data;
reg [31:0] rsp_data_r;

// ★★★ TPU 完成後的延遲計數器 ★★★
reg [2:0] tpu_done_delay;

assign cmd_ready            = (current_state == S0_IDLE);
assign rsp_payload_outputs_0 = rsp_data_r;

// =====================================================
// ===  FSM State definitions  =========================
// =====================================================
localparam S0_IDLE      = 3'd0;
localparam S1_READY     = 3'd1;
localparam S2_READ      = 3'd2;
localparam S3_TPU_CAL   = 3'd3;
localparam S4_WRITE_C   = 3'd4;
localparam S5_CHECK_A   = 3'd5;
localparam S6_CHECK_B   = 3'd6;

reg [2:0] current_state, next_state;

// =====================================================
// ===  FSM Next State Logic  ==========================
// =====================================================
always @(*) begin
  next_state = current_state;
  case (current_state)
    S0_IDLE: begin
      if (cmd_valid && cmd_ready)
        next_state = S1_READY;
    end
    
    S1_READY: begin
      case (funct[9:3])
        OP_TPU_WRITE_A, OP_TPU_WRITE_B, OP_TPU_WRITE_KMN:
          next_state = S0_IDLE;
        OP_TPU_START:
          next_state = S3_TPU_CAL;
        OP_TPU_READ_C:
          next_state = S4_WRITE_C;
        OP_TPU_Check_A:
          next_state = S5_CHECK_A;
        OP_TPU_Check_B:
          next_state = S6_CHECK_B;
        default:
          next_state = S0_IDLE;
      endcase
    end
    
    S3_TPU_CAL: begin
      // ★★★ 關鍵修正：TPU 完成後多等幾個 cycle ★★★
      // tpu_busy 變 0 後，還要等 tpu_done_delay 達到 3 才返回
      if (!tpu_busy && tpu_done_delay >= 3 && rsp_ready)
        next_state = S0_IDLE;
    end

    S4_WRITE_C: begin
      if (rsp_ready)
        next_state = S0_IDLE;
    end
    
    S5_CHECK_A: begin
      if (rsp_ready)
        next_state = S0_IDLE;
    end
    
    S6_CHECK_B: begin
      if (rsp_ready)
        next_state = S0_IDLE;
    end

    default: next_state = S0_IDLE;
  endcase
end

// =====================================================
// ===  State Register  ================================
// =====================================================
always @(posedge clk or posedge reset) begin
  if (reset)
    current_state <= S0_IDLE;
  else
    current_state <= next_state;
end

// =====================================================
// ===  TPU Done Delay Counter  ========================
// =====================================================
// ★★★ 當 tpu_busy 變 0 後開始計數 ★★★
always @(posedge clk) begin
  if (reset) begin
    tpu_done_delay <= 3'd0;
  end else begin
    if (current_state != S3_TPU_CAL) begin
      tpu_done_delay <= 3'd0;
    end else if (!tpu_busy && tpu_done_delay < 3'd7) begin
      tpu_done_delay <= tpu_done_delay + 3'd1;
    end
  end
end

// =====================================================
// ===  Input Register (S0_IDLE)  ======================
// =====================================================
always @(posedge clk) begin
  if (reset) begin
    rs1_data <= 32'b0;
    rs2_data <= 32'b0;
    funct <= 10'b0;
  end else begin
    if (cmd_valid && cmd_ready && current_state == S0_IDLE) begin
      rs1_data <= cmd_payload_inputs_0;
      rs2_data <= cmd_payload_inputs_1;
      funct <= cmd_payload_function_id;
    end
  end
end

// =====================================================
// ===  K, M, N Registers  =============================
// =====================================================
always @(posedge clk) begin
  if (reset) begin
    K_reg <= 8'b0;
    M_reg <= 8'b0;
    N_reg <= 8'b0;
  end else begin
    if (current_state == S1_READY && funct[9:3] == OP_TPU_WRITE_KMN) begin
      K_reg <= rs1_data[7:0];
      M_reg <= rs1_data[15:8];
      N_reg <= rs1_data[23:16];
    end
  end
end

// =====================================================
// ===  TPU Control Signal  ============================
// =====================================================
always @(posedge clk) begin
  if (reset) begin
    tpu_in_valid <= 1'b0;
  end else begin
    if (current_state == S1_READY && funct[9:3] == OP_TPU_START) begin
      tpu_in_valid <= 1'b1;
    end else begin
      tpu_in_valid <= 1'b0;
    end
  end
end

// =====================================================
// ===  Buffer Control Logic  ==========================
// =====================================================
wire tpu_controls_buffers = tpu_busy || (current_state == S3_TPU_CAL);

assign A_wr_en = (current_state == S1_READY) && (funct[9:3] == OP_TPU_WRITE_A);
assign B_wr_en = (current_state == S1_READY) && (funct[9:3] == OP_TPU_WRITE_B);

// ★★★ C_wr_en 需要用 tpu_busy 來 gate ★★★
assign C_wr_en = tpu_busy && TPU_C_wr_en;
assign C_data_in = TPU_C_data_in;

// =====================================================
// ===  Buffer Address Parameters  =====================
// =====================================================
localparam A_ADDR_BITS = 14;
localparam B_ADDR_BITS = 14;
localparam C_ADDR_BITS = 14;

// =====================================================
// ===  Buffer A Index Mux  ============================
// =====================================================
wire [15:0] A_index_mux;
assign A_index_mux = tpu_controls_buffers ? TPU_A_index : 
                     (current_state == S5_CHECK_A) ? rs1_data[15:0] :
                     rs2_data[15:0];

global_buffer_bram #(
  .ADDR_BITS(A_ADDR_BITS),
  .DATA_BITS(32)
) gbuff_A (
  .clk     (clk),
  .rst_n   (rst_n),
  .ram_en  (1'b1),
  .wr_en   (A_wr_en),
  .index   (A_index_mux[A_ADDR_BITS-1:0]),
  .data_in (rs1_data),
  .data_out(A_data_out)
);

// =====================================================
// ===  Buffer B Index Mux  ============================
// =====================================================
wire [15:0] B_index_mux;
assign B_index_mux = tpu_controls_buffers ? TPU_B_index : 
                     (current_state == S6_CHECK_B) ? rs1_data[15:0] :
                     rs2_data[15:0];

global_buffer_bram #(
  .ADDR_BITS(B_ADDR_BITS),
  .DATA_BITS(32)
) gbuff_B (
  .clk     (clk),
  .rst_n   (rst_n),
  .ram_en  (1'b1),
  .wr_en   (B_wr_en),
  .index   (B_index_mux[B_ADDR_BITS-1:0]),
  .data_in (rs1_data),
  .data_out(B_data_out)
);

// =====================================================
// ===  Buffer C Index Mux  ============================
// =====================================================
wire [15:0] C_index_mux;
assign C_index_mux = tpu_busy ? TPU_C_index : rs1_data[15:0];
assign C_index = C_index_mux;

global_buffer_bram #(
  .ADDR_BITS(C_ADDR_BITS),
  .DATA_BITS(128)
) gbuff_C (
  .clk     (clk),
  .rst_n   (rst_n),
  .ram_en  (1'b1),
  .wr_en   (C_wr_en),
  .index   (C_index[C_ADDR_BITS-1:0]),
  .data_in (C_data_in),
  .data_out(C_data_out)
);

// =====================================================
// ===  TPU Instance  ==================================
// =====================================================
TPU tpu_inst (
  .clk    (clk),
  .rst_n  (rst_n),

  .in_valid(tpu_in_valid),
  .K      (K_reg),
  .M      (M_reg),
  .N      (N_reg),
  .busy   (tpu_busy),

  .A_wr_en   (TPU_A_wr_en),
  .A_index   (TPU_A_index),
  .A_data_in (TPU_A_data_in),
  .A_data_out(A_data_out),

  .B_wr_en   (TPU_B_wr_en),
  .B_index   (TPU_B_index),
  .B_data_in (TPU_B_data_in),
  .B_data_out(B_data_out),

  .C_wr_en   (TPU_C_wr_en),
  .C_index   (TPU_C_index),
  .C_data_in (TPU_C_data_in),
  .C_data_out(C_data_out)
);

// =====================================================
// ===  Response Valid Logic  ==========================
// =====================================================
always @(posedge clk) begin
  if (reset) begin
    rsp_valid <= 1'b0;
  end else begin
    case (current_state)
      S0_IDLE: begin
        rsp_valid <= 1'b0;
      end
      
      S1_READY: begin
        case (funct[9:3])
          OP_TPU_WRITE_A, OP_TPU_WRITE_B, OP_TPU_WRITE_KMN:
            rsp_valid <= 1'b1;
          default:
            rsp_valid <= 1'b0;
        endcase
      end
      
      S3_TPU_CAL: begin
        // ★★★ 等延遲計數器達到 3 才回應 ★★★
        if (!tpu_busy && tpu_done_delay >= 3)
          rsp_valid <= 1'b1;
        else
          rsp_valid <= 1'b0;
      end
      
      S4_WRITE_C: begin
        rsp_valid <= 1'b1;
      end
      
      S5_CHECK_A: begin
        rsp_valid <= 1'b1;
      end
      
      S6_CHECK_B: begin
        rsp_valid <= 1'b1;
      end
      
      default: begin
        rsp_valid <= 1'b0;
      end
    endcase
  end
end

// =====================================================
// ===  Response Data Logic  ===========================
// =====================================================
wire [31:0] C_lane_data;
assign C_lane_data = (rs2_data[1:0] == 2'd0) ? C_data_out[31:0]   :
                     (rs2_data[1:0] == 2'd1) ? C_data_out[63:32]  :
                     (rs2_data[1:0] == 2'd2) ? C_data_out[95:64]  :
                                               C_data_out[127:96];

always @(posedge clk) begin
  if (reset) begin
    rsp_data_r <= 32'd0;
  end else begin
    case (current_state)
      S1_READY: begin
        rsp_data_r <= 32'd0;
      end
      
      S3_TPU_CAL: begin
        rsp_data_r <= 32'd0;
      end
      
      S4_WRITE_C: begin
        rsp_data_r <= C_lane_data;
      end
      
      S5_CHECK_A: begin
        rsp_data_r <= A_data_out;
      end
      
      S6_CHECK_B: begin
        rsp_data_r <= B_data_out;
      end
      
      default: begin
        rsp_data_r <= rsp_data_r;
      end
    endcase
  end
end

endmodule