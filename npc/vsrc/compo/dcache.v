// Two interleaved banks, four two-way sets per bank.
// The LSU serializes requests, so refill and store completion are exclusive.
module ysyx_26040135_dcache (
    input  logic        clock,
    input  logic        reset,
    input  logic [31:0] addr,
    output logic        hit,
    output logic [31:0] data,
    input  logic        load_lookup,
    input  logic        fill,
    input  logic [31:0] fill_data,
    input  logic        store_done,
    input  logic        store_ok,
    input  logic [31:0] store_data,
    input  logic [3:0]  store_strb
);
    // Adjacent words select different banks. Each bank has its own tags and data.
    wire bank = addr[2];
    wire [1:0] index = addr[4:3];
    wire [26:0] tag = addr[31:5];
    wire [1:0] bank_hit;
    wire [31:0] bank_data [0:1];

    assign hit = bank_hit[bank];
    assign data = bank_data[bank];

    for (genvar b = 0; b < 2; b++) begin : banks
        localparam BANK_ID = (b != 0);
        logic [7:0] valid;
        logic [3:0] lru;
        logic [26:0] tags [0:7];
        logic [31:0] words [0:7];

        wire [2:0] way0_slot = {index, 1'b0};
        wire [2:0] way1_slot = {index, 1'b1};
        wire way0_hit = valid[way0_slot] && tags[way0_slot] == tag;
        wire way1_hit = valid[way1_slot] && tags[way1_slot] == tag;
        wire [2:0] hit_slot = {index, way1_hit};
        wire victim_way = !valid[way0_slot] ? 1'b0 :
                           !valid[way1_slot] ? 1'b1 : lru[index];
        wire [2:0] victim_slot = {index, victim_way};

        assign bank_hit[b] = way0_hit || way1_hit;
        assign bank_data[b] = words[hit_slot];

        always @(posedge clock or posedge reset) begin
            if (reset) begin
                valid <= '0;
                lru <= '0;
            end else if (bank == BANK_ID) begin
                if (fill) begin
                    valid[victim_slot] <= 1'b1;
                    tags[victim_slot] <= tag;
                    words[victim_slot] <= fill_data;
                    lru[index] <= !victim_way;
                end else if (store_done && bank_hit[b]) begin
                    if (store_ok) begin
                        for (int lane = 0; lane < 4; lane++) begin
                            if (store_strb[lane])
                                words[hit_slot][lane * 8 +: 8] <= store_data[lane * 8 +: 8];
                        end
                        lru[index] <= !way1_hit;
                    end else begin
                        valid[hit_slot] <= 1'b0;
                    end
                end else if (load_lookup && bank_hit[b]) begin
                    lru[index] <= !way1_hit;
                end
            end
        end
    end
endmodule
