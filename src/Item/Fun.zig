const std = @import("std");

const Scope = @import("../Scope.zig");
const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Item = @import("../Item.zig");
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

header: Header,
body: Stmt.Block,

pub const Extern = @import("Fun/Extern.zig");
pub const Header = @import("Fun/Header.zig");
pub const Param = @import("Fun/Param.zig");

const Fun = @This();

pub fn parseItem(ctx: *Parser) !Item {
    var public = false;
    if (try ctx.maybe(Parser.expect, .{ .pubb, .quiet }) != null) public = true;
    const header: Header = try .parse(ctx, .quiet);
    const location = ctx.tmp_location;
    const name = ctx.tmp_name;
    const body: Stmt.Block = try .parse(ctx);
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
) !void {
    std.log.debug("gen fun {f} : {f}", .{ name, fun_typ });
    ctx.context = self.header.context;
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
) !void {
    std.log.debug("check fun in {f}\n", .{location});
    var scope = Scope.init(ctx.gpa, ctx.scope);
    defer scope.deinit(ctx);
    try Item.regGenerics(self.header.generics, generics_usage, ctx.inScope(&scope));
    for (self.header.params) |param| {
        try Stmt.Declare.Info.reg(.{
            .typ = param.typ,
            .mutable = false,
            .can_be_mutable = false,
        }, param.name, param.location, ctx.inScope(&scope));
    }
    for (self.header.context) |param| {
        try Stmt.Declare.Info.reg(.{
            .typ = param.typ,
            .mutable = false,
            .can_be_mutable = false,
        }, param.name, param.location, ctx.inScope(&scope));
    }
    const control_flow = try self.body.check(ctx.inScope(&scope).fun(&self.header));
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

    pub fn handle(req: Item.Fun.GenReq, ctx: *Codegen) !void {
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
        const mod_generics = if (ctx.module.items.get(ctx.module.name)) |self_item|
            self_item.typ_decl.generics
        else
            &.{};
        const glen = fun.header.generics.len;
        for (fun.header.generics, req.name.generics[0..glen]) |generic, typ| {
            try ctx.resolve_map.put(generic.name, typ);
        }
        for (mod_generics, req.name.generics[glen..]) |generic, typ| {
            try ctx.resolve_map.put(generic.name, typ);
        }
        try fun.gen(req.name, req.fun, ctx);
    }
};
