const std = @import("std");
const log = std.log;
const Allocator = std.mem.Allocator;

const Array = @import("Array.zig");
const Binary = @import("Binary.zig");
const BitNot = @import("BitNot.zig");
const Call = @import("Call.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Constructor = @import("Constructor.zig");
const Deref = @import("Deref.zig");
const Failer = @import("Failer.zig");
const Field = @import("Field.zig");
const Int = @import("Int.zig");
const Lexeme = @import("lexeme.zig").Lexeme;
const Location = @import("Location.zig");
const Member = @import("Member.zig");
const Method = @import("Method.zig");
const Negate = @import("Negate.zig");
pub const None = @import("None.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Ptr = @import("Ptr.zig");
const Ref = @import("Ref.zig");
const Sizeof = @import("Sizeof.zig");
const Stmt = @import("Stmt.zig");
const Str = @import("Str.zig");
const Subscript = @import("Subscript.zig");
const Subslice = @import("Subslice.zig");
const Typ = @import("typ.zig").Typ;
const Undef = @import("Undef.zig");
const Val = @import("val.zig").Val;

location: Location,
kind: Kind,

pub const Unary = enum {
    deref,
    neg,
    notb,
    ptr,

    pub fn parseExpr(ctx: Parse) Parse.Error!Expr {
        const start = Location.get(ctx);
        const unary: Expr.Unary = try .parse(ctx);
        const expr: Expr = try .parsePosted(.loud, ctx);
        return .{
            .location = start.combine(expr.location),
            .kind = try .makeUnary(unary, expr),
        };
    }

    fn parse(ctx: Parse) Parse.Error!Unary {
        ctx.s.cursor += 1;
        return fromLexeme(ctx.tokens[ctx.s.cursor - 1].lexeme) orelse error.ParseFailed;
    }

    fn fromLexeme(lexeme: Lexeme) ?Unary {
        return switch (lexeme) {
            .amp => .ptr,
            .star => .deref,
            .tild => .notb,
            .minus => .neg,
            else => null,
        };
    }
};

pub const Info = struct {
    typ: Typ,
    mutable: bool,
};

pub const Postfix = struct {
    kind: Postfix.Kind,
    location: Location,

    const Kind = union(enum) {
        call: Call,
        elem: Expr,
        field: Ref,
        method: Method.Postfix,
        subslice: Subslice.Postfix,
    };

    pub fn parse(ctx: Parse) Parse.Error!Postfix {
        return Parse.either(.{
            Method.parsePostfix,
            Call.parsePostfix,
            Field.Ref.parsePostfix,
            Subslice.parsePostfix,
            Subscript.parsePostfix,
        }, ctx);
    }
};
pub const Kind = union(enum) {
    array: Array,
    binary: *Binary,
    bool: bool,
    call: *Call.Simple,
    char: u8,
    constr: Constructor,
    deref: *Deref,
    elem: *Subscript,
    field: *Field.Ref,
    i_array: Array.Indexed,
    int: Int,
    member: Member,
    method: *Method,
    named_constr: Constructor.Named,
    neg: *Negate,
    none: None,
    notb: *BitNot,
    ptr: *Ptr,
    ref: Ref,
    sizeof: Sizeof,
    str: Str,
    subslice: *Subslice,
    undef: Undef,

    pub fn makeUnary(unary: Unary, expr: Expr) Allocator.Error!Kind {
        switch (unary) {
            .deref => {
                const deref = try ok.arena.allocator().create(Deref);
                deref.* = .{ .expr = expr };
                return .{ .deref = deref };
            },
            .neg => {
                const neg = try ok.arena.allocator().create(Negate);
                neg.* = .{ .expr = expr };
                return .{ .neg = neg };
            },
            .ptr => {
                const ptr = try ok.arena.allocator().create(Ptr);
                ptr.* = .{ .expr = expr };
                return .{ .ptr = ptr };
            },
            .notb => {
                const notb = try ok.arena.allocator().create(BitNot);
                notb.* = .{ .expr = expr };
                return .{ .notb = notb };
            },
        }
    }
};

const Expr = @This();

pub fn parsePosted(mode: Parse.Mode, ctx: Parse) Parse.Error!Expr {
    var res = try parseAtom(mode, ctx);
    while (try Parse.maybe(Postfix.parse, .{}, ctx)) |postfix| {
        switch (postfix.kind) {
            .method => |method_postfix| {
                const method = try ok.arena.allocator().create(Method);
                method.* = .{
                    .expr = res,
                    .ref = method_postfix.ref,
                    .call = method_postfix.call,
                    .name_location = method_postfix.name_location,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .method = method },
                };
            },
            .call => |call| {
                const call_expr = try ok.arena.allocator().create(Call.Simple);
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
                const field = try ok.arena.allocator().create(Field.Ref);
                field.* = .{
                    .expr = res,
                    .ref = name,
                };
                res = .{
                    .location = res.location.combine(postfix.location),
                    .kind = .{ .field = field },
                };
            },
            .elem => |index| {
                const elem = try ok.arena.allocator().create(Subscript);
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
                const subslice = try ok.arena.allocator().create(Subslice);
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

pub fn parsePrior(prior: u8, mode: Parse.Mode, ctx: Parse) Parse.Error!Expr {
    var res = try parsePosted(mode, ctx);
    while (try Parse.maybe(Binary.Postfix.parse, .{prior}, ctx)) |bin_postfix| {
        const binary = try ok.arena.allocator().create(Binary);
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

fn parsePar(ctx: Parse) Parse.Error!Expr {
    const start = Location.get(ctx);
    try Parse.expect(.parl, .quiet, ctx);
    var expr: Expr = try .parse(.loud, ctx);
    const end = Location.get(ctx);
    try Parse.expect(.parr, .loud, ctx);
    expr.location = start.combine(end);
    return expr;
}

pub fn parse(mode: Parse.Mode, ctx: Parse) Parse.Error!Expr {
    return parsePrior(0, mode, ctx);
}

pub fn parseAtom(mode: Parse.Mode, ctx: Parse) Parse.Error!Expr {
    return Parse.either(.{
        Sizeof.parseExpr,
        Member.parseExpr,
        Array.parseExpr,
        Unary.parseExpr,
        Constructor.parseExpr,
        Constructor.Named.parseExpr,
        parsePar,
        parseLiteral,
    }, ctx) catch |err| {
        if (mode == .loud) {
            try Parse.fail("<expr>", ctx);
        }
        return err;
    };
}

fn parseLiteral(ctx: Parse) Parse.Error!Expr {
    const location = Location.get(ctx);
    const kind: Kind = switch (ctx.tokens[ctx.s.cursor].lexeme) {
        .name => |name| .{ .ref = .{ .name = name } },
        .str => |str| .{ .str = .{ .b = str } },
        .int => |val| .{ .int = .{ .val = val } },
        .tru => .{ .bool = true },
        .fals => .{ .bool = false },
        .char => |c| .{ .char = c },
        .undef => .{ .undef = .{} },
        .none => .{ .none = .{} },
        else => return error.ParseFailed,
    };
    ctx.s.cursor += 1;
    return .{ .location = location, .kind = kind };
}

pub fn genRef(self: Expr, ctx: *Codegen) Codegen.Error!Val.Ref {
    switch (self.kind) {
        .i_array => unreachable,
        .member => |member| return member.genRef(ctx),
        .ref => |vari| return vari.genRef(ctx),
        .field => |field| return field.genRef(ctx),
        .elem => |elem| return elem.genRef(ctx),
        .deref => |deref| return deref.genRef(ctx),
        .none,
        .subslice,
        .sizeof,
        .call,
        .method,
        .binary,
        .named_constr,
        .int,
        .str,
        .char,
        .undef,
        .bool,
        .constr,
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

pub fn gen(self: Expr, ctx: *Codegen) Codegen.Error!Val.Typed {
    return switch (self.kind) {
        .none => |none| none.gen(ctx),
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
        .constr => |constr| constr.gen(ctx),
        .int => |int| int.gen(),
        .str => |str| str.gen(ctx),
        .ref => |vari| vari.gen(ctx),
        .char => |char| .{
            .typ = .{ .prime = .u8 },
            .b = .{ .int = char },
        },
        .bool => |boo| .{
            .typ = .{ .prime = .bool },
            .b = .{ .int = @intFromBool(boo) },
        },
        .undef => |undef| undef.gen(),
        .call => |call| call.gen(ctx),
        .binary => |binary| binary.gen(ctx),
        .field => |field| field.gen(ctx),
        .named_constr => |constr| constr.bare.gen(ctx),
        .elem => |elem| elem.gen(ctx),
    };
}

pub fn genConst(self: Expr, ctx: *Codegen) Codegen.Error!Typ {
    switch (self.kind) {
        .str => |str| return str.genConst(ctx),
        .named_constr => |constr| return constr.bare.genConst(ctx),
        .constr => |constr| return constr.genConst(ctx),
        .array => |array| return array.genConst(ctx),
        else => unreachable,
    }
}

pub fn getTag(self: Expr, ctx: *Codegen) Codegen.Error!u64 {
    switch (self.kind) {
        .field => |field| {
            const val = try field.expr.gen(ctx);
            // it is enum
            return ctx.typ_decls.get(val.typ.typ.?.id).?
                .b.vmap.get(field.ref.name).?;
        },
        .member => |member| {
            // it is enum
            return ctx.typ_decls.get(member.typ.id).?
                .b.vmap.get(member.vari.name).?;
        },
        else => unreachable,
    }
}

pub fn ensureComptime(self: Expr, failer: *Failer) void {
    switch (self.kind) {
        .none => unreachable,
        .i_array => unreachable,
        .member => unreachable,
        .str, .bool, .char, .int, .sizeof, .ref, .undef => {},
        .call, .method => failer.fail(self.location, "cannot evaluate at compile time", .{}),
        .deref => |deref| deref.expr.ensureComptime(failer),
        .neg => |neg| neg.expr.ensureComptime(failer),
        .notb => |notb| notb.expr.ensureComptime(failer),
        .ptr => |ptr| ptr.expr.ensureComptime(failer),
        .field => |field| field.expr.ensureComptime(failer),
        .elem => |elem| {
            elem.expr.ensureComptime(failer);
            elem.index.ensureComptime(failer);
        },
        .binary => |binary| {
            binary.left.ensureComptime(failer);
            binary.right.ensureComptime(failer);
        },
        .subslice => |subslice| {
            subslice.expr.ensureComptime(failer);
            subslice.start.ensureComptime(failer);
            subslice.end.ensureComptime(failer);
        },
        .array => |array| for (array.exprs) |expr| {
            expr.ensureComptime(failer);
        },
        .named_constr => |named| for (named.bare.fields) |field| {
            field.expr.ensureComptime(failer);
        },
        .constr => |constr| for (constr.fields) |field| {
            field.expr.ensureComptime(failer);
        },
    }
}

pub fn checkComptime(self: *Expr, hint: Expr.Hint, ctx: Check) Error!Typ {
    const info = try self.check(hint, ctx);
    self.ensureComptime(&ctx.s.failer);
    return info.typ;
}

pub fn check(self: *Expr, hint: Expr.Hint, ctx: Check) Error!Expr.Info {
    return switch (self.kind) {
        .none => |*none| none.check(),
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
        .constr => |*constr| constr.check(self.location, hint.typ, ctx),
        .int => |*int| int.check(),
        .str => |*str| str.check(self.location, ctx),
        .ref => |*vari| vari.check(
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
        .undef => |*undef| undef.check(hint.typ),
        .call => |call| call.check(hint.typ, ctx),
        .binary => |binary| binary.check(ctx),
        .field => |field| field.check(self.location, hint.mutable, ctx),
        .named_constr => |*constr| constr.check(self.location, ctx),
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

pub fn markMutable(self: Expr, ctx: Check) Error!void {
    switch (self.kind) {
        .ref => |vari| try vari.markMutable(ctx),
        else => {},
    }
}

pub fn checkStmt(self: *Expr, ctx: Check) Error!Stmt.ControlFlow {
    const info = try self.check(.{}, ctx);
    const typ = info.typ.unify(.{ .prime = .void }, self.location, &ctx.s.failer);
    log.debug("stmt expr: {f}", .{typ});
    return if (typ == .never) .never else .cont;
}
