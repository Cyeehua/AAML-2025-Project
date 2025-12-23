`include "PE.v"

module TPU(
    clk,
    rst_n,

    in_valid,
    K,
    M,
    N,
    busy,

    A_wr_en,
    A_index,
    A_data_in,
    A_data_out,

    B_wr_en,
    B_index,
    B_data_in,
    B_data_out,

    C_wr_en,
    C_index,
    C_data_in,
    C_data_out
);


input clk;
input rst_n;
input            in_valid;
input [7:0]      K;
input [7:0]      M;
input [7:0]      N;
output  reg      busy;

output           A_wr_en;
output [15:0]    A_index;
output [31:0]    A_data_in;
input  [31:0]    A_data_out;

output           B_wr_en;
output [15:0]    B_index;
output [31:0]    B_data_in;
input  [31:0]    B_data_out;

output           C_wr_en;
output [15:0]    C_index; 
output [127:0]   C_data_in;
input  [127:0]   C_data_out;
// reg [31:0] c_data_col1 [3:0];
// reg [31:0] c_data_col2 [3:0];
// reg [31:0] c_data_col3 [3:0];
// reg [31:0] c_data_col4 [3:0]; 

wire [31:0] c_data_col1 [3:0];
wire [31:0] c_data_col2 [3:0];
wire [31:0] c_data_col3 [3:0];
wire [31:0] c_data_col4 [3:0]; 
//* Implement your design here
reg [7:0]       K_reg;
reg [7:0]       M_reg;
reg [7:0]       N_reg;

reg [2:0] current_state, next_state;
parameter S0_IDLE    = 3'b000;
parameter S1_COMPUTE  = 3'b001;
parameter S2_WRITE_C  = 3'b010;

wire flush_flag;
assign flush_flag = (out_cnt==4);
wire [7:0] M_block_no,N_block_no;
assign M_block_no = ( M_reg%4 == 0 )? M_reg/4 : (M_reg/4 + 1); //4x4 PE array
assign N_block_no = ( N_reg%4 == 0 )? N_reg/4 : (N_reg/4 + 1); //4x4 PE array

reg [15:0] A_cnt,B_cnt,Block_cnt;

reg [15:0] cnt,cal_cnt,out_cnt;
// //A_cnt
// always@(posedge clk or negedge rst_n) begin
//     if(!rst_n)begin
//         A_cnt <= 0;
//     end
//     else begin
//         if(current_state == S0_IDLE) begin
//             A_cnt <= 0;
//         end else if(current_state == S1_COMPUTE )begin
//             if(A_cnt </* (M_block_no ) */ K_reg)begin
//                 A_cnt <= A_cnt + 1;
//             end 
            
//         end else if(current_state == S2_WRITE_C )begin
//             // 除 0 以外，Block_cnt 到 N_block_no 倍數時，A_cnt 不變
//             if((Block_cnt == 0 || (Block_cnt % N_block_no) != 0 ) && out_cnt==4)begin 
//                 // 下一輪要減 K 還原
//                 A_cnt <= A_cnt - K_reg;
//             end else begin
//                 // 做完一列換下一列，index直接更新
//                 A_cnt <= A_cnt;
//             end
//         end
//     end
// end
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        A_cnt <= 0;
    end
    else begin
        if(current_state == S0_IDLE) begin
            A_cnt <= 0;
        end else if(current_state == S1_COMPUTE )begin
            if(A_cnt < (M_block_no +2) * K_reg)begin
                A_cnt <= A_cnt + 1;
            end 
            
        end else if(current_state == S2_WRITE_C)begin
            /*if(out_cnt == 4 && M_reg > 4)begin
                A_cnt <= A_cnt - 7;
            end else begin
                A_cnt <= A_cnt;
            end*/
            if(( ((Block_cnt +1  )% M_block_no )!= 0 ) && out_cnt==4)begin
                // 下一輪要減 K 還原
                // if(row_cnt == M_reg - M_reg%4)begin
                //     //if(row_cnt)
                //     A_cnt <= A_cnt - 7 ;
                // end else begin
                //     A_cnt <= A_cnt -7;
                // end
                A_cnt <= A_cnt - 7 ;
            end else if(((Block_cnt+1 )% M_block_no )== 0 && out_cnt==4)begin
                A_cnt <= 0;
            end else begin
                // 做完一列換下一列，index直接更新
                A_cnt <= A_cnt;
            end
        end
    end
end
//B_cnt
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        B_cnt <= 0;
    end
    else begin
        if(current_state == S0_IDLE) begin
            B_cnt <= 0;
        end else if(current_state == S1_COMPUTE )begin
            if(B_cnt < (N_block_no +2) * K_reg)begin
                //if(Block_cnt)
                B_cnt <= B_cnt + 1;
            end 
            
        end else if(current_state == S2_WRITE_C )begin
            // 除 0 以外，Block_cnt 到 N_block_no 倍數時，B_cnt 不變
            if(( ((Block_cnt +1 )% M_block_no )!= 0 ) && out_cnt==4)begin
                // 下一輪要減 K 還原
                // if(row_cnt >= (M_reg * (N_block_no-1) + 4))begin
                //     B_cnt <= B_cnt - K_reg - 7;
                // end else begin
                //     B_cnt <= B_cnt - K_reg - 7;
                // end
                B_cnt <= B_cnt - K_reg - 7;
            end else if(((Block_cnt+1 )% M_block_no )== 0 && out_cnt==4)begin
                B_cnt <= B_cnt -7;
            end else begin
                // 做完一列換下一列，index直接更新
                B_cnt <= B_cnt;
            end
        end
    end
end
//B_cnt
// always@(posedge clk or negedge rst_n) begin
//     if(!rst_n)begin
//         B_cnt <= 0;
//     end
//     else begin
//         if(current_state == S0_IDLE) begin
//             B_cnt <= 0;
//         end else if(B_cnt < (N_block_no ) * K_reg)begin
//             B_cnt <= B_cnt + 1;
//         end
//     end
// end

//cal_cnt
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        cal_cnt <= 0;
    end
    else begin
        if(current_state == S0_IDLE) begin
            cal_cnt <= 0;
        end else if(current_state == S1_COMPUTE && cal_cnt < K_reg+6)begin
            cal_cnt <= cal_cnt + 1;
        end else if(current_state == S2_WRITE_C) begin
            cal_cnt <= 0;
        end
    end
end

// -----------------------------------------------------------------
//  FFFFFFFF  SSSSSSS   MMM     MMMM 
//  FF        SS        MMMMM  MMMMM 
//  FFFFFF    SSSSSSS   MM  MMMM  MM 
//  FF             SS   MM   MM   MM 
//  FF        SSSSSSS   MM        MM 
// -----------------------------------------------------------------
//current state
always@(posedge clk or negedge rst_n)
begin
    if(!rst_n) begin
		current_state <= S0_IDLE;
	end else begin
		current_state <= next_state;
	end
end
//next_state
always@(*)
begin
    next_state = current_state;
    case(current_state)
        S0_IDLE: begin
            if(in_valid) begin
                next_state = S1_COMPUTE;
            end
            else begin
                next_state = S0_IDLE;
            end
        end
        S1_COMPUTE: begin
            if(cal_cnt == K_reg+6)begin
                next_state = S2_WRITE_C;
            end else begin
                next_state = S1_COMPUTE;
            end
        end
        S2_WRITE_C: begin
            if(out_cnt == 4 )begin
                if( Block_cnt+1 < (M_block_no ) * (N_block_no))begin
                    next_state = S1_COMPUTE;
                end else if( Block_cnt == (M_block_no ) * (N_block_no))begin
                    next_state = S0_IDLE;
                end
            end else begin
                next_state = S2_WRITE_C;
            end
        end
        default: begin
            next_state = S0_IDLE;
        end
    endcase
end

// ---------------------------------------------------------
//  IIIIIIII   NN    NN   PPPPPPP    UU    UU  TTTTTTTTTT 
//     II      NNN   NN   PP    PP   UU    UU      TT      
//     II      NNNN  NN   PP    PP   UU    UU      TT      
//     II      NN NN NN   PPPPPPP    UU    UU      TT      
//     II      NN  NNNN   PP         UU    UU      TT      
//  IIIIIIII   NN   NNN   PP         UUUUUUUU      TT      
// ---------------------------------------------------------

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        M_reg <= 8'd0;
        N_reg <= 8'd0;
        K_reg <= 8'd0;
    end else if (in_valid) begin
        M_reg <= M;
        N_reg <= N;
        K_reg <= K;
    end
end
// Row 0
wire [7:0] PE00_BOTTOM_out, PE00_RIGHT_out;
wire [7:0] PE01_BOTTOM_out, PE01_RIGHT_out;
wire [7:0] PE02_BOTTOM_out, PE02_RIGHT_out;
wire [7:0] PE03_BOTTOM_out, PE03_RIGHT_out;

// Row 1
wire [7:0] PE10_BOTTOM_out, PE10_RIGHT_out;
wire [7:0] PE11_BOTTOM_out, PE11_RIGHT_out;
wire [7:0] PE12_BOTTOM_out, PE12_RIGHT_out;
wire [7:0] PE13_BOTTOM_out, PE13_RIGHT_out;

// Row 2
wire [7:0] PE20_BOTTOM_out, PE20_RIGHT_out;
wire [7:0] PE21_BOTTOM_out, PE21_RIGHT_out;
wire [7:0] PE22_BOTTOM_out, PE22_RIGHT_out;
wire [7:0] PE23_BOTTOM_out, PE23_RIGHT_out;

// Row 3
wire [7:0] PE30_BOTTOM_out, PE30_RIGHT_out;
wire [7:0] PE31_BOTTOM_out, PE31_RIGHT_out;
wire [7:0] PE32_BOTTOM_out, PE32_RIGHT_out;
wire [7:0] PE33_BOTTOM_out, PE33_RIGHT_out;


reg [7:0] ROL0_input;
reg [7:0] ROL1_input, ROL1_input_d;
reg [7:0] ROL2_input, ROL2_input_d, ROL2_input_dd;
reg [7:0] ROL3_input, ROL3_input_d, ROL3_input_dd, ROL3_input_ddd;

reg [7:0] COL0_input;
reg [7:0] COL1_input, COL1_input_d;
reg [7:0] COL2_input, COL2_input_d, COL2_input_dd;
reg [7:0] COL3_input, COL3_input_d, COL3_input_dd, COL3_input_ddd;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        // -----------------------------
        // Reset all row inputs
        // -----------------------------
        ROL0_input       <= 8'd0;
        ROL1_input       <= 8'd0;  ROL1_input_d       <= 8'd0;
        ROL2_input       <= 8'd0;  ROL2_input_d       <= 8'd0;  ROL2_input_dd       <= 8'd0;
        ROL3_input       <= 8'd0;  ROL3_input_d       <= 8'd0;  ROL3_input_dd       <= 8'd0;  ROL3_input_ddd <= 8'd0;

        // -----------------------------
        // Reset all column inputs
        // -----------------------------
        COL0_input       <= 8'd0;
        COL1_input       <= 8'd0;  COL1_input_d       <= 8'd0;
        COL2_input       <= 8'd0;  COL2_input_d       <= 8'd0;  COL2_input_dd       <= 8'd0;
        COL3_input       <= 8'd0;  COL3_input_d       <= 8'd0;  COL3_input_dd       <= 8'd0;  COL3_input_ddd <= 8'd0;

    end else begin
        // =======================================================
        // 在 COMPUTE 階段更新資料
        // =======================================================
        if (current_state == S1_COMPUTE && cal_cnt < K_reg + 6) begin
            // 直接輸入新資料（matrix A rows, matrix B cols）
            if(cal_cnt < K_reg)begin
                ROL0_input <= A_data_out[31:24];
                ROL1_input <= A_data_out[23:16];
                ROL2_input <= A_data_out[15:8];
                ROL3_input <= A_data_out[7:0];

                COL0_input <= B_data_out[31:24];
                COL1_input <= B_data_out[23:16];
                COL2_input <= B_data_out[15:8];
                COL3_input <= B_data_out[7:0];
            end else begin
                    // 超過 K_reg 輪後補 0
                    ROL0_input <= 8'd0;
                    COL0_input <= 8'd0;
                    ROL1_input <= 8'd0;
                    COL1_input <= 8'd0;
                    ROL2_input <= 8'd0;
                    COL2_input <= 8'd0;
                    ROL3_input <= 8'd0;
                    COL3_input <= 8'd0;
            end
        end

        // =======================================================
        // 資料延遲線（每個 row/column 有不同拍數）
        // =======================================================

        // Row delay
        ROL1_input_d   <= ROL1_input;
        ROL2_input_d   <= ROL2_input;
        ROL2_input_dd  <= ROL2_input_d;
        ROL3_input_d   <= ROL3_input;
        ROL3_input_dd  <= ROL3_input_d;
        ROL3_input_ddd <= ROL3_input_dd;

        // Column delay
        COL1_input_d   <= COL1_input;
        COL2_input_d   <= COL2_input;
        COL2_input_dd  <= COL2_input_d;
        COL3_input_d   <= COL3_input;
        COL3_input_dd  <= COL3_input_d;
        COL3_input_ddd <= COL3_input_dd;
    end
end

//PEs array
// PE00 row 
PE PE00 (.clk(clk), .rst_n(rst_n), .LEFT_in(ROL0_input    ),  .TOP_in(COL0_input     ),  .RIGHT_out(PE00_RIGHT_out), .BOTTOM_out(PE00_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col1[0]),.flush_flag(flush_flag));
PE PE01 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE00_RIGHT_out),  .TOP_in(COL1_input_d   ),  .RIGHT_out(PE01_RIGHT_out), .BOTTOM_out(PE01_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col2[0]),.flush_flag(flush_flag));
PE PE02 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE01_RIGHT_out),  .TOP_in(COL2_input_dd  ),  .RIGHT_out(PE02_RIGHT_out), .BOTTOM_out(PE02_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col3[0]),.flush_flag(flush_flag));
PE PE03 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE02_RIGHT_out),  .TOP_in(COL3_input_ddd ),  .RIGHT_out(PE03_RIGHT_out), .BOTTOM_out(PE03_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col4[0]),.flush_flag(flush_flag));

// PE10 row
PE PE10 (.clk(clk), .rst_n(rst_n), .LEFT_in(ROL1_input_d  ),  .TOP_in(PE00_BOTTOM_out),  .RIGHT_out(PE10_RIGHT_out), .BOTTOM_out(PE10_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col1[1]),.flush_flag(flush_flag));
PE PE11 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE10_RIGHT_out),  .TOP_in(PE01_BOTTOM_out),  .RIGHT_out(PE11_RIGHT_out), .BOTTOM_out(PE11_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col2[1]),.flush_flag(flush_flag));
PE PE12 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE11_RIGHT_out),  .TOP_in(PE02_BOTTOM_out),  .RIGHT_out(PE12_RIGHT_out), .BOTTOM_out(PE12_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col3[1]),.flush_flag(flush_flag));
PE PE13 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE12_RIGHT_out),  .TOP_in(PE03_BOTTOM_out),  .RIGHT_out(PE13_RIGHT_out), .BOTTOM_out(PE13_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col4[1]),.flush_flag(flush_flag));

// PE20 row
PE PE20 (.clk(clk), .rst_n(rst_n), .LEFT_in(ROL2_input_dd ),  .TOP_in(PE10_BOTTOM_out),  .RIGHT_out(PE20_RIGHT_out), .BOTTOM_out(PE20_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col1[2]),.flush_flag(flush_flag));
PE PE21 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE20_RIGHT_out),  .TOP_in(PE11_BOTTOM_out),  .RIGHT_out(PE21_RIGHT_out), .BOTTOM_out(PE21_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col2[2]),.flush_flag(flush_flag));
PE PE22 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE21_RIGHT_out),  .TOP_in(PE12_BOTTOM_out),  .RIGHT_out(PE22_RIGHT_out), .BOTTOM_out(PE22_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col3[2]),.flush_flag(flush_flag));
PE PE23 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE22_RIGHT_out),  .TOP_in(PE13_BOTTOM_out),  .RIGHT_out(PE23_RIGHT_out), .BOTTOM_out(PE23_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col4[2]),.flush_flag(flush_flag));

// PE30 row
PE PE30 (.clk(clk), .rst_n(rst_n), .LEFT_in(ROL3_input_ddd),  .TOP_in(PE20_BOTTOM_out),  .RIGHT_out(PE30_RIGHT_out), .BOTTOM_out(PE30_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col1[3]),.flush_flag(flush_flag));
PE PE31 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE30_RIGHT_out),  .TOP_in(PE21_BOTTOM_out),  .RIGHT_out(PE31_RIGHT_out), .BOTTOM_out(PE31_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col2[3]),.flush_flag(flush_flag));
PE PE32 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE31_RIGHT_out),  .TOP_in(PE22_BOTTOM_out),  .RIGHT_out(PE32_RIGHT_out), .BOTTOM_out(PE32_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col3[3]),.flush_flag(flush_flag));
PE PE33 (.clk(clk), .rst_n(rst_n), .LEFT_in(PE32_RIGHT_out),  .TOP_in(PE23_BOTTOM_out),  .RIGHT_out(PE33_RIGHT_out), .BOTTOM_out(PE33_BOTTOM_out), 
            .current_state(current_state), .next_state(next_state),.result(c_data_col4[3]),.flush_flag(flush_flag));


// ---------------------------------------------------------------------
//  OOOOOOOO   UU    UU  TTTTTTTTTT  PPPPPPP    UU    UU  TTTTTTTTTT 
//  OO    OO   UU    UU      TT      PP    PP   UU    UU      TT      
//  OO    OO   UU    UU      TT      PP    PP   UU    UU      TT      
//  OO    OO   UU    UU      TT      PPPPPPP    UU    UU      TT       
//  OO    OO   UU    UU      TT      PP         UU    UU      TT     
//  OOOOOOOO   UUUUUUUU      TT      PP         UUUUUUUU      TT      
// ---------------------------------------------------------------------

// A_wr_en;
// Buffer A is only "read" in this design
assign A_wr_en = 0;
// A_index;
assign A_index = A_cnt;
// A_data_in;
assign A_data_in = 0;

//B_wr_en;
// Buffer B is only "read" in this design
assign B_wr_en = 0;
//B_index;
assign B_index = B_cnt;
//B_data_in;
assign B_data_in = 0;

//out_cnt
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        out_cnt <= 0;
    end
    else begin
        if(current_state == S0_IDLE || current_state == S1_COMPUTE) begin
            out_cnt <= 0;
        end else if(current_state == S2_WRITE_C && out_cnt < 4)begin
            // if((out_cnt + Block_cnt*4) % M_reg == 0)begin
            //     out_cnt <= out_cnt;
            // end else begin
            //     out_cnt <= out_cnt + 1;
            // end
            out_cnt <= out_cnt + 1;
        end
    end
end
// C_wr_en;
// Buffer C is only "Write" in this design
assign C_wr_en = (out_cnt == 4 )? 0 : 1;
//Block_cnt
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        Block_cnt <= 0;
    end
    else begin
        if(current_state == S0_IDLE) begin
            Block_cnt <= 0;
        end else if(current_state == S2_WRITE_C && Block_cnt < (M_block_no ) * (N_block_no) )begin
            //Block_cnt <= Block_cnt + 1;
            if(out_cnt == 4)begin
                Block_cnt <= Block_cnt + 1;
            end
        end
    end
end
reg [15:0] row_cnt;

//row_cnt
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        row_cnt <= 0;
    end
    else begin
        if(current_state == S0_IDLE) begin
            row_cnt <= 0;
        end else if(current_state == S2_WRITE_C && row_cnt <  M_reg * N_block_no)begin
            if(out_cnt <= 3)begin
                if((row_cnt) % M_reg == 0 && row_cnt!=0 &&  M_reg > 4)begin
                    if(out_cnt == 0)begin
                        row_cnt <= row_cnt + 1;
                    end else begin
                        row_cnt <= row_cnt  ;
                    end
                end else begin
                    row_cnt <= row_cnt + 1 ;
                end
            end else if(out_cnt > 3/*|| (row_cnt) % M_reg == 0 && row_cnt!=0 &&  M_reg > 4*/ )begin
                row_cnt <= row_cnt ;
            end else begin
                row_cnt <= row_cnt + 1;
            end
        end
    end
end

// C_index;
//assign C_index = ((Block_cnt)% M_block_no ==0 && M_reg>4 && Block_cnt!=0)? out_cnt + Block_cnt*4 - (4 - M_reg%4):  out_cnt + Block_cnt*4;
assign C_index = row_cnt;
// C_data_in;
assign C_data_in = {c_data_col1[out_cnt],c_data_col2[out_cnt],c_data_col3[out_cnt],c_data_col4[out_cnt]};
//busy 
always@(posedge clk or negedge rst_n) begin
    if(!rst_n)begin
        busy <= 0;
    end
    else begin
        if(in_valid) begin
            busy <= 1;
        end else if(current_state == S0_IDLE) begin
            busy <= 0;
        end else begin
            busy <= busy;
        end
    end
end

endmodule