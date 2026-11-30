`default_nettype none
module bus_checker #( parameter NAME = "bus", parameter MAX_WAIT = 1000 ) (
    input  wire        clk, rst,
    input  wire        req, we,
    input  wire [15:0] addr, wdata,
    input  wire [1:0]  be,
    input  wire [15:0] rdata,
    input  wire        ready, err,
    output reg  [31:0] error_count
);
    reg        p_req, p_ready, p_we;
    reg [15:0] p_addr, p_wdata;
    reg [1:0]  p_be;
    integer    wait_cnt;

    initial begin error_count = 32'd0; p_req = 1'b0; p_ready = 1'b0; wait_cnt = 0; end

    task flag(input integer n, input [8*40-1:0] msg);
        begin
            error_count = error_count + 32'd1;
            $display("BUSCHK %0s t=%0t rule %0d: %0s", NAME, $time, n, msg);
        end
    endtask

    always @(posedge clk) begin
        if (rst) begin
            wait_cnt = 0;
        end else begin
           if (p_req & ~p_ready & req) begin
                if (we !== p_we || addr !== p_addr || be !== p_be || (we && wdata !== p_wdata))
                    flag(1, "signals changed while waiting");
            end
            if (p_req & ~p_ready & ~req) flag(1, "req dropped before ready");
            if (ready & ~req) flag(3, "ready asserted without req");
            if (req) begin
                if (be == 2'b00)                    flag(5, "be=00");
                if (be == 2'b11 && addr[0])         flag(5, "halfword at odd address");
                if (be == 2'b01 && addr[0])         flag(5, "be=01 at odd address");
                if (be == 2'b10 && !addr[0])        flag(5, "be=10 at even address");
                if (we && be == 2'b01 && wdata[15:8] !== wdata[7:0]) flag(5, "byte not replicated");
                if (we && be == 2'b10 && wdata[15:8] !== wdata[7:0]) flag(5, "byte not replicated");
            end
            if (err & ~(ready & req)) flag(6, "err without ready");
            if (req & ~ready) begin
                wait_cnt = wait_cnt + 1;
                if (wait_cnt == MAX_WAIT) flag(0, "timeout");
            end else wait_cnt = 0;
        end
        p_req <= req; p_ready <= ready; p_we <= we; p_addr <= addr; p_wdata <= wdata; p_be <= be;
    end
endmodule
`default_nettype wire
