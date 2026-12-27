// Two interleaved banks, four direct-mapped words per bank.
// The LSU serializes requests, so refill and store completion are exclusive.
module ysyx_26040135_dcache (
    input  logic        clock,
    input  logic        reset,
    input  logic [31:0] addr,
    output logic        hit,
    output logic [31:0] data,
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
        logic [3:0] valid;
        logic [26:0] tags [0:3];
        logic [31:0] words [0:3];

        assign bank_hit[b] = valid[index] && tags[index] == tag;
        assign bank_data[b] = words[index];

        always @(posedge clock or posedge reset) begin
            if (reset) begin
                valid <= '0;
            end else if (bank == BANK_ID) begin
                if (fill) begin
                    valid[index] <= 1'b1;
                    tags[index] <= tag;
                    words[index] <= fill_data;
                end else if (store_done && bank_hit[b]) begin
                    if (store_ok) begin
                        for (int lane = 0; lane < 4; lane++) begin
                            if (store_strb[lane])
                                words[index][lane * 8 +: 8] <= store_data[lane * 8 +: 8];
                        end
                    end else begin
                        valid[index] <= 1'b0;
                    end
                end
            end
        end
    end
endmodule
