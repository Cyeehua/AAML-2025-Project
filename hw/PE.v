module PE (
    input         clk,
    input         rst_n,
    input  signed [7:0]  LEFT_in,
    input  signed [7:0]  TOP_in,
    output reg signed [7:0] RIGHT_out,
    output reg signed [7:0] BOTTOM_out,
    output reg signed [31:0] result,
    input         flush_flag,
    input  [2:0]  current_state,
    input  [2:0]  next_state
);

    reg signed [31:0] partial_sum;

    // -----------------------------------------------------
    //  Parameter definitions
    // -----------------------------------------------------
    parameter S0_IDLE     = 3'b000;
    parameter S1_COMPUTE  = 3'b001;
    parameter S2_WRITE_C  = 3'b010;

    // -----------------------------------------------------
    //  Pass-through (data forwarding)
    // -----------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            RIGHT_out  <= 8'd0;
            BOTTOM_out <= 8'd0;
        end else begin
            RIGHT_out  <= LEFT_in;
            BOTTOM_out <= TOP_in;
        end
    end

    // -----------------------------------------------------
    //  Partial Sum Computation
    // -----------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            partial_sum <= 32'd0;
        end else begin
            case (current_state)
                S0_IDLE: begin
                    // 清空累加器
                    partial_sum <= 32'd0;
                end

                S1_COMPUTE: begin
                    // 注意：8x8=16 bits，不會 overflow，但若你要累積多輪，可擴大位寬
                    partial_sum <= partial_sum + (LEFT_in * TOP_in);
                end

                S2_WRITE_C: begin
                    // 可選擇是否清零或保持
                    if(flush_flag)begin
                        partial_sum <= 0;
                    end else begin
                        partial_sum <= partial_sum;
                    end
                end

                default: partial_sum <= partial_sum;
            endcase
        end
    end
    // -----------------------------------------------------
    //  Output the result
    // -----------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            result <= 32'd0;
        end else if(next_state == S0_IDLE)begin
            result <= 0;
        end else if(next_state == S2_WRITE_C )begin
            
            result <= partial_sum;
        end
    end
endmodule
