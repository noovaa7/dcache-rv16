`default_nettype none
`include "rv16_defs.vh"
module dcache #(parameter ENABLE = 1)(
    input  wire clk, rst, inv,
    input  wire s_req, s_we,
    input  wire [15:0] s_addr, s_wdata,
    input  wire [1:0]  s_be,
    output reg  [15:0] s_rdata,
    output reg  s_ready,
    output reg  m_req, m_we,
    output reg  [15:0] m_addr, m_wdata,
    output reg  [1:0]  m_be,
    input  wire [15:0] m_rdata,
    input  wire m_ready,
    output reg stat_hit, stat_miss
);

generate
if (ENABLE == 0) begin : g_bypass
        always @* begin
        s_rdata = m_rdata;
        s_ready = m_ready;
        m_req = s_req;
        m_we = s_we;
        m_addr = s_addr;
        m_wdata = s_wdata;
        m_be = s_be;
        stat_hit = 1'b0;
        stat_miss = 1'b0;
    end
end else begin : g_cache
    localparam LOOKUP = 1'b0, FILL = 1'b1;

    (* ram_style = "distributed" *) reg [15:0] data [0:255];  
    (* ram_style = "distributed" *) reg [5:0]  tag  [0:63];
    reg [63:0] valid;                 
    reg        state;
    reg  [1:0] fill_cnt;
    reg        retry;                 
    wire [5:0]  atag  = s_addr[14:9];
    wire [5:0]  index = s_addr[8:3];
    wire [1:0]  off   = s_addr[2:1];
    wire        hit   = valid[index] & (tag[index] == atag);
    wire [15:0] old   = data[{index, off}];
    wire [15:0] merged = { s_be[1] ? s_wdata[15:8] : old[15:8],
                           s_be[0] ? s_wdata[7:0]  : old[7:0] };

        always @* begin
        s_rdata = old;  s_ready = 1'b0;
        m_req = 1'b0;   m_we = 1'b0;
        m_addr = s_addr; m_wdata = s_wdata; m_be = s_be;
        stat_hit = 1'b0; stat_miss = 1'b0;
        if (state == LOOKUP) begin
            if (s_req & s_we) begin            
                m_req = 1'b1; m_we = 1'b1;
                s_ready = m_ready;
            end else if (s_req) begin          
                if (hit) begin
                    s_ready  = 1'b1;
                    stat_hit = ~retry;
                end else begin  
                    stat_miss = 1'b1;          
                end
            end
        end else begin                          
            m_req  = 1'b1; m_we = 1'b0; m_be = 2'b11;
            m_addr = {1'b0, s_addr[14:3], fill_cnt, 1'b0};
        end
    end

        always @(posedge clk) begin
        if (rst) begin
            valid <= 64'd0; 
	    state <= LOOKUP; 
            fill_cnt <= 2'd0; 
	    retry <= 1'b0;
        end else begin
            case (state)
            LOOKUP: begin
                if (s_req & ~s_we) begin
                    if (hit) retry <= 1'b0;
                    else begin 
                    state <= FILL; 
		    fill_cnt <= 2'd0; end
                end
                if (s_req & s_we & m_ready & hit)      
                    data[{index, off}] <= merged;
            end
            FILL: if (m_ready) begin
                data[{index, fill_cnt}] <= m_rdata;
                if (fill_cnt == 2'd3) begin
                    tag[index]   <= atag;
                    valid[index] <= 1'b1;
                    state <= LOOKUP; retry <= 1'b1;
                end else
                    fill_cnt <= fill_cnt + 2'd1;
            end
            endcase
            if (inv) valid <= 64'd0;                    
        end
    end
end
endgenerate

endmodule
`default_nettype wire
