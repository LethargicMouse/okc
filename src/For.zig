const Binary = @import("Binary.zig");
const Block = @import("Block.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const CondBlock = @import("CondBlock.zig");
const Declare = @import("Declare.zig");
const Expr = @import("Expr.zig");
const FieldExpr = @import("FieldExpr.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Parse = @import("Parse.zig");
const parseName = Parse.parseName;
const Scope = @import("Scope.zig");
const Stmt = @import("Stmt.zig");
const Subscript = @import("Subscript.zig");
const Val = @import("val.zig").Val;

vari: []const u8,
expr: Expr,
body: Block,
vari_location: Location,

const For = @This();

pub fn parseStmt(ctx: Parse) Parse.Error!Stmt {
    const location = Location.get(ctx);
    try Parse.expect(.forr, .quiet, ctx);
    const vari_location = Location.get(ctx);
    const vari = try parseName(.loud, ctx);
    try Parse.expect(.colon, .quiet, ctx);
    const expr = try Expr.parse(.loud, ctx);
    const mend = try Parse.maybe(parseRangeEnd, .{}, ctx);
    const body = try Block.parse(ctx);
    if (mend) |end| {
        return .{
            .location = location,
            .kind = .{ .for_range = .{
                .vari = vari,
                .start = expr,
                .end = end,
                .body = body,
                .vari_location = vari_location,
            } },
        };
    }
    return .{
        .location = location,
        .kind = .{ .forr = .{
            .vari = vari,
            .expr = expr,
            .body = body,
            .vari_location = vari_location,
        } },
    };
}

fn parseRangeEnd(ctx: Parse) !Expr {
    try Parse.expect(.dot2, .quiet, ctx);
    return .parse(.loud, ctx);
}

pub fn gen(self: For, ctx: *Codegen) Codegen.Error!void {
    const slice = try self.expr.genRef(ctx);
    // int i = 0
    const iref = try Val.Typed.toStack(.{
        .typ = .{ .prime = .u64 },
        .bare = .{ .int = 0 },
    }, ctx);
    // goto cond
    // start:
    const start_label = ctx.counter.next();
    const cond_label = ctx.counter.next();
    try ctx.uncond(cond_label, start_label);
    // i++
    const ival = try iref.loadTypVal(ctx);
    const inew = try Binary.genOnVals(.add, ival.typ, ival.bare, .{ .int = 1 }, ctx);
    try Val.Typed.store(.{ .typ = ival.typ, .bare = .{ .tmp = inew } }, iref.val, ctx);
    // goto cond
    // cond:
    try ctx.uncond(cond_label, cond_label);
    // cond = i < .len
    const ival_ = try iref.loadTypVal(ctx);
    const len_field = FieldExpr{
        .expr = self.expr,
        .vari = .{ .name = "len" },
    };
    const len = try len_field.gen(ctx);
    const less = try Binary.genOnVals(.les, ival.typ, ival_.bare, len.bare, ctx);
    // if cond, body, end
    // body:
    const body_label = ctx.counter.next();
    const end_label = ctx.counter.next();
    try ctx.cond(.{ .tmp = less }, body_label, end_label);
    // var = slice[i]
    const elem = try Subscript.Llvm.gen(.{ .ref = slice, .index = ival_ }, ctx);
    try ctx.vars.put(self.vari, elem);
    // <body>
    try self.body.gen(ctx);
    // goto start
    // end:
    try ctx.uncond(start_label, end_label);
}

pub fn check(self: *For, ctx: Check) main.Error!Stmt.ControlFlow {
    const info = try self.expr.check(.{}, ctx);
    const elem_info = Subscript.makeInfo(info, self.expr.location, &ctx.s.failer);
    try Declare.Info.reg(.{
        .typ = elem_info.typ,
        .mutable = false,
        .can_be_mutable = false,
    }, self.vari, self.vari_location, ctx);
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    return self.body.checkLoop(ctx.inScope(&scope));
}
