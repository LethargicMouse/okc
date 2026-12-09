const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;

const Subscript = @import("Subscript.zig");
const Binary = @import("Binary.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const ArrayExpr = @import("ArrayExpr.zig");
pub const Field = @import("Expr/Field.zig");
pub const Info = @import("Expr/Info.zig");
pub const Int = @import("Expr/Int.zig");
pub const Member = @import("Expr/Member.zig");
pub const Method = @import("Expr/Method.zig");
pub const Neg = @import("Expr/Neg.zig");
pub const Notb = @import("Expr/Notb.zig");
pub const Null = @import("Expr/Null.zig");
pub const Ptr = @import("Expr/Ptr.zig");
pub const Sizeof = @import("Expr/Sizeof.zig");
pub const Str = @import("Expr/Str.zig");
pub const Struct = @import("Expr/Struct.zig");
pub const Subslice = @import("Expr/Subslice.zig");
pub const Unary = @import("Expr/unary.zig").Unary;
pub const Undef = @import("Expr/Undef.zig");
const Failer = @import("Failer.zig");
const Location = @import("Location.zig");
const Parser = @import("Parser.zig");
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;
const Deref = @import("Deref.zig");
const Var = @import("Var.zig");
const Call = @import("Call.zig");

location: Location,
kind: Kind,

pub const Postfix = struct {
    kind: Postfix.Kind,
    location: Location,

    const Kind = union(enum) {
        call: Call,
        elem: Expr,
        field: Var,
        method: Expr.Method.Postfix,
        subslice: Expr.Subslice.Postfix,
    };

    pub fn parse(ctx: *Parser) Parser.Error!Postfix {
        return ctx.either(.{
            Expr.Method.parsePostfix,
            Call.parsePostfix,
            Expr.Field.parsePostfix,
            Expr.Subslice.parsePostfix,
            Subscript.parsePostfix,
        });
    }
};
pub const Kind = union(enum) {
    array: Expr.ArrayExpr,
    binary: *Binary,
    bool: bool,
    call: *Call.Simple,
    char: u8,
    deref: *Deref,
    elem: *Subscript,
    field: *Expr.Field,
    i_array: Expr.ArrayExpr.Indexed,
    int: Expr.Int,
    member: Expr.Member,
    method: *Expr.Method,
    named_struc: Expr.Struct.Named,
    neg: *Expr.Neg,
    notb: *Expr.Notb,
    nulll: Expr.Null,
    ptr: *Expr.Ptr,
    sizeof: Expr.Sizeof,
    str: Expr.Str,
    struc: Expr.Struct,
    subslice: *Expr.Subslice,
    undef: Expr.Undef,
    vari: Var,

    pub fn makeUnary(
        unary: Expr.Unary,
        expr: Expr,
        arena: *ArenaAllocator,
    ) Allocator.Error!@This() {
        switch (unary) {
            .deref => {
                const deref = try arena.allocator().create(Deref);
                deref.* = .{ .expr = expr };
                return .{ .deref = deref };
            },
            .neg => {
                const neg = try arena.allocator().create(Expr.Neg);
                neg.* = .{ .expr = expr };
                return .{ .neg = neg };
            },
            .ptr => {
                const ptr = try arena.allocator().create(Expr.Ptr);
                ptr.* = .{ .expr = expr };
                return .{ .ptr = ptr };
            },
            .notb => {
                const notb = try arena.allocator().create(Expr.Notb);
                notb.* = .{ .expr = expr };
                return .{ .notb = notb };
            },
        }
    }
};

const Expr = @This();

pub fn parsePosted(ctx: *Parser, mode: Parser.Mode) error{ OutOfMemory, ParseFailed }!Expr {
    var res = try parseAtom(ctx, mode);
    while (try ctx.maybe(Postfix.parse, .{})) |postfix| {
        switch (postfix.kind) {
            .method => |method_postfix| {
                const method = try ctx.arena.allocator().create(Method);
                method.* = .{
                    .expr = res,
                    .vari = method_postfix.vari,
                    .call = method_postfix.call,
                    .name_location = method_postfix.name_location,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .method = method },
                };
            },
            .call => |call| {
                const call_expr = try ctx.arena.allocator().create(Call.Simple);
                call_expr.* = .{
                    .expr = res,
                    .call = call,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .call = call_expr },
                };
            },
            .field => |name| {
                const field = try ctx.arena.allocator().create(Field);
                field.* = .{
                    .expr = res,
                    .vari = name,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .field = field },
                };
            },
            .elem => |index| {
                const elem = try ctx.arena.allocator().create(Subscript);
                elem.* = .{
                    .expr = res,
                    .index = index,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .elem = elem },
                };
            },
            .subslice => |subslice_postfix| {
                const subslice = try ctx.arena.allocator().create(Subslice);
                subslice.* = .{
                    .expr = res,
                    .start = subslice_postfix.start,
                    .end = subslice_postfix.end,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .subslice = subslice },
                };
            },
        }
    }
    return res;
}

