const Scope = @import("../Scope.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

vari: []const u8,
expr: Expr,
body: Stmt.Block,
vari_location: Location,

pub fn parseStmt(ctx: *Parser) !Stmt {
    const location = Location.get(ctx);
    try ctx.expect(.whi, .quiet);
    try ctx.expect(.parl, .loud);
    const vari_location = Location.get(ctx);
    const vari = try ctx.parseName(.loud);
    try ctx.expect(.colon, .loud);
    const expr: Expr = try .parse(ctx, .loud);
    const mend = try ctx.maybe(parseRangeEnd, .{});
    try ctx.expect(.parr, .loud);
    const body: Stmt.Block = try .parse(ctx);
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

fn parseRangeEnd(ctx: *Parser) !Expr {
    try ctx.expect(.dot2, .quiet);
    return .parse(ctx, .loud);
}

pub fn gen(self: @This(), ctx: *Codegen) !void {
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
    try Stmt.Branch.uncond(cond_label, start_label, ctx);
    // i++
    const ival = try iref.loadTypVal(ctx);
    const inew = try Expr.Binary.genOnVals(.add, ival.typ, ival.bare, .{ .int = 1 }, ctx);
    try Val.Typed.store(.{ .typ = ival.typ, .bare = .{ .tmp = inew } }, iref.val, ctx);
    // goto cond
    // cond:
    try Stmt.Branch.uncond(cond_label, cond_label, ctx);
    // cond = i < .len
    const ival_ = try iref.loadTypVal(ctx);
    const len_field: Expr.Field = .{
        .expr = self.expr,
        .vari = .{ .name = "len" },
    };
    const len = try len_field.gen(ctx);
    const less = try Expr.Binary.genOnVals(.les, ival.typ, ival_.bare, len.bare, ctx);
    // if cond, body, end
    // body:
    const body_label = ctx.counter.next();
    const end_label = ctx.counter.next();
    try Stmt.Branch.cond(.{ .tmp = less }, body_label, end_label, ctx);
    // var = slice[i]
    const elem = try Expr.Elem.genOnVals(slice, ival_, ctx);
    try ctx.vars.put(self.vari, elem);
    // <body>
    try self.body.gen(ctx);
    // goto start
    // end:
    try Stmt.Branch.uncond(start_label, end_label, ctx);
}

pub fn check(self: *@This(), ctx: Check.Fun) !Stmt.ControlFlow {
    const info = try self.expr.check(.{}, ctx);
    const elem_info = info.getElem(self.expr.location, &ctx.s.failer) orelse Expr.Info{
        .typ = .err,
        .mutable = true,
    };
    try Stmt.Declare.Info.reg(.{
        .typ = elem_info.typ,
        .mutable = false,
        .can_be_mutable = false,
    }, self.vari, self.vari_location, ctx.global());
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx.global());
    return self.body.checkLoop(ctx.inScope(&scope));
}
