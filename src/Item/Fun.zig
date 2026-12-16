const std = @import("std");
const log = std.log;

const Block = @import("../Block.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Declare = @import("../Declare.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const main = @import("../main.zig");
const Module = @import("../Module.zig");
const Parse = @import("../Parse.zig");
const Scope = @import("../Scope.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;
pub const Extern = @import("Fun/Extern.zig");
pub const Header = @import("Fun/Header.zig");
pub const Param = @import("Fun/Param.zig");

header: Header,
body: Block,

const Fun = @This();

pub fn parseItem(ctx: Parse) Parse.Error!Item {
    var public = false;
    if (try Parse.maybe(Parse.expect, .{ .pubb, .quiet }, ctx) != null) public = true;
    const header = try Header.parse(.quiet, ctx);
    const location = ctx.s.tmp_location;
    const name = ctx.s.tmp_name;
    const body: Block = try .parse(ctx);
    return .{
        .name = name,
        .public = public,
        .location = location,
        .kind = .{ .fun = .{
            .header = header,
            .body = body,
        } },
    };
}

pub fn gen(
    self: Fun,
    name: Typ.Name,
    fun_typ: Typ.Fun,
    ctx: *Codegen,
) Codegen.Error!void {
    log.debug("gen fun {f} : {f}", .{ name, fun_typ });
    ctx.header = self.header;
    try ctx.extra_buffer.print(
        ctx.gpa,
        "\ndefine {f} @\"{f}\"(",
        .{ Typ.LLPrinter{ .typ = fun_typ.ret_typ.* }, name },
    );
    var param_typ_vals = try ctx.gpa.alloc(
        Val.Typed,
        self.header.params.len + self.header.context.len,
    );
    defer ctx.gpa.free(param_typ_vals);
    if (self.header.params.len != 0) {
        param_typ_vals[0] = try Param.gen(fun_typ.params[0], ctx);
        for (param_typ_vals[1..fun_typ.params.len], fun_typ.params[1..]) |*target, param_typ| {
            try ctx.extra_buffer.appendSlice(ctx.gpa, ", ");
            target.* = try Param.gen(param_typ, ctx);
        }
    }
    if (self.header.context.len != 0) {
        if (self.header.params.len != 0) {
            try ctx.extra_buffer.appendSlice(ctx.gpa, ", ");
        }
        param_typ_vals[self.header.params.len] = try Param.gen(fun_typ.context[0].typ, ctx);
        for (
            param_typ_vals[self.header.params.len + 1 ..],
            fun_typ.context[1..],
        ) |*target, param| {
            try ctx.extra_buffer.appendSlice(ctx.gpa, ", ");
            target.* = try Param.gen(param.typ, ctx);
        }
    }
    try ctx.extra_buffer.print(ctx.gpa,
        \\) {{
        \\entry:
    , .{});
    for (
        param_typ_vals[0..self.header.params.len],
        self.header.params,
    ) |typ_val, param| {
        const vari = try typ_val.toStack(ctx);
        try ctx.vars.put(param.name, vari);
    }
    for (
        param_typ_vals[self.header.params.len..],
        self.header.context,
    ) |typ_val, param| {
        const vari = try typ_val.toStack(ctx);
        try ctx.vars.put(param.name, vari);
    }
    try self.body.gen(ctx);
    if (self.header.ret_typ.isVoid()) {
        try Stmt.Return.gen(.{ .expr = null }, ctx);
    } else {
        try Stmt.unre.gen(ctx);
    }
    try ctx.writer.interface.print("{s}{s}\n}}", .{ ctx.extra_buffer.items, ctx.buffer.items });
    ctx.extra_buffer.clearRetainingCapacity();
    ctx.vars.clearRetainingCapacity();
    ctx.resolve_map.clearRetainingCapacity();
    ctx.buffer.clearRetainingCapacity();
}

pub fn check(
    self: *Fun,
    location: Location,
    generics_usage: std.bit_set.Dynamic,
    ctx: Check,
) main.Error!void {
    log.debug("check fun in {f}\n", .{location});
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    try Item.regGenerics(self.header.generics, generics_usage, ctx.inScope(&scope));
    for (self.header.params) |param| {
        try Declare.Info.reg(.{
            .typ = param.typ,
            .mutable = false,
            .can_be_mutable = false,
        }, param.name, param.location, ctx.inScope(&scope));
    }
    for (self.header.context) |param| {
        try Declare.Info.reg(.{
            .typ = param.typ,
            .mutable = false,
            .can_be_mutable = false,
        }, param.name, param.location, ctx.inScope(&scope));
    }
    const control_flow = try self.body.check(ctx.inScope(&scope).inFun(&self.header));
    if (@backingInt(control_flow) < @backingInt(Stmt.ControlFlow.ret) and
        !self.header.ret_typ.isVoid() and
        self.header.ret_typ != .never)
    {
        ctx.s.failer.fail(location, "function may not return", .{});
    }
    if (self.header.ret_typ == .never and control_flow != .never) {
        ctx.s.failer.fail(location, "function may return", .{});
    }
}

pub const GenReq = struct {
    module: *Module.GenInfo,
    name: Typ.Name,
    fun: Typ.Fun,

    pub fn handle(req: Item.Fun.GenReq, ctx: *Codegen) Codegen.Error!void {
        log.debug("Fun.GenReq.handle `{f}`", .{req.name});
        ctx.module = req.module;
        const item = ctx.module.items.get(req.name.name).?;
        const fun = switch (item) {
            .typ_alias, .use => unreachable,
            .ext_fun => |ext_fun| {
                const was = try ctx.generated.getOrPut(req.name);
                if (was.found_existing) {
                    return;
                }
                try ext_fun.gen(req.name.name, ctx);
                return;
            },
            .fun => |fun| fun,
            .constant, .typ_decl => unreachable,
        };
        const was = try ctx.generated.getOrPut(req.name);
        if (was.found_existing) {
            return;
        }
        const glen = fun.header.generics.len;
        for (fun.header.generics, req.name.generics[0..glen]) |generic, typ| {
            try ctx.resolve_map.put(generic.name, typ);
        }
        try fun.gen(req.name, req.fun, ctx);
    }
};
