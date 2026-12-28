module ysyx_26040135_AXI_ICACHE (

    input clock,
    input reset,

    input  fetch_valid,
    output logic instr_valid,
    output logic [31:0] instr,
    output logic [1:0]  fetch_error,
    input  [31:0] fetch_addr,

    output logic [31:0] mbus_araddr,
    output logic [3:0]  mbus_arid,
    output logic [7:0]  mbus_arlen,
    output logic [2:0]  mbus_arsize,
    output logic [1:0]  mbus_arburst,
    output logic        mbus_arvalid,
    input  logic        mbus_arready,

    input  logic [31:0] mbus_rdata,
    input  logic [3:0]  mbus_rid,
    input  logic [1:0]  mbus_rresp,
    input  logic        mbus_rlast,
    input  logic        mbus_rvalid,
    output logic        mbus_rready,

    input  icache_flush
);

    `define ysyx_26040135_ICACHE_LINE_BYTES 16     // 对应 OFFSET
    `define ysyx_26040135_ICACHE_LINE_AMT   4       // 对应 INDEX

    parameter ICACHE_LINE_BYTES = `ysyx_26040135_ICACHE_LINE_BYTES;
    parameter ICACHE_LINE_AMT   = `ysyx_26040135_ICACHE_LINE_AMT;

    localparam OFFSET_LEN      = $clog2(ICACHE_LINE_BYTES);
    localparam INDEX_LEN       = $clog2(ICACHE_LINE_AMT);
    localparam TAG_LEN         = 32 - INDEX_LEN - OFFSET_LEN;

    localparam CACHE_LINE_BITS = ICACHE_LINE_BYTES * 8;
    localparam LINE_WORDS      = ICACHE_LINE_BYTES / 4;        // 突发拍数
    localparam BEAT_LEN        = (LINE_WORDS > 1) ? $clog2(LINE_WORDS) : 1;   // beat计数信号需要多长
    localparam [7:0] ARLEN     = 8'(LINE_WORDS - 1);    // arlen设置成 n-1


    logic [CACHE_LINE_BITS-1:0] icache [0:2*ICACHE_LINE_AMT-1];
    logic [TAG_LEN-1:0]         tag    [0:2*ICACHE_LINE_AMT-1];    // 不同tag相同index都可以占据同一个set
    logic [LINE_WORDS-1:0]      valid  [0:2*ICACHE_LINE_AMT-1];

    logic [1:0]            rresp_save;
    logic [BEAT_LEN-1:0]   beat;
    logic                  refill_flushed;

    logic [TAG_LEN-1:0]    current_tag;       // 每个set要存下来一个tag来说明现在是哪个tag的这个index占据此set
    logic [INDEX_LEN-1:0]  current_index;     // index是用来判断 选取/存储到 哪个set的
    logic [31:0]           current_word;

    assign current_tag   = fetch_addr[31:INDEX_LEN+OFFSET_LEN];
    assign current_index = fetch_addr[INDEX_LEN+OFFSET_LEN-1:OFFSET_LEN];
    assign current_word  = 32'(fetch_addr[OFFSET_LEN-1:0]) >> 2;

    wire [31:0] line_addr = {fetch_addr[31:OFFSET_LEN], {OFFSET_LEN{1'b0}}};   // 突发的读的起始地址 offset对齐
    // The SDRAM slave supports AXI INCR bursts. Keep single-word transactions
    // when fetching from flash, SRAM or any other target.
`ifdef NPC_SIM
    wire sdram_fetch = 1'b0;
`else
    wire sdram_fetch = fetch_addr[31:27] == 5'h14;
`endif
    wire [31:0] refill_word = sdram_fetch ? 32'(beat) : current_word;

    // 数组读取使用连续赋值，组合块只读取选出的结果。
    wire [INDEX_LEN:0] way0_slot = {current_index, 1'b0};
    wire [INDEX_LEN:0] way1_slot = {current_index, 1'b1};
    wire way0_match = |valid[way0_slot] && tag[way0_slot] == current_tag;
    wire way1_match = |valid[way1_slot] && tag[way1_slot] == current_tag;
    wire way0_hit = way0_match && valid[way0_slot][current_word];
    wire way1_hit = way1_match && valid[way1_slot][current_word];
    wire lookup_hit = way0_hit || way1_hit;
    wire [INDEX_LEN:0] hit_slot = {current_index, way1_hit};
    wire [31:0] lookup_instr = icache[hit_slot][current_word*32 +: 32];

    // Prefer the existing tag (partial flash/SRAM fill), then an empty
    // way, then the least recently used way. Pin the choice for the refill.
    logic [ICACHE_LINE_AMT-1:0] lru;
    wire victim_way = way0_match ? 1'b0 : way1_match ? 1'b1 :
                      !(|valid[way0_slot]) ? 1'b0 : !(|valid[way1_slot]) ? 1'b1 :
                      lru[current_index];
    logic refill_way;
    wire [INDEX_LEN:0] refill_slot = {current_index, refill_way};

    typedef enum logic [1:0] {
        IDLE,
        MISS_AR,
        MISS_R
    } state_t;

    state_t state, next;

    always @(posedge clock or posedge reset) begin
        if (reset) begin
            state <= IDLE;
            rresp_save <= 2'b00;
            refill_flushed <= 1'b0;
            lru <= '0;
            refill_way <= 1'b0;

            for (int i = 0; i < 2*ICACHE_LINE_AMT; i++) begin
                valid[i] <= '0;
            end
        end else begin
            state <= next;

            if (state == IDLE && fetch_valid) begin
                rresp_save <= 2'b00;
                refill_flushed <= icache_flush;
                if (next == MISS_AR)
                    refill_way <= victim_way;
                else if (lookup_hit && rresp_save == 2'b00 && fetch_addr[1:0] == 2'b00)
                    lru[current_index] <= !way1_hit;
            end

            if (state == MISS_AR) begin
                beat <= '0;
                // A different tag replaces the whole line. Single-word
                // refills for the same tag preserve the other valid words.
                if (tag[refill_slot] != current_tag || sdram_fetch)
                    valid[refill_slot] <= '0;
            end

            if (icache_flush) begin
                refill_flushed <= 1'b1;
                for (int i = 0; i < 2*ICACHE_LINE_AMT; i++) begin
                    valid[i] <= '0;
                end
            end

            if (state == MISS_R && mbus_rvalid) begin
                if (mbus_rresp == 2'b00) begin
                    icache[refill_slot][refill_word*32 +: 32] <= mbus_rdata;

                    if (mbus_rlast && rresp_save == 2'b00 && !icache_flush && !refill_flushed) begin
                        if (sdram_fetch)
                            valid[refill_slot] <= '1;
                        else
                            valid[refill_slot][current_word] <= 1'b1;
                        tag[refill_slot] <= current_tag;
                        lru[current_index] <= !refill_way;
                    end
                end else begin
                    rresp_save <= mbus_rresp;
                end

                beat <= mbus_rlast ? '0 : beat + 1'b1;
            end
        end
    end

    always @(*) begin
        next = state;

        mbus_arvalid = (state === MISS_AR);
        mbus_rready  = (state === MISS_R) && (mbus_rvalid === 1'b1);
        mbus_araddr  = sdram_fetch ? line_addr : {fetch_addr[31:2], 2'b00};
        mbus_arid    = 4'b0000;
        mbus_arlen   = sdram_fetch ? ARLEN : 8'b0;
        mbus_arsize  = 3'b010;  // 每拍 4 字节
        mbus_arburst = 2'b01;   // INCR

        fetch_error = 2'b00;
        instr = 32'b0;

        case (state)
            IDLE: begin
                if(fetch_valid) begin
                    if(fetch_addr[1:0] != 2'b00) begin
                        instr_valid = 1'b1;
                        fetch_error = 2'b01;
                    end
                    else if(rresp_save != 2'b00) begin
                        instr_valid = 1'b1;
                        fetch_error = 2'b10;
                    end
                    else if(lookup_hit) begin    // cache hit
                        instr_valid = 1'b1;
                        instr = lookup_instr; 
                    end else begin
                        instr_valid = 1'b0;
                        next = MISS_AR;     // cache miss
                    end
                end else begin
                    instr_valid = 1'b0;
                end
            end
            MISS_AR: begin
                instr_valid = 1'b0;
                if (mbus_arready) begin
                    next = MISS_R;
                end
            end

            MISS_R: begin
                instr_valid = 1'b0;
                if(mbus_rvalid && mbus_rlast) begin
                    next = IDLE;   // 这里icache处理完cache miss, 直接回到IDLE去读一遍给IFU
                end
            end

            default: begin
                instr_valid = 1'b0;
            end
        endcase
    end

endmodule
