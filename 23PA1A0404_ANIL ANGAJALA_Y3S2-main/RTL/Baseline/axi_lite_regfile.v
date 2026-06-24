// =============================================================================
// File        : axi_lite_regfile.v
// Description : AXI-Lite Slave Register File — Baseline (Experiment 5)
//               Four 32-bit registers mapped at offsets 0x00, 0x04, 0x08, 0x0C.
//               This baseline version uses a standard 2-cycle read path.
// =============================================================================

module axi_lite_regfile (
    // System Clock & Active-Low Reset
    input  wire        clk,
    input  wire        rst_n,

    // AXI-Lite Write Address Channel (AW)
    input  wire [31:0] s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output reg         s_axi_awready,

    // AXI-Lite Write Data Channel (W)
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output reg         s_axi_wready,

    // AXI-Lite Write Response Channel (B)
    output reg  [1:0]  s_axi_bresp,
    output reg         s_axi_bvalid,
    input  wire        s_axi_bready,

    // AXI-Lite Read Address Channel (AR)
    input  wire [31:0] s_axi_araddr,
    input  wire        s_axi_arvalid,
    output reg         s_axi_arready,

    // AXI-Lite Read Data Channel (R)
    output reg  [31:0] s_axi_rdata,
    output reg  [1:0]  s_axi_rresp,
    output reg         s_axi_rvalid,
    input  wire        s_axi_rready
);

    // -------------------------------------------------------------------------
    // Internal Memory Map: 4x 32-bit Registers
    // -------------------------------------------------------------------------
    reg [31:0] REG0;   // Offset 0x00 - Control
    reg [31:0] REG1;   // Offset 0x04 - Control/Config
    reg [31:0] REG2;   // Offset 0x08 - Status
    reg [31:0] REG3;   // Offset 0x0C - Status/Debug

    // -------------------------------------------------------------------------
    // Write FSM State Encodings
    // -------------------------------------------------------------------------
    localparam W_IDLE      = 2'd0; // Wait for valid write transactions
    localparam W_WAIT_DATA = 2'd1; // Address arrived, waiting for data (or vice versa)
    localparam W_RESP      = 2'd2; // Execute write and send response

    reg [1:0]  w_state;
    reg [31:0] aw_addr_lat;    // Latched write address
    reg [31:0] w_data_lat;     // Latched write data

    // -------------------------------------------------------------------------
    // Read FSM State Encodings (Baseline 2-State)
    // -------------------------------------------------------------------------
    localparam R_IDLE = 1'd0; // Wait for valid read address
    localparam R_RESP = 1'd1; // Combinational decode and send read data

    reg        r_state;
    reg [31:0] ar_addr_lat;   // Latched read address

    // =========================================================================
    // WRITE PATH FSM
    // =========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            // Reset all internal logic and clear registers
            w_state       <= W_IDLE;
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;
            aw_addr_lat   <= 32'd0;
            w_data_lat    <= 32'd0;
            REG0 <= 32'h0; REG1 <= 32'h0; REG2 <= 32'h0; REG3 <= 32'h0;
        end else begin
            case (w_state)
                // -------------------------------------------------------
                W_IDLE: begin
                    s_axi_bvalid <= 1'b0;
                    
                    // Case 1: Both Address and Data arrive in the same cycle
                    if (s_axi_awvalid && s_axi_wvalid) begin
                        aw_addr_lat   <= s_axi_awaddr;
                        w_data_lat    <= s_axi_wdata;
                        s_axi_awready <= 1'b1;
                        s_axi_wready  <= 1'b1;
                        w_state       <= W_RESP;
                    end
                    // Case 2: Only Address arrives first
                    else if (s_axi_awvalid) begin
                        aw_addr_lat   <= s_axi_awaddr;
                        s_axi_awready <= 1'b1;
                        w_state       <= W_WAIT_DATA;
                    end
                    // Case 3: Only Data arrives first
                    else if (s_axi_wvalid) begin
                        w_data_lat   <= s_axi_wdata;
                        s_axi_wready <= 1'b1;
                        w_state      <= W_WAIT_DATA;
                    end
                end

                // -------------------------------------------------------
                W_WAIT_DATA: begin
                    s_axi_awready <= 1'b0;
                    s_axi_wready  <= 1'b0;
                    
                    // Latch the missing channel components as they arrive
                    if (s_axi_awvalid && !s_axi_awready) begin
                        aw_addr_lat   <= s_axi_awaddr;
                        s_axi_awready <= 1'b1;
                        w_state       <= W_RESP;
                    end else if (s_axi_wvalid && !s_axi_wready) begin
                        w_data_lat   <= s_axi_wdata;
                        s_axi_wready <= 1'b1;
                        w_state      <= W_RESP;
                    end
                end

                // -------------------------------------------------------
                W_RESP: begin
                    // Clear ready flags
                    s_axi_awready <= 1'b0;
                    s_axi_wready  <= 1'b0;

                    // Address Decode & Register Write Execution
                    case (aw_addr_lat[3:2])
                        2'd0: REG0 <= w_data_lat;
                        2'd1: REG1 <= w_data_lat;
                        2'd2: REG2 <= w_data_lat;
                        2'd3: REG3 <= w_data_lat;
                    endcase

                    // Issue OKAY response and assert valid
                    s_axi_bresp  <= 2'b00; 
                    s_axi_bvalid <= 1'b1;

                    // Complete handshake upon master ready
                    if (s_axi_bready) begin
                        s_axi_bvalid <= 1'b0;
                        w_state      <= W_IDLE;
                    end
                end

                default: w_state <= W_IDLE;
            endcase
        end
    end

    // =========================================================================
    // READ PATH (BASELINE COMBINATIONAL)
    // =========================================================================
    
    // Combinational MUX: Decodes the target register based on address index.
    // Note: This forms the long critical path analyzed in STA.
    reg [31:0] rdata_mux;
    always @(*) begin
        case (ar_addr_lat[3:2])
            2'd0: rdata_mux = REG0;
            2'd1: rdata_mux = REG1;
            2'd2: rdata_mux = REG2;
            2'd3: rdata_mux = REG3;
            default: rdata_mux = 32'h0;
        endcase
    end

    // Read FSM sequential logic
    always @(posedge clk) begin
        if (!rst_n) begin
            r_state       <= R_IDLE;
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'h0;
            s_axi_rresp   <= 2'b00;
            ar_addr_lat   <= 32'd0;
        end else begin
            case (r_state)
                // -------------------------------------------------------
                R_IDLE: begin
                    s_axi_rvalid <= 1'b0;
                    if (s_axi_arvalid) begin
                        ar_addr_lat   <= s_axi_araddr;
                        s_axi_arready <= 1'b1;
                        r_state       <= R_RESP;
                    end
                end

                // -------------------------------------------------------
                R_RESP: begin
                    s_axi_arready <= 1'b0;
                    
                    // BASELINE: Comb path flows directly into output register
                    s_axi_rdata  <= rdata_mux;
                    s_axi_rresp  <= 2'b00; // Hardcoded OKAY response
                    s_axi_rvalid <= 1'b1;

                    // Complete the read handshake
                    if (s_axi_rready) begin
                        s_axi_rvalid <= 1'b0;
                        r_state      <= R_IDLE;
                    end
                end

                default: r_state <= R_IDLE;
            endcase
        end
    end

endmodule
