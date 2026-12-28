module sdram_chip(
    input        clk,
    input        cke,

    input        cs,
    input        ras,
    input        cas,
    input        we,

    input [12:0] a,   // addr   行地址是13bit, 列地址是9bit
    input [1:0]  ba,  // bank addr (储存体地址)
    input [1:0]  dqm, // 高有效, 但是这个是掩码, 所以1代表屏蔽, 0代表正常传输
    inout [15:0] dq 

);
/*
    CS#	RAS#	CAS#	WE#	    命令名称	               命令含义
    1	   X	    X	    X	    COMMAND INHIBIT	         无命令
    0	   1	    1	    1	    NO OPERATION	           NOP

    0	   0	    1	    1	    ACTIVE	                激活目标存储体的一行    @@

    0	   1	    0	    1	    READ	                  读出目标存储体的一列    @@
    0	   1	    0	    0	    WRITE	                  写入目标存储体的一列    @@

    0	   1	    1	    0	    BURST TERMINATE	        停止当前的突发传输      @@

    0	   0	    1	    0	    PRECHARGE	              关闭存储体中已激活的行(预充电)  (NOP)
    0	   0	    0	    1	    AUTO REFRESH	          刷新   (NOP)

    0	   0	    0	    0	    LOAD MODE REGISTER	    设置Mode寄存器        @@


    burst_length = Mode_Reg[2:0];   // 000：1 拍  001：2 拍  010：4 拍  011：8 拍  111：连续整页，仅支持顺序模式
    burst_type = Mode_Reg[3];       // 只承认0   顺序递增，到突发块末尾后回绕
    cas_latency = Mode_Reg[6:4];    // CL
    op_mode = Mode_Reg[8:7];        // 只承认0   正常工作
    burst_mode = Mode_Reg[9];       // 只承认0   读和写都按 [2:0] 指定的长度传输

*/

    reg [15:0] memory [0:3][0:8191][0:511];  


    reg [12:0] mode_reg;
    reg [12:0] active_row [0:3];
    wire [3:0] ctrl = {cs, ras, cas, we};

    // BL=1: each READ yields one word after CAS latency. Capture the data
    // when accepting the command so successive READs can overlap.
    reg [6:0] read_valid;
    reg [15:0] read_data [0:6];
    wire [2:0] cas_latency = mode_reg[6:4];
    wire [2:0] cas_slot = cas_latency - 3'd1;
    assign dq = cke && cas_latency != 0 && read_valid[cas_slot]
              ? read_data[cas_slot] : 16'hzzzz;

    always @(posedge clk) begin
        if (!cke) begin
            mode_reg <= 0;
            read_valid <= 0;
        end else begin
            read_valid <= {read_valid[5:0], ctrl == 4'b0101};
            for (integer stage = 1; stage < 7; stage = stage + 1)
                if (read_valid[stage - 1])
                    read_data[stage] <= read_data[stage - 1];

            case (ctrl)
                4'b0000: mode_reg <= a;
                4'b0011: active_row[ba] <= a;
                4'b0101: read_data[0] <= memory[ba][active_row[ba]][a[8:0]];
                4'b0100: begin
                    if (!dqm[0]) memory[ba][active_row[ba]][a[8:0]][7:0] <= dq[7:0];
                    if (!dqm[1]) memory[ba][active_row[ba]][a[8:0]][15:8] <= dq[15:8];
                end
                default: ;
            endcase
        end
    end
endmodule
