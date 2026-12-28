`timescale 1ns / 1ps
// tilemap_renderer.sv -- 3-stage pipelined HD TileMap Renderer
// Supports 2x finer map grid (128x192 @ 8px), 32x32 seamless RGB444 textures,
// and optional 180-degree FLIP_180 perspective (so 2P starts bottom -> attacks up).
module tilemap_renderer #(
    parameter int unsigned MAP_W_LOG2   = 7,
    parameter int unsigned MAP_H_LOG2   = 8,
    parameter int unsigned TILE_PX_LOG2 = 3,
    parameter int unsigned TEX_PX_LOG2  = 5,
    parameter bit          FLIP_180     = 1'b0,
    parameter string       MAP_FILE     = "map_tiles.mem",
    parameter string       TILE_FILE    = "tile_rom.mem"
)(
    input  wire                                 clk,
    input  wire                                 ce,
    input  wire [9:0]                           pix_x,        // 0..639
    input  wire [9:0]                           pix_y,        // 0..479
    input  wire                                 de_in,        // 1 = active video
    input  wire                                 hs_in,
    input  wire                                 vs_in,
    input  wire [MAP_W_LOG2+TILE_PX_LOG2-1:0]   cam_x,        // 0..384 (display coords)
    input  wire [MAP_H_LOG2+TILE_PX_LOG2-1:0]   cam_y,        // 0..1056 (display coords)
    input  wire [MAP_W_LOG2+MAP_H_LOG2-1:0]     mm_addr_in,   // Minimap Port B sync address
    output wire [3:0]                           mm_tile_out,  // Minimap Port B tile ID (1 ce delay)
    output wire [11:0]                          rgb_out,
    output wire                                 de_out,
    output wire                                 hs_out,
    output wire                                 vs_out
);
    localparam int unsigned WX    = MAP_W_LOG2 + TILE_PX_LOG2; // 10 (0..1023)
    localparam int unsigned WY    = MAP_H_LOG2 + TILE_PX_LOG2; // 11 (0..2047; map height 1536)
    localparam int unsigned AW    = MAP_W_LOG2 + MAP_H_LOG2;   // 15
    localparam int unsigned SUB_W = 2 * TEX_PX_LOG2;           // 10 (32x32)

    // ---- Stage 1: viewer display coord -> map world coord (optional 180 flip) ----
    wire [WX-1:0] vx = pix_x + cam_x;
    wire [WY-1:0] vy = pix_y + cam_y;
    wire [WX-1:0] wx = FLIP_180 ? (10'd1023 - vx) : vx;
    wire [WY-1:0] wy = FLIP_180 ? (11'd1535 - vy) : vy;

    reg [AW-1:0]    map_addr;
    reg [SUB_W-1:0] sub1;
    reg             de1, hs1, vs1;
    always @(posedge clk) if (ce) begin
        map_addr <= {wy[WY-1:TILE_PX_LOG2], wx[WX-1:TILE_PX_LOG2]};
        // Use upright display coords for seamless 32x32 texture bevel lighting
        sub1     <= {vy[TEX_PX_LOG2-1:0], vx[TEX_PX_LOG2-1:0]};
        de1 <= de_in; hs1 <= hs_in; vs1 <= vs_in;
    end

    // ---- Stage 2: read map_rom (Port A = screen, Port B = minimap) ----
    wire [3:0] tile_id;
    map_rom #(.ADDR_BITS(AW), .FILE(MAP_FILE)) u_map (
        .clk(clk), .en(ce),
        .addr(map_addr), .tile_id(tile_id),
        .addr_b(mm_addr_in), .tile_id_b(mm_tile_out)
    );
    reg [SUB_W-1:0] sub2;
    reg             de2, hs2, vs2;
    always @(posedge clk) if (ce) begin
        sub2 <= sub1;
        de2 <= de1; hs2 <= hs1; vs2 <= vs1;
    end

    // ---- Stage 3: read 32x32 tile_rom ----
    wire [11:0] rgb;
    tile_rom #(.ADDR_BITS(4 + SUB_W), .FILE(TILE_FILE)) u_tile (
        .clk(clk), .en(ce), .addr({tile_id, sub2}), .rgb(rgb)
    );
    reg de3, hs3, vs3;
    always @(posedge clk) if (ce) begin
        de3 <= de2; hs3 <= hs2; vs3 <= vs2;
    end

    assign rgb_out = de3 ? rgb : 12'h000;
    assign de_out  = de3;
    assign hs_out  = hs3;
    assign vs_out  = vs3;
endmodule
