`default_nettype none
module dmem_model (
    input wire clk, rst,
    input wire req, we,
    input wire [15:0] addr, wdata,
    input wire [1:0]  be,
    output reg  [15:0] rdata,
    output wire ready
);
    reg [15:0] mem [0:16383];
    reg rd_pend;
    reg [15:0] w;

    assign ready = req & (we | rd_pend);

    always @(posedge clk) begin
        if (rst) rd_pend <= 1'b0;
        else begin
            rd_pend <= req & ~we & ~rd_pend;
            if (req & ~we & ~rd_pend) rdata <= mem[addr[14:1]];
            if (req & we) begin
                w = mem[addr[14:1]];
                if (be[0]) w[7:0]  = wdata[7:0];
                if (be[1]) w[15:8] = wdata[15:8];
                mem[addr[14:1]] <= w;
            end
        end
    end
endmodule
`default_nettype wire
