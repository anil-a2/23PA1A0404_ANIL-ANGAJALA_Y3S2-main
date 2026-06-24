// =============================================================================
// File        : axi_lite_regfile_pipe.v
// Description : AXI-Lite Slave Register File — PIPELINED version (Experiment 5)
//               Implements an explicit 3-cycle read path to execute a structural
//               register cut, significantly reducing the critical logic path.
// =============================================================================

module axi_lite_regfile_pipe (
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
    reg [31:0] REG0, REG1, REG2, REG3;

    // -------------------------------------------------------------------------
    // Write FSM State Encodings (Identical to Baseline)
    // -------------------------------------------------------------------------
    localparam W_IDLE      = 2'd0;
    localparam W_WAIT_DATA = 2'd1;
    localparam W_RESP      = 2'd2;
    
    reg [1:0]  w_state;
    reg [31:0] aw_addr_lat;
    reg [31:0] w_data_lat;

    // Write Path sequential logic execution
    always @(posedge clk) begin
        if (!rst_n) begin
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
                W_IDLE: begin
                    s_axi_bvalid <= 1'b0;
                    if (s_axi_awvalid && s_axi_wvalid) begin
                        aw_addr_lat   <= s_axi_awaddr;
                        w_data_lat    <= s_axi_wdata;
                        s_axi_awready <= 1'b1;
                        s_axi_wready  <= 1'b1;
                        w_state       <= W_RESP;
                    end else if (s_axi_awvalid) begin
                        aw_addr_lat   <= s_axi_awaddr;
                        s_axi_awready <= 1'b1;
                        w_state       <= W_WAIT_DATA;
                    end else if (s_axi_wvalid) begin
                        w_data_lat    <= s_axi_wdata;
                        s_axi_wready  <= 1'b1;
                        w_state       <= W_WAIT_DATA;
                    end
                end
                
                W_WAIT_DATA: begin
                    s_axi_awready <= 1'b0;
                    s_axi_wready  <= 1'b0;
                    if (s_axi_awvalid && !s_axi_awready) begin
                        aw_addr_lat   <= s_axi_awaddr;
                        s_axi_awready <= 1'b1;
                        w_state       <= W_RESP;
                    end else if (s_axi_wvalid && !s_axi_wready) begin
                        w_data_lat    <= s_axi_wdata;
                        s_axi_wready  <= 1'b1;
                        w_state       <= W_RESP;
                    end
                end
                
                W_RESP: begin
                    s_axi_awready <= 1'b0;
                    s_axi_wready  <= 1'b0;
                    
                    // Map latched data into the target register
                    case (aw_addr_lat[3:2])
                        2'd0: REG0 <= w_data_lat;
                        2'd1: REG1 <= w_data_lat;
                        2'd2: REG2 <= w_data_lat;
                        2'd3: REG3 <= w_data_lat;
                    endcase
                    
                    s_axi_bresp  <= 2'b00;
                    s_axi_bvalid <= 1'b1;
                    
                    if (s_axi_bready) begin
                        s_axi_bvalid <= 1'b0;
                        w_state      <= W_IDLE;
                    end
                end
                
                default: w_state <= W_IDLE;
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // Read FSM - Explicit 3-Cycle Pipeline for Timing Optimization
    // -------------------------------------------------------------------------
    localparam R_IDLE   = 2'd0; // Wait for transaction
    localparam R_DECODE = 2'd1; // Evaluate MUX and stage the pipeline register
    localparam R_RESP   = 2'd2; // Drive output data and response

    reg [1:0]  r_state;
    reg [31:0] ar_addr_lat;
    
    // The structural register cut isolating combinational logic from output
    reg [31:0] rdata_pipe_reg; 

    // Combinational MUX isolated purely for address decoding
    reg [31:0] mux_out;
    always @(*) begin
        case (ar_addr_lat[3:2])
            2'd0: mux_out = REG0;
            2'd1: mux_out = REG1;
            2'd2: mux_out = REG2;
            2'd3: mux_out = REG3;
            default: mux_out = 32'h0;
        endcase
    end

    // Read Path sequential pipeline execution
    always @(posedge clk) begin
        if (!rst_n) begin
            r_state        <= R_IDLE;
            s_axi_arready  <= 1'b0;
            s_axi_rvalid   <= 1'b0;
            s_axi_rdata    <= 32'h0;
            s_axi_rresp    <= 2'b00;
            ar_addr_lat    <= 32'd0;
            rdata_pipe_reg <= 32'h0;
        end else begin
            case (r_state)
                R_IDLE: begin
                    s_axi_rvalid <= 1'b0;
                    if (s_axi_arvalid) begin
                        // CYCLE 1: Register the raw incoming address
                        ar_addr_lat   <= s_axi_araddr;
                        s_axi_arready <= 1'b1;
                        r_state       <= R_DECODE;
                    end
                end
                
                R_DECODE: begin
                    s_axi_arready  <= 1'b0;
                    // CYCLE 2: Hard latch of the combinational mux output (The Cut)
                    rdata_pipe_reg <= mux_out;
                    r_state        <= R_RESP;
                end
                
                R_RESP: begin
                    // CYCLE 3: Direct assignment to output, breaking the timing arc
                    s_axi_rdata  <= rdata_pipe_reg;
                    s_axi_rresp  <= 2'b00; // Hardcoded OKAY response
                    s_axi_rvalid <= 1'b1;
                    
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
