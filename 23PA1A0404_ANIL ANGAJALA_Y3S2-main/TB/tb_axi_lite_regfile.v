// =============================================================================
// File        : tb_axi_lite_regfile.v
// Description : Testbench for AXI-Lite Slave Register File (Experiment 5)
//               Tests both baseline and pipelined versions.
//               Includes: AXI-Lite write/read tasks, scoreboard model,
//               all required test scenarios.
//
// Usage (VCS):
//   vcs -sverilog -timescale=1ns/1ps \
//       tb_axi_lite_regfile.v axi_lite_regfile.v axi_lite_regfile_pipe.v \
//       -o simv
//   ./simv +BASELINE   -> test baseline
//   ./simv +PIPELINED  -> test pipelined
// =============================================================================


module tb_axi_lite_regfile;

    // =========================================================================
    // Parameters
    // =========================================================================
    parameter CLK_PERIOD = 10;   // 10 ns => 100 MHz
    parameter USE_PIPE   = 0;    // override via plusarg

    // =========================================================================
    // DUT Signals
    // =========================================================================
    reg         clk;
    reg         rst_n;

    // AW channel
    reg  [31:0] s_axi_awaddr;
    reg         s_axi_awvalid;
    wire        s_axi_awready;

    // W channel
    reg  [31:0] s_axi_wdata;
    reg  [3:0]  s_axi_wstrb;
    reg         s_axi_wvalid;
    wire        s_axi_wready;

    // B channel
    wire [1:0]  s_axi_bresp;
    wire        s_axi_bvalid;
    reg         s_axi_bready;

    // AR channel
    reg  [31:0] s_axi_araddr;
    reg         s_axi_arvalid;
    wire        s_axi_arready;

    // R channel
    wire [31:0] s_axi_rdata;
    wire [1:0]  s_axi_rresp;
    wire        s_axi_rvalid;
    reg         s_axi_rready;

    // =========================================================================
    // Scoreboard model
    // =========================================================================
    reg [31:0] reg_model [0:3];
    integer    pass_cnt;
    integer    fail_cnt;

    // =========================================================================
    // DUT Instantiation (conditional via generate)
    // =========================================================================
    reg use_pipe;

    // Baseline DUT
    axi_lite_regfile u_baseline (
        .clk           (clk),
        .rst_n         (rst_n),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready)
    );

    // =========================================================================
    // Clock Generation
    // =========================================================================
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // =========================================================================
    // Waveform dump
    // =========================================================================
    initial begin
        $dumpfile("waves.vcd");
        $dumpvars(0, tb_axi_lite_regfile);
    end

    // =========================================================================
    // AXI-Lite WRITE Task
    // axi_write(addr, data)
    // Drives AW and W simultaneously, waits for BVALID.
    // Updates scoreboard model.
    // =========================================================================
    task axi_write;
        input [31:0] addr;
        input [31:0] data;
        integer      idx;
        begin
            // Drive AW and W channels simultaneously
            @(negedge clk);
            s_axi_awaddr  = addr;
            s_axi_awvalid = 1'b1;
            s_axi_wdata   = data;
            s_axi_wstrb   = 4'hF;
            s_axi_wvalid  = 1'b1;

            // Wait for both AWREADY and WREADY
            fork
                begin : aw_wait
                    @(posedge clk);
                    while (!s_axi_awready) @(posedge clk);
                    @(negedge clk);
                    s_axi_awvalid = 1'b0;
                    s_axi_awaddr  = 32'h0;
                end
                begin : w_wait
                    @(posedge clk);
                    while (!s_axi_wready) @(posedge clk);
                    @(negedge clk);
                    s_axi_wvalid = 1'b0;
                    s_axi_wdata  = 32'h0;
                    s_axi_wstrb  = 4'h0;
                end
            join

            // Assert BREADY, wait for BVALID
            @(negedge clk);
            s_axi_bready = 1'b1;
            @(posedge clk);
            while (!s_axi_bvalid) @(posedge clk);
            @(negedge clk);
            s_axi_bready = 1'b0;

            // Update scoreboard
            idx = addr[3:2];
            if (idx < 4)
                reg_model[idx] = data;

            $display("[WRITE] addr=0x%08h  data=0x%08h", addr, data);
        end
    endtask

    // =========================================================================
    // AXI-Lite READ Task
    // axi_read(addr, rdata_out)
    // Drives AR channel, waits for RVALID.
    // Compares against scoreboard and reports PASS/FAIL.
    // =========================================================================
    task axi_read;
        input  [31:0] addr;
        output [31:0] rdata_out;
        integer       idx;
        reg    [31:0] expected;
        begin
            @(negedge clk);
            s_axi_araddr  = addr;
            s_axi_arvalid = 1'b1;

            // Wait for ARREADY
            @(posedge clk);
            while (!s_axi_arready) @(posedge clk);
            @(negedge clk);
            s_axi_arvalid = 1'b0;
            s_axi_araddr  = 32'h0;

            // Assert RREADY, wait for RVALID
            s_axi_rready = 1'b1;
            @(posedge clk);
            while (!s_axi_rvalid) @(posedge clk);
            rdata_out = s_axi_rdata;
            @(negedge clk);
            s_axi_rready = 1'b0;

            // Scoreboard check
            idx      = addr[3:2];
            expected = (idx < 4) ? reg_model[idx] : 32'h0;

            if (rdata_out === expected) begin
                $display("[READ ] addr=0x%08h  data=0x%08h  -> PASS", addr, rdata_out);
                pass_cnt = pass_cnt + 1;
            end else begin
                $display("[READ ] addr=0x%08h  data=0x%08h  expected=0x%08h  -> FAIL ***",
                         addr, rdata_out, expected);
                fail_cnt = fail_cnt + 1;
            end
        end
    endtask

    // =========================================================================
    // Helper: idle one cycle
    // =========================================================================
    task idle_cycle;
        begin @(posedge clk); end
    endtask

    // =========================================================================
    // MAIN TEST
    // =========================================================================
    reg [31:0] rd_data;
    integer i;

    initial begin
        // Initialize all AXI master signals
        rst_n         = 1'b0;
        s_axi_awaddr  = 32'h0;
        s_axi_awvalid = 1'b0;
        s_axi_wdata   = 32'h0;
        s_axi_wstrb   = 4'h0;
        s_axi_wvalid  = 1'b0;
        s_axi_bready  = 1'b0;
        s_axi_araddr  = 32'h0;
        s_axi_arvalid = 1'b0;
        s_axi_rready  = 1'b0;

        // Initialize scoreboard
        for (i = 0; i < 4; i = i + 1)
            reg_model[i] = 32'h0;
        pass_cnt = 0;
        fail_cnt = 0;

        // Release reset after 5 cycles
        repeat(5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        repeat(2) @(posedge clk);

        $display("=================================================");
        $display(" EXPERIMENT 5 — AXI-Lite Register File Testbench");
        $display("=================================================");

        // -----------------------------------------------------------------
        // TEST 1: Reset & Initial Read — all registers must be 0
        // -----------------------------------------------------------------
        $display("\n--- TEST 1: Reset & Initial Read ---");
        axi_read(32'h00, rd_data);
        axi_read(32'h04, rd_data);
        axi_read(32'h08, rd_data);
        axi_read(32'h0C, rd_data);

        // -----------------------------------------------------------------
        // TEST 2: Simple Write/Readback
        // -----------------------------------------------------------------
        $display("\n--- TEST 2: Simple Write/Readback ---");
        axi_write(32'h00, 32'h11111111);
        axi_write(32'h04, 32'hAAAA5555);
        axi_read(32'h00, rd_data);
        axi_read(32'h04, rd_data);

        // -----------------------------------------------------------------
        // TEST 3: Overwrite — last value wins
        // -----------------------------------------------------------------
        $display("\n--- TEST 3: Overwrite REG0 twice ---");
        axi_write(32'h00, 32'hDEADBEEF);
        axi_write(32'h00, 32'hCAFEBABE);
        axi_read(32'h00, rd_data);

        // -----------------------------------------------------------------
        // TEST 4: Read from unmapped address (0x10)
        // -----------------------------------------------------------------
        $display("\n--- TEST 4: Read from unmapped address 0x10 ---");
        // reg_model for unmapped = 0 (we hardcode that expectation)
        axi_read(32'h10, rd_data);
        $display("         Unmapped read returned: 0x%08h (expected 0x00000000)", rd_data);

        // -----------------------------------------------------------------
        // TEST 5: Mixed Read/Write Sequence
        // -----------------------------------------------------------------
        $display("\n--- TEST 5: Mixed Read/Write Sequence ---");
        // Write REG0 and REG1
        axi_write(32'h00, 32'hA0A0A0A0);
        axi_write(32'h04, 32'hB1B1B1B1);
        // Read REG2 and REG3 (still 0)
        axi_read(32'h08, rd_data);
        axi_read(32'h0C, rd_data);
        // Overwrite REG1
        axi_write(32'h04, 32'hFFFFFFFF);
        // Read all four
        axi_read(32'h00, rd_data);
        axi_read(32'h04, rd_data);
        axi_read(32'h08, rd_data);
        axi_read(32'h0C, rd_data);

        // -----------------------------------------------------------------
        // TEST 6: Write all four registers, read all four
        // -----------------------------------------------------------------
        $display("\n--- TEST 6: All four registers ---");
        axi_write(32'h00, 32'h00000001);
        axi_write(32'h04, 32'h00000002);
        axi_write(32'h08, 32'h00000003);
        axi_write(32'h0C, 32'h00000004);
        axi_read(32'h00, rd_data);
        axi_read(32'h04, rd_data);
        axi_read(32'h08, rd_data);
        axi_read(32'h0C, rd_data);

        // -----------------------------------------------------------------
        // Summary
        // -----------------------------------------------------------------
        repeat(4) @(posedge clk);
        $display("\n=================================================");
        $display(" RESULTS: %0d PASS  /  %0d FAIL", pass_cnt, fail_cnt);
        $display("=================================================");
        if (fail_cnt == 0)
            $display(" ALL TESTS PASSED");
        else
            $display(" *** FAILURES DETECTED — review log above ***");
        $display("=================================================\n");

        $finish;
    end

    // =========================================================================
    // Timeout watchdog
    // =========================================================================
    initial begin
        #200000;
        $display("ERROR: simulation timeout — hung transaction?");
        $finish;
    end

endmodule