pub fn parsePrior(ctx: *Parser, prior: u8, mode: Parser.Mode) error{
    OutOfMemory,
    ParseFailed,
}!Expr {
    var res = try parsePosted(ctx, mode);
    while (try Binary.Postfix.parse(ctx, prior)) |bin_postfix| {
        const binary = try ctx.arena.allocator().create(Expr.Binary);
        binary.* = .{
            .left = res,
            .kind = bin_postfix.kind,
            .right = bin_postfix.expr,
        };
        res = .{
            .location = res.location.combine(bin_postfix.expr.location),
            .kind = .{ .binary = binary },
        };
    }
    return res;
}

fn parsePar(ctx: *Parser) Parser.Error!Expr {
    const start = Location.get(ctx);
    try ctx.expect(.parl, .quiet);
    var expr: Expr = try .parse(ctx, .loud);
    const end = Location.get(ctx);
    try ctx.expect(.parr, .loud);
    expr.location = start.combine(end);
    return expr;
}

pub fn parse(ctx: *Parser, mode: Parser.Mode) Parser.Error!Expr {
    return parsePrior(ctx, 0, mode);
}

pub fn parseAtom(
    ctx: *Parser,
    mode: Parser.Mode,
) error{ ParseFailed, OutOfMemory }!Expr {
    return ctx.either(.{
        Sizeof.parseExpr,
        Member.parseExpr,
        ArrayExpr.parseExpr,
        Unary.parseExpr,
        Struct.parseExpr,
        Struct.Named.parseExpr,
        parsePar,
        parseLiteral,
    }) catch |err| {
        if (mode == .loud) {
            try ctx.fail("<expr>");
        }
        return err;
    };
}

fn parseLiteral(ctx: *Parser) error{ OutOfMemory, ParseFailed }!Expr {
    const location = Location.get(ctx);
    const kind: Kind = switch (ctx.tokens[ctx.cursor].lexeme) {
        .name => |name| .{ .vari = .{ .name = name } },
        .str => |str| .{ .str = .{ .bare = str } },
        .int => |val| .{ .int = .{ .val = val } },
        .tru => .{ .bool = true },
        .fals => .{ .bool = false },
        .char => |c| .{ .char = c },
        .undef => .{ .undef = .{} },
        .nulll => .{ .nulll = .{} },
        else => return error.ParseFailed,
    };
    ctx.cursor += 1;
    return .{ .location = location, .kind = kind };
}

pub fn genRef(self: Expr, ctx: *Codegen) error{ WriteFailed, OutOfMemory }!Val.Ref {
    switch (self.kind) {
        .i_array => unreachable,
        .member => |member| return member.genRef(ctx),
        .vari => |vari| return vari.genRef(ctx),
        .field => |field| return field.genRef(ctx),
        .elem => |elem| return elem.genRef(ctx),
        .deref => |deref| return deref.genRef(ctx),
        .nulll,
        .subslice,
        .sizeof,
        .call,
        .method,
        .binary,
        .named_struc,
        .int,
        .str,
        .char,
        .undef,
        .bool,
        .struc,
        .array,
        .ptr,
        .neg,
        .notb,
        => {
            const typ_val = try self.gen(ctx);
            return typ_val.toStack(ctx);
        },
    }
}

pub fn gen(self: Expr, ctx: *Codegen) error{ OutOfMemory, WriteFailed }!Val.Typed {
    return switch (self.kind) {
        .nulll => unreachable,
        .i_array => |array| array.gen(ctx),
        .member => |member| member.gen(ctx),
        .method => |method| method.gen(ctx),
        .deref => |deref| deref.gen(ctx),
        .neg => |neg| neg.gen(ctx),
        .notb => |notb| notb.gen(ctx),
        .ptr => |ptr| ptr.gen(ctx),
        .subslice => |subslice| subslice.gen(ctx),
        .sizeof => |sizeof| sizeof.gen(ctx),
        .array => |array| array.gen(ctx),
        .struc => |struc| struc.gen(ctx),
        .int => |int| int.gen(),
        .str => |str| str.gen(ctx),
        .vari => |vari| vari.gen(ctx),
        .char => |char| .{
            .typ = .{ .prime = .u8 },
            .bare = .{ .int = char },
        },
        .bool => |boo| .{
            .typ = .{ .prime = .bool },
            .bare = .{ .int = @intFromBool(boo) },
        },
        .undef => |undef| undef.gen(),
        .call => |call| call.gen(ctx),
        .binary => |binary| binary.gen(ctx),
        .field => |field| field.gen(ctx),
        .named_struc => |struc| struc.bare.gen(ctx),
        .elem => |elem| elem.gen(ctx),
    };
}

