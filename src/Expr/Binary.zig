const std = @import("std");

const Check = @import("../Check.zig");
const Codegen = @import("../Codegen.zig");
const Expr = @import("../Expr.zig");
const Failer = @import("../Failer.zig");
const Item = @import("../Item.zig");
const Lexeme = @import("../lexeme.zig").Lexeme;
const Location = @import("../Location.zig");
const Module = @import("../Module.zig");
const Parser = @import("../Parser.zig");
const Stmt = @import("../Stmt.zig");
const Typ = @import("../typ.zig").Typ;
const Val = @import("../val.zig").Val;

left: Expr,
kind: Kind,
right: Expr,

pub fn check(self: *@This(), ctx: Check.Fun) !Expr.Info {
    var left = try self.left.check(.{}, ctx);
    if (self.kind.getClass() == .arith and !left.typ.isNumber()) {
        ctx.s.failer.wrongTyp(self.left.location, .int, left.typ);
        left.typ = .err;
    }
    const right = try self.right.check(.{ .typ = left.typ }, ctx);
    const unityp = right.typ.unify(left.typ, self.right.location, &ctx.s.failer);
    const typ = switch (self.kind.getClass()) {
        .arith => unityp,
        .bool => Typ{ .prime = .bool },
    };
    return .{
        .typ = typ,
        .mutable = false,
    };
}

pub fn gen(self: @This(), ctx: *Codegen) !Val.Typed {
    const left_ref = try self.left.genRef(ctx);
    const right_ref = try self.right.genRef(ctx);
    var left: Val.Typed = undefined;
    var right: Val.Typed = undefined;
    if (left_ref.inner_typ.isNumber()) {
        left = try left_ref.loadTypVal(ctx);
        right = try right_ref.loadTypVal(ctx);
    } else {
        left = .{
            .typ = .{ .prime = .i32 },
            .bare = .{ .tmp = try left_ref.loadTag(ctx) },
        };
        right = .{
            .typ = .{ .prime = .i32 },
            .bare = .{ .tmp = try right_ref.loadTag(ctx) },
        };
    }
    const tmp = try Expr.Binary.genOnVals(self.kind, left.typ, left.bare, right.bare, ctx);
    return .{
        .typ = self.kind.getRetTyp(left.typ),
        .bare = .{ .tmp = tmp },
    };
}

pub fn genOnVals(kind: Kind, typ: Typ, a: Val, b: Val, ctx: *Codegen) !u32 {
    const tmp = ctx.counter.next();
    try ctx.buffer.print(
        ctx.gpa,
        "\n  %t{} = {f} {f} {f}, {f}",
        .{ tmp, kind, Typ.LLPrinter{ .typ = typ }, a, b },
    );
    return tmp;
}

pub const Kind = enum {
    add,
    andb,
    div,
    equ,
    les,
    moreq,
    mul,
    neq,

    orb,
    rem,
    sub,

    pub fn parseOpAssign(ctx: *Parser) !@This() {
        const res = Expr.Binary.Kind.fromLexeme(ctx.tokens[ctx.cursor].lexeme) orelse
            return error.ParseFailed;
        if (res.getClass() != .arith) {
            return error.ParseFailed;
        }
        ctx.cursor += 1;
        return res;
    }

    pub fn parse(ctx: *Parser, prior: u8) ?@This() {
        const res = Expr.Binary.Kind.fromLexeme(ctx.tokens[ctx.cursor].lexeme) orelse
            return null;
        if (res.getPrior() < prior) {
            return null;
        }
        ctx.cursor += 1;
        return res;
    }

    pub fn getRetTyp(self: @This(), child_typ: Typ) Typ {
        return switch (self.getClass()) {
            .arith => child_typ,
            .bool => .{ .prime = .bool },
        };
    }

    pub fn format(self: @This(), writer: *std.Io.Writer) !void {
        const str = switch (self) {
            .moreq => "icmp sge",
            .orb => "or",
            .andb => "and",
            .add => "add",
            .sub => "sub",
            .mul => "mul",
            .div => "sdiv",
            .rem => "srem",
            .equ => "icmp eq",
            .les => "icmp slt",
            .neq => "icmp ne",
        };
        try writer.writeAll(str);
    }

    pub fn getPrior(kind: Kind) u8 {
        switch (kind) {
            .equ, .neq, .les, .moreq => return 0,
            .orb => return 1,
            .andb => return 2,
            .add, .sub => return 3,
            .mul, .div, .rem => return 4,
        }
    }

    pub fn fromLexeme(lexeme: Lexeme) ?Kind {
        return switch (lexeme) {
            .pipe => .orb,
            .amp => .andb,
            .equ2 => .equ,
            .plus => .add,
            .minus => .sub,
            .star => .mul,
            .slash => .div,
            .les => .les,
            .rem => .rem,
            .moreq => .moreq,
            else => null,
        };
    }

    pub fn getClass(kind: Kind) Class {
        return switch (kind) {
            .orb, .andb, .add, .sub, .mul, .div, .rem => .arith,
            .equ, .neq, .les, .moreq => .bool,
        };
    }
};

pub const Class = enum {
    arith,
    bool,
};

pub const Postfix = struct {
    kind: Kind,
    expr: Expr,

    pub fn parse(ctx: *Parser, prior: u8) !?@This() {
        const cursor_before = ctx.cursor;
        const kind = Kind.parse(ctx, prior) orelse return null;
        const expr = Expr.parsePrior(ctx, kind.getPrior() + 1, .loud) catch |err| switch (err) {
            error.ParseFailed => {
                ctx.cursor = cursor_before;
                return null;
            },
            error.OutOfMemory => return error.OutOfMemory,
        };
        return .{
            .kind = kind,
            .expr = expr,
        };
    }
};
