`default_nettype none
`timescale 1ns/1ps
module tb_dcache;
    reg clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    reg rst, inv;
    reg sel; // 0: drive system A (cache on), 1: system B + reference
    reg s_req, s_we;
    reg [15:0] s_addr, s_wdata;
    reg [1:0] s_be;
    wire a_req = s_req & ~sel;
    wire [15:0] a_rdata;
    wire a_ready;
    wire am_req, am_we;
    wire [15:0] am_addr, am_wdata;
    wire [1:0] am_be;
    wire [15:0] am_rdata;
    wire am_ready;
    wire a_stat_hit, a_stat_miss;

    dcache #(.ENABLE(1)) dutA (
        .clk(clk), .rst(rst), .inv(inv),
        .s_req(a_req), .s_we(s_we), .s_addr(s_addr), .s_wdata(s_wdata), .s_be(s_be),
        .s_rdata(a_rdata), .s_ready(a_ready),
        .m_req(am_req), .m_we(am_we), .m_addr(am_addr), .m_wdata(am_wdata), .m_be(am_be),
        .m_rdata(am_rdata), .m_ready(am_ready),
        .stat_hit(a_stat_hit), .stat_miss(a_stat_miss));

    dmem ramA (
        .clk(clk), .rst(rst), .req(am_req), .we(am_we), .addr(am_addr),
        .wdata(am_wdata), .be(am_be), .rdata(am_rdata), .ready(am_ready));

    wire [31:0] err_slave, err_master;
    bus_checker #(.NAME("T17 slave port"), .MAX_WAIT(64)) chk_slave (
        .clk(clk), .rst(rst), .req(a_req), .we(s_we), .addr(s_addr), .wdata(s_wdata), .be(s_be),
        .rdata(a_rdata), .ready(a_ready), .err(1'b0), .error_count(err_slave));
    bus_checker #(.NAME("T17 master port"), .MAX_WAIT(64)) chk_master (
        .clk(clk), .rst(rst), .req(am_req), .we(am_we), .addr(am_addr), .wdata(am_wdata), .be(am_be),
        .rdata(am_rdata), .ready(am_ready), .err(1'b0), .error_count(err_master));

    // system B: dcache(ENABLE=0) + dmem and R: a bare dmem as the reference
    wire b_req = s_req & sel;
    wire [15:0] b_rdata;
    wire b_ready;
    wire bm_req, bm_we;
    wire [15:0] bm_addr, bm_wdata;
    wire [1:0]  bm_be;
    wire [15:0] bm_rdata;
    wire bm_ready;
    wire b_stat_hit, b_stat_miss;
    wire [15:0] r_rdata;
    wire r_ready;

    dcache #(.ENABLE(0)) dutB (
        .clk(clk), .rst(rst), .inv(1'b0),
        .s_req(b_req), .s_we(s_we), .s_addr(s_addr), .s_wdata(s_wdata), .s_be(s_be),
        .s_rdata(b_rdata), .s_ready(b_ready),
        .m_req(bm_req), .m_we(bm_we), .m_addr(bm_addr), .m_wdata(bm_wdata), .m_be(bm_be),
        .m_rdata(bm_rdata), .m_ready(bm_ready),
        .stat_hit(b_stat_hit), .stat_miss(b_stat_miss));

    dmem ramB (
        .clk(clk), .rst(rst), .req(bm_req), .we(bm_we), .addr(bm_addr),
        .wdata(bm_wdata), .be(bm_be), .rdata(bm_rdata), .ready(bm_ready));

    dmem ramR (
        .clk(clk), .rst(rst), .req(b_req), .we(s_we), .addr(s_addr),
        .wdata(s_wdata), .be(s_be), .rdata(r_rdata), .ready(r_ready));

    // reference models
    reg  [15:0] ref_mem [0:16383];          
    reg mv [0:63];                   
    reg  [5:0] mt [0:63];                 
    integer errors;
    reg  [8*8-1:0] tid;                     
    integer seed;

    task err;
        input [8*64-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= 40) $display("ERROR [%0s] t=%0t: %0s", tid, $time, msg);
            if (errors == 41) $display("ERROR: further messages suppressed");
        end
    endtask

    task err_hex;
        input [8*40-1:0] msg;
        input [15:0] a;
        input [15:0] got;
        input [15:0] exp;
        begin
            errors = errors + 1;
            if (errors <= 40)
                $display("ERROR [%0s] t=%0t: %0s addr=%h got=%h expected=%h", tid, $time, msg, a, got, exp);
            if (errors == 41) $display("ERROR: further messages suppressed");
        end
    endtask

    function integer rnd;               
        input [31:0] n;
        begin
            rnd = {$random(seed)} % n;
        end
    endfunction

    task tick;                              
        begin
            @(posedge clk);
            #1;
        end
    endtask
    integer cnt_hit, cnt_miss;   
    integer mx_rd, mx_wr;                    
    integer a_xfers;                         
    reg  [15:0] mrd_addr [0:3];              
    integer mrd_n;
    reg  [15:0] mw_addr, mw_wdata;           
    reg  [1:0]  mw_be;

    always @(posedge clk) begin
        if (!rst) begin
            // statistics pulses
            if (a_stat_hit  === 1'b1) cnt_hit  = cnt_hit  + 1;
            if (a_stat_miss === 1'b1) cnt_miss = cnt_miss + 1;
            if (a_stat_hit === 1'b1 && a_stat_miss === 1'b1) err("stat_hit and stat_miss together");
            if (a_stat_hit === 1'b1 && (a_req !== 1'b1 || s_we !== 1'b0)) err("stat_hit outside a read lookup");
            if (a_stat_miss === 1'b1 && (a_req !== 1'b1 || s_we !== 1'b0)) err("stat_miss outside a read lookup");
            // nothing may happen while the slave port is idle
            if (a_req !== 1'b1) begin
                if (a_ready !== 1'b0) err("s_ready asserted while s_req=0");
                if (am_req  !== 1'b0) err("m_req asserted while s_req=0");
            end
            // dmem-side transfers
            if (am_req === 1'b1 && am_ready === 1'b1) begin
                if (am_we) begin
                    mx_wr = mx_wr + 1; mw_addr = am_addr; mw_wdata = am_wdata; mw_be = am_be;
                end else begin
                    mx_rd = mx_rd + 1;
                    if (mrd_n < 4) mrd_addr[mrd_n] = am_addr;
                    mrd_n = mrd_n + 1;
                    if (am_be !== 2'b11 || am_addr[0] !== 1'b0) err("dmem read is not a clean halfword read");
                end
            end
            if (a_req === 1'b1 && a_ready === 1'b1) a_xfers = a_xfers + 1;
        end
    end

       integer     last_wait;                   
    reg  [15:0] last_rdata;

    task xfer;
        input        we_i;
        input [15:0] a;
        input [15:0] wd;
        input [1:0]  be_i;
        integer w;
        reg     done;
        begin
            s_req = 1'b1; s_we = we_i; s_addr = a; s_wdata = wd; s_be = be_i;
            w = 0; done = 1'b0;
            while (!done) begin
                @(negedge clk);                         
                if (sel ? b_ready : a_ready) begin
                    done = 1'b1;
                    last_rdata = sel ? b_rdata : a_rdata;
                end else begin
                    w = w + 1;
                    if (w > 100) begin
                        err("transfer never completed (hang)");
                        done = 1'b1;
                    end
                end
                @(posedge clk);
                #1;
            end
            last_wait = w;
        end
    endtask

    task idle;
        input [31:0] n;
        begin
            s_req = 1'b0;
            repeat (n) tick;
        end
    endtask

    task model_clear;
        integer i;
        begin
            for (i = 0; i < 64; i = i + 1) begin mv[i] = 1'b0; mt[i] = 6'd0; end
        end
    endtask

    task do_reset;
        begin
            s_req = 1'b0; inv = 1'b0; rst = 1'b1;
            repeat (3) tick;
            rst = 1'b0;
            tick;
            model_clear;
        end
    endtask

    task do_inv;
        begin
            s_req = 1'b0; inv = 1'b1;
            tick;
            inv = 1'b0;
            model_clear;
        end
    endtask

    localparam EXP_ANY = 0, EXP_HIT = 1, EXP_MISS = 2;

    task rd;
        input [15:0] a;
        input [1:0]  be_i;
        input [31:0] exp;
        reg     m_hit;
        reg [5:0] idx, tg;
        integer h0, m0, rd0, wr0, k;
        reg [15:0] expd;
        begin
            idx = a[8:3]; tg = a[14:9];
            m_hit = mv[idx] && (mt[idx] == tg);
            if (exp == EXP_HIT  && !m_hit) err("tb/spec mismatch: spec says hit, model says miss");
            if (exp == EXP_MISS &&  m_hit) err("tb/spec mismatch: spec says miss, model says hit");
            h0 = cnt_hit; m0 = cnt_miss; rd0 = mx_rd; wr0 = mx_wr; mrd_n = 0;
            xfer(1'b0, a, 16'h0000, be_i);
            expd = ref_mem[a[14:1]];
            if (last_rdata !== expd) err_hex("read data wrong", a, last_rdata, expd);
            if (m_hit) begin
                if (last_wait != 0)                          err("hit did not complete with 0 wait states");
                if (cnt_hit - h0 != 1 || cnt_miss - m0 != 0) err("hit: expected exactly one stat_hit pulse");
                if (mx_rd - rd0 != 0 || mx_wr - wr0 != 0)    err("hit must not touch dmem");
            end else begin
                if (last_wait != 9)                          err("miss penalty is not 9 cycles");
                if (cnt_miss - m0 != 1 || cnt_hit - h0 != 0) err("miss: expected exactly one stat_miss pulse and no stat_hit");
                if (mx_rd - rd0 != 4 || mx_wr - wr0 != 0)    err("miss must read exactly 4 halfwords from dmem");
                for (k = 0; k < 4; k = k + 1)
                    if (mrd_addr[k] !== ({a[15:3], 3'b000} + 2 * k))
                        err_hex("fill address wrong", a, mrd_addr[k], {a[15:3], 3'b000} + 2 * k);
                mv[idx] = 1'b1; mt[idx] = tg;                
            end
        end
    endtask

    task rdh;                                               
        input [15:0] a;
        input [31:0] exp;
        begin
            rd(a, 2'b11, exp);
        end
    endtask

    task wr;
        input [15:0] a;
        input [15:0] d;
        input [1:0]  be_i;
        input [31:0] exp;
        reg     m_hit;
        reg [15:0] tmp;
        integer h0, m0, rd0, wr0;
        begin
            m_hit = mv[a[8:3]] && (mt[a[8:3]] == a[14:9]);
            if (exp == EXP_HIT  && !m_hit) err("tb/spec mismatch: spec says write hit, model says miss");
            if (exp == EXP_MISS &&  m_hit) err("tb/spec mismatch: spec says write miss, model says hit");
            h0 = cnt_hit; m0 = cnt_miss; rd0 = mx_rd; wr0 = mx_wr;
            xfer(1'b1, a, d, be_i);
            if (last_wait != 0)                              err("write did not complete with 0 wait states");
            if (cnt_hit != h0 || cnt_miss != m0)             err("a write must not produce stat pulses");
            if (mx_wr - wr0 != 1 || mx_rd - rd0 != 0)        err("a write must produce exactly one dmem write");
            if (mw_addr !== a || mw_wdata !== d || mw_be !== be_i) err("dmem write differs from the slave-side write");
            tmp = ref_mem[a[14:1]];
            if (be_i[0]) tmp[7:0]  = d[7:0];
            if (be_i[1]) tmp[15:8] = d[15:8];
            ref_mem[a[14:1]] = tmp;
        end
    endtask

    task chk_ram;                                           
        input [15:0] a;
        begin
            if (ramA.mem[a[14:1]] !== ref_mem[a[14:1]])
                err_hex("dmem content wrong (write-through)", a, ramA.mem[a[14:1]], ref_mem[a[14:1]]);
        end
    endtask

    task init_mem;
        integer i;
        reg [15:0] v;
        begin
            for (i = 0; i < 16384; i = i + 1) begin
                v = rnd(65536);
                ref_mem[i] = v; ramA.mem[i] = v; ramB.mem[i] = v; ramR.mem[i] = v;
            end
        end
    endtask

       integer errs_at_start;

    task begin_test;
        input [8*8-1:0] id;
        input [8*70-1:0] title;
        begin
            tid = id;
            errs_at_start = errors;
            $display("%0s: %0s", id, title);
        end
    endtask

    task end_test;
        begin
            $display("%0s: finished, %0d errors", tid, errors - errs_at_start);
        end
    endtask

        task t17_1;
        begin
            begin_test("T17-1", "cold miss, then hits on all four offsets");
            do_reset;
            $dumpon;                                         
            rdh(16'h0102, EXP_MISS);                         
            rdh(16'h0104, EXP_HIT);                                      
	    dumpoff;
            rdh(16'h0100, EXP_HIT);
            rdh(16'h0102, EXP_HIT);
            rdh(16'h0106, EXP_HIT);
            rd (16'h0105, 2'b10, EXP_HIT);                   
            rd (16'h0100, 2'b01, EXP_HIT);
            rdh(16'h0108, EXP_MISS);                         
            rdh(16'h010C, EXP_HIT);
            rdh(16'h0100, EXP_HIT);                          
            rd (16'h0211, 2'b10, EXP_MISS);                  
            rd (16'h0210, 2'b01, EXP_HIT);
            idle(3);
            end_test;
        end
    endtask

        task t17_2;
        integer k;
        begin
            begin_test("T17-2", "conflict: same index, different tag replaces the line");
            do_reset;
            rdh(16'h0102, EXP_MISS);                         
            rdh(16'h0302, EXP_MISS);                         
            rdh(16'h0304, EXP_HIT);                          
            rdh(16'h0102, EXP_MISS);                         
            rdh(16'h0302, EXP_MISS);                         
            rdh(16'h0108, EXP_MISS);                         
            rdh(16'h0302, EXP_HIT);
            rdh(16'h0108, EXP_HIT);
            rdh(16'h7E02, EXP_MISS);                         
            rdh(16'h7E04, EXP_HIT);
            rdh(16'h0002, EXP_MISS);                         
            rdh(16'h7E02, EXP_MISS);
            rdh(16'h7FFE, EXP_MISS);                         
            rdh(16'h7FF8, EXP_HIT);
            rdh(16'h0002, EXP_MISS);                                    
            for (k = 0; k < 6; k = k + 1) begin
                rdh(16'h0002 + (16'h0200 << k), EXP_MISS);              
                rdh(16'h0002, EXP_MISS);                                
            end
            for (k = 0; k < 6; k = k + 1) begin
                rdh(16'h0002 + (16'h0008 << k), EXP_MISS);
                rdh(16'h0002 + (16'h0008 << k), EXP_HIT);
            end
            idle(2);
            end_test;
        end
    endtask

    task t17_3;
        begin
            begin_test("T17-3", "write hit updates cache and RAM; write miss does not allocate");
            do_reset;
            rdh(16'h0400, EXP_MISS);                         
            wr (16'h0402, 16'hBEEF, 2'b11, EXP_HIT);         
            rdh(16'h0402, EXP_HIT);                          
            chk_ram(16'h0402);                               
            wr (16'h0402, 16'hAAAA, 2'b01, EXP_HIT);         
            rdh(16'h0402, EXP_HIT); chk_ram(16'h0402);
            wr (16'h0403, 16'hCCCC, 2'b10, EXP_HIT);         
            rdh(16'h0402, EXP_HIT); chk_ram(16'h0402);
            rd (16'h0403, 2'b10, EXP_HIT);                   
            wr (16'h0400, 16'h1111, 2'b11, EXP_HIT);         
            wr (16'h0404, 16'h2222, 2'b11, EXP_HIT);
            wr (16'h0406, 16'h3333, 2'b11, EXP_HIT);
            rdh(16'h0400, EXP_HIT); rdh(16'h0404, EXP_HIT); rdh(16'h0406, EXP_HIT);
            chk_ram(16'h0400); chk_ram(16'h0404); chk_ram(16'h0406);

            wr (16'h0A00, 16'h1234, 2'b11, EXP_MISS);        
            chk_ram(16'h0A00);                               
            rdh(16'h0400, EXP_HIT);                          
            rdh(16'h0402, EXP_HIT);
            rdh(16'h0A00, EXP_MISS);                         
            wr (16'h1010, 16'h5678, 2'b11, EXP_MISS);
            wr (16'h1011, 16'h9999, 2'b10, EXP_MISS);
            chk_ram(16'h1010);
            rdh(16'h1010, EXP_MISS);                         
            rdh(16'h1010, EXP_HIT);
            idle(2);
            end_test;
        end
    endtask

    reg [15:0] recent [0:15];
    task t17_4;
        integer n, rp, r, hh, kind, g, bad;
        reg [15:0] a, d;
        reg [7:0]  b;
        begin
            begin_test("T17-4", "50000 random reads/writes against a flat memory model");
            do_reset;
            rp = 0;
            for (n = 0; n < 16; n = n + 1) recent[n] = 16'd0;
            for (n = 0; n < 50000; n = n + 1) begin
                r = rnd(100);
                if (r < 55) begin
                    hh = recent[rnd(16)];
                    if (rnd(2) == 0) hh = (hh & 16'h3FFC) | rnd(4);
                end else if (r < 85) hh = rnd(8) * 256 + rnd(256);
                else                 hh = rnd(16384);
                recent[rp] = hh; rp = (rp + 1) % 16;
                a = hh * 2;
                kind = rnd(100);
                if (kind < 60) begin                                   
                    if (rnd(100) < 15) begin
                        if (rnd(2)) rd(a + 1, 2'b10, EXP_ANY); else rd(a, 2'b01, EXP_ANY);
                    end else rd(a, 2'b11, EXP_ANY);
                end else if (kind < 80) begin                         
                    d = rnd(65536);
                    wr(a, d, 2'b11, EXP_ANY);
                end else begin                                         
                    b = rnd(256); d = {b, b};
                    if (rnd(2)) wr(a + 1, d, 2'b10, EXP_ANY); else wr(a, d, 2'b01, EXP_ANY);
                end
                g = rnd(8);
                if (g >= 5) idle(g - 4);                               
                if (rnd(400) == 0) do_inv;
            end
            idle(2);
            bad = 0;
            for (n = 0; n < 16384; n = n + 1)
                if (ramA.mem[n] !== ref_mem[n]) begin
                    bad = bad + 1;
                    if (bad <= 3) err_hex("final RAM sweep mismatch", n * 2, ramA.mem[n], ref_mem[n]);
                end
            if (bad != 0) err("final RAM sweep found mismatches");
            end_test;
        end
    endtask

    task t17_5;
        integer k;
        reg [15:0] a;
        begin
            begin_test("T17-5", "inv clears all lines; rst clears all lines");
            do_reset;
            for (k = 0; k < 64; k = k + 1) rdh(16'h2000 + 8 * k, EXP_MISS);   
            for (k = 0; k < 64; k = k + 1) rdh(16'h2000 + 8 * k, EXP_HIT);    
            do_inv;
            for (k = 0; k < 64; k = k + 1) rdh(16'h2000 + 8 * k, EXP_MISS);   
            for (k = 0; k < 64; k = k + 1) rdh(16'h2000 + 8 * k, EXP_HIT);
            do_reset;
            for (k = 0; k < 64; k = k + 1) rdh(16'h2000 + 8 * k, EXP_MISS);   
            do_inv;                                                           
            do_inv;
            rdh(16'h2000, EXP_MISS);

            s_req = 1'b1; s_we = 1'b0; s_addr = 16'h3004; s_be = 2'b11; s_wdata = 16'h0000;
            repeat (4) tick;
            s_req = 1'b0; rst = 1'b1; repeat (2) tick; rst = 1'b0; tick;
            model_clear;
            rdh(16'h3004, EXP_MISS);
            rdh(16'h3006, EXP_HIT);
            rdh(16'h2000, EXP_MISS);

            s_req = 1'b1; s_we = 1'b0; s_addr = 16'h4008; s_be = 2'b11; s_wdata = 16'h0000;
            repeat (3) tick;
            inv = 1'b1; tick; inv = 1'b0;
            xfer(1'b0, 16'h4008, 16'h0000, 2'b11);
            if (last_rdata !== ref_mem[16'h4008 >> 1]) err_hex("data wrong after inv during fill", 16'h4008, last_rdata, ref_mem[16'h4008 >> 1]);
            idle(1);
            do_inv;
            rdh(16'h4008, EXP_MISS);
            rdh(16'h400A, EXP_HIT);
            idle(2);
            end_test;
        end
    endtask

    // ---- T17-6 : ENABLE=0 versus a bare dmem, compared every cycle
    reg  cmp_en;
    integer cmp_cycles;
    always @(negedge clk) begin
        if (cmp_en && !rst) begin
            cmp_cycles = cmp_cycles + 1;
            if (b_ready !== r_ready) err("ENABLE=0: ready differs from dmem alone");
            if (r_ready === 1'b1 && s_we === 1'b0 && b_req === 1'b1 && b_rdata !== r_rdata)
                err("ENABLE=0: rdata differs from dmem alone");
            if (bm_req !== b_req || bm_we !== s_we || bm_addr !== s_addr || bm_wdata !== s_wdata || bm_be !== s_be)
                err("ENABLE=0: master port is not a plain wire-through of the slave port");
            if (b_stat_hit !== 1'b0 || b_stat_miss !== 1'b0) err("ENABLE=0: stat pulses must be 0");
        end
    end

    task t17_6;
        integer n, hh, bad;
        reg [15:0] a, d;
        reg [7:0]  b;
        begin
            begin_test("T17-6", "ENABLE=0: identical ready/rdata timing to dmem alone");
            do_reset;
            sel = 1'b1; cmp_en = 1'b1; cmp_cycles = 0;
            for (n = 0; n < 3000; n = n + 1) begin
                hh = rnd(16384); a = hh * 2;
                case (rnd(4))
                    0: begin xfer(1'b0, a, 16'h0000, 2'b11);
                             if (last_wait != 1) err("dmem read should have exactly one wait state"); end
                    1: begin xfer(1'b0, a + 1, 16'h0000, 2'b10); end
                    2: begin d = rnd(65536); xfer(1'b1, a, d, 2'b11);
                             if (last_wait != 0) err("dmem write should have zero wait states"); end
                    3: begin b = rnd(256); d = {b, b};
                             if (rnd(2)) xfer(1'b1, a + 1, d, 2'b10); else xfer(1'b1, a, d, 2'b01); end
                endcase
                if (rnd(4) == 0) idle(1 + rnd(3));
            end
            idle(3);
            cmp_en = 1'b0; sel = 1'b0;
            if (cmp_cycles < 3000) err("T17-6 compared suspiciously few cycles");
            bad = 0;
            for (n = 0; n < 16384; n = n + 1) if (ramB.mem[n] !== ramR.mem[n]) bad = bad + 1;
            if (bad != 0) err("ENABLE=0: RAM contents differ from the reference dmem");
            end_test;
        end
    endtask

 integer pat_reads, h_start, m_start;

    task report;
        input [8*10-1:0] name;
        integer hits, misses, pct10;
        begin
            hits = cnt_hit - h_start; misses = cnt_miss - m_start;
            pct10 = (hits * 1000) / (hits + misses);
            $display("T17-8 %0s: %0d reads, %0d hits, %0d misses, hit rate %0d.%0d%%",
                     name, hits + misses, hits, misses, pct10 / 10, pct10 % 10);
            if (hits + misses != pat_reads) err("stat_hit + stat_miss does not equal the number of reads");
        end
    endtask

    reg [15:0] gold [0:63];
    task t17_8;
        integer i, j, k, n;
        reg [15:0] acc, av;
        begin
            begin_test("T17-8", "hit rate for memcpy and matrix multiply access patterns");
            do_reset;
            h_start = cnt_hit; m_start = cnt_miss; pat_reads = 0;
            for (i = 0; i < 256; i = i + 1) begin
                rdh(16'h1000 + 2 * i, EXP_ANY); pat_reads = pat_reads + 1;
                wr (16'h2000 + 2 * i, last_rdata, 2'b11, EXP_ANY);
            end
            report("memcpy");
            if (cnt_miss - m_start != 64) err("memcpy: expected exactly 64 misses (256 halfwords / 4 per line)");
            for (i = 0; i < 256; i = i + 1) begin
                chk_ram(16'h2000 + 2 * i);
                if (ref_mem[(16'h2000 >> 1) + i] !== ref_mem[(16'h1000 >> 1) + i]) err("memcpy: destination differs from source");
            end
            do_reset;
            for (i = 0; i < 8; i = i + 1)
                for (j = 0; j < 8; j = j + 1) begin
                    acc = 16'd0;
                    for (k = 0; k < 8; k = k + 1) acc = acc + ref_mem[(16'h1000 >> 1) + i * 8 + k] * ref_mem[(16'h1100 >> 1) + k * 8 + j];
                    gold[i * 8 + j] = acc;
                end
            h_start = cnt_hit; m_start = cnt_miss; pat_reads = 0;
            for (i = 0; i < 8; i = i + 1)
                for (j = 0; j < 8; j = j + 1) begin
                    acc = 16'd0;
                    for (k = 0; k < 8; k = k + 1) begin
                        rdh(16'h1000 + 2 * (i * 8 + k), EXP_ANY); av = last_rdata; pat_reads = pat_reads + 1;
                        rdh(16'h1100 + 2 * (k * 8 + j), EXP_ANY); pat_reads = pat_reads + 1;
                        acc = acc + av * last_rdata;
                    end
                    wr(16'h1200 + 2 * (i * 8 + j), acc, 2'b11, EXP_ANY);
                end
            report("matmul");
            for (n = 0; n < 64; n = n + 1) begin
                chk_ram(16'h1200 + 2 * n);
                if (ramA.mem[(16'h1200 >> 1) + n] !== gold[n]) err("matmul: C differs from the golden product");
            end
            end_test;
        end
    endtask

    task t17_7;
        begin
            begin_test("T17-7", "bus_checker on both ports: error_count = 0");
            $display("T17-7: slave port saw %0d transfers, master port saw %0d transfers", a_xfers, mx_rd + mx_wr);
            if (a_xfers < 1000 || (mx_rd + mx_wr) < 1000) err("bus_checker watched suspiciously few transfers");
            if (err_slave  !== 32'd0) err("bus_checker error_count != 0 on the slave port");
            if (err_master !== 32'd0) err("bus_checker error_count != 0 on the master port");
            end_test;
        end
    endtask

    initial begin
        errors = 0; seed = 1717;
        cnt_hit = 0; cnt_miss = 0; mx_rd = 0; mx_wr = 0; a_xfers = 0; mrd_n = 0;
        cmp_en = 1'b0; cmp_cycles = 0; tid = "start";
        rst = 1'b1; inv = 1'b0; sel = 1'b0;
        s_req = 1'b0; s_we = 1'b0; s_addr = 16'h0000; s_wdata = 16'h0000; s_be = 2'b11;
        $dumpfile("tb_dcache.vcd");
        $dumpvars(0, tb_dcache);
        $dumpoff;                                            
        tick;
        init_mem;
        t17_1;
        t17_2;
        t17_3;
        t17_4;
        t17_5;
        t17_6;
        t17_8;
        t17_7;
        if (errors == 0) $display("PASS");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end

    initial begin                                            
        #400000000;
        $display("FAIL: global timeout");
        $finish;
    end
endmodule
`default_nettype wire