pub fn genConst(self: Expr, ctx: *Codegen) error{ OutOfMemory, WriteFailed }!Typ {
    switch (self.kind) {
        .str => |str| return str.genConst(ctx),
        .named_struc => |struc| return struc.bare.genConst(ctx),
        .struc => |struc| return struc.genConst(ctx),
        .array => |array| return array.genConst(ctx),
        else => unreachable,
    }
}

pub fn genInt(self: Expr, ctx: *Codegen) Codegen.Error!u64 {
    switch (self.kind) {
        .field => |field| {
            // it is enum
            const name = field.expr.kind.vari.name;
            return ctx.typ_decls.get(.{ .name = name }).?
                .variants.get(field.vari.name).?;
        },
        .member => |member| {
            // it is enum
            return ctx.typ_decls.get(member.typ.name).?
                .variants.get(member.vari.name).?;
        },
        else => unreachable,
    }
}

fn checkComptime(self: Expr, failer: *Failer) void {
    switch (self.kind) {
        .nulll => unreachable,
        .i_array => unreachable,
        .member => unreachable,
        .str, .bool, .char, .int, .sizeof, .vari, .undef => {},
        .call, .method => failer.fail(self.location, "cannot evaluate at compile time", .{}),
        .deref => |deref| deref.expr.checkComptime(failer),
        .neg => |neg| neg.expr.checkComptime(failer),
        .notb => |notb| notb.expr.checkComptime(failer),
        .ptr => |ptr| ptr.expr.checkComptime(failer),
        .field => |field| field.expr.checkComptime(failer),
        .elem => |elem| {
            elem.expr.checkComptime(failer);
            elem.index.checkComptime(failer);
        },
        .binary => |binary| {
            binary.left.checkComptime(failer);
            binary.right.checkComptime(failer);
        },
        .subslice => |subslice| {
            subslice.expr.checkComptime(failer);
            subslice.start.checkComptime(failer);
            subslice.end.checkComptime(failer);
        },
        .array => |array| for (array.exprs) |expr| {
            expr.checkComptime(failer);
        },
        .named_struc => |named| for (named.bare.fields) |field| {
            field.expr.checkComptime(failer);
        },
        .struc => |struc| for (struc.fields) |field| {
            field.expr.checkComptime(failer);
        },
    }
}

pub fn checkConst(self: *Expr, hint: Expr.Hint, ctx: Check) Check.Error!Typ {
    const info = try self.check(hint, ctx);
    self.checkComptime(&ctx.s.failer);
    return info.typ;
}

pub fn check(self: *Expr, hint: Expr.Hint, ctx: Check) Check.Error!Expr.Info {
    return switch (self.kind) {
        .nulll => |*nulll| nulll.check(hint.typ, self.location, ctx),
        .i_array => |*array| array.check(hint.typ, self.location, ctx),
        .member => |*member| member.check(
            self.location,
            hint.typ,
            if (hint.mutable) .mutable else .constant,
            ctx,
        ),
        .method => |method| method.check(hint.typ, ctx),
        .deref => |deref| deref.check(self.location, ctx),
        .neg => |neg| neg.check(ctx),
        .notb => |notb| notb.check(ctx),
        .ptr => |ptr| ptr.check(hint.typ, ctx),
        .subslice => |subslice| subslice.check(self.location, ctx),
        .sizeof => |*sizeof| sizeof.check(ctx),
        .array => |*array| array.check(hint.typ, ctx),
        .struc => |*struc| struc.check(self.location, hint.typ, ctx),
        .int => |*int| int.check(),
        .str => Str.check(ctx),
        .vari => |*vari| vari.check(
            self.location,
            if (hint.mutable) .mutable else .constant,
            .local,
            ctx,
        ),
        .char => .{
            .typ = .{ .prime = .u8 },
            .mutable = false,
        },
        .bool => .{
            .typ = .{ .prime = .bool },
            .mutable = false,
        },
        .undef => |*undef| undef.check(hint.typ, ctx),
        .call => |call| call.check(hint.typ, ctx),
        .binary => |binary| binary.check(ctx),
        .field => |field| field.check(self.location, hint.mutable, ctx),
        .named_struc => |*struc| struc.check(self.location, ctx),
        .elem => |elem| elem.check(self.location, ctx),
    };
}

pub const Hint = struct {
    typ: Typ = .any,
    mutable: bool = false,
};

pub const Checked = struct {
    info: Info,
    expr: *Expr,
};

pub fn markMutable(self: Expr, ctx: Check) Check.Error!void {
    switch (self.kind) {
        .vari => |vari| try vari.markMutable(ctx),
        else => {},
    }
}
