const std = @import("std");
const Writer = std.Io.Writer;

const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Expr = @import("Expr.zig");
const Lexeme = @import("lexeme.zig").Lexeme;
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
const Typ = @import("typ.zig").Typ;
const Val = @import("val.zig").Val;

left: Expr,
kind: Kind,
right: Expr,

pub const Class = enum {
    arith,
    bool,
};

pub const Postfix = struct {
    kind: Kind,
    expr: Expr,

    pub fn parse(prior: u8, ctx: Parse) Parse.Error!Postfix {
        const kind = try Kind.parse(prior, ctx);
        const expr = try Expr.parsePrior(kind.getPrior() + 1, .loud, ctx);
        return .{ .kind = kind, .expr = expr };
    }
};

const Binary = @This();

pub fn check(self: *Binary, ctx: Check) Error!Expr.Info {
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

pub fn gen(self: Binary, ctx: *Codegen) Codegen.Error!Val.Typed {
    const left_ref = try self.left.genRef(ctx);
    const right_ref = try self.right.genRef(ctx);
    var left: Val.Typed = undefined;
    var right: Val.Typed = undefined;
    if (left_ref.inner_typ.isNumber() or left_ref.inner_typ.isBool()) {
        left = try left_ref.loadTypVal(ctx);
        right = try right_ref.loadTypVal(ctx);
    } else {
        left = .{
            .typ = .{ .prime = .i32 },
            .b = .{ .tmp = try left_ref.loadTag(.i32, ctx) },
        };
        right = .{
            .typ = .{ .prime = .i32 },
            .b = .{ .tmp = try right_ref.loadTag(.i32, ctx) },
        };
    }
    const tmp = try Binary.genOnVals(self.kind, left.typ, left.b, right.b, ctx);
    return .{ .typ = self.kind.getRetTyp(left.typ), .b = .{ .tmp = tmp } };
}

pub fn genOnVals(kind: Kind, typ: Typ, a: Val, b: Val, ctx: *Codegen) Codegen.Error!u32 {
    const tmp = ctx.counter.next();
    try ctx.buffer.print(
        ok.gpa,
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

    pub fn parseOpAssign(ctx: Parse) Parse.Error!Kind {
        const res = Binary.Kind.fromLexeme(ctx.tokens[ctx.s.cursor].lexeme) orelse
            return error.ParseFailed;
        if (res.getClass() != .arith) {
            return error.ParseFailed;
        }
        ctx.s.cursor += 1;
        return res;
    }

    pub fn parse(prior: u8, ctx: Parse) Parse.Error!Kind {
        const res = fromLexeme(ctx.tokens[ctx.s.cursor].lexeme) orelse
            return error.ParseFailed;
        if (res.getPrior() < prior) return error.ParseFailed;
        ctx.s.cursor += 1;
        return res;
    }

    pub fn getRetTyp(self: Kind, child_typ: Typ) Typ {
        return switch (self.getClass()) {
            .arith => child_typ,
            .bool => .{ .prime = .bool },
        };
    }

    pub fn format(self: Kind, writer: *Writer) Writer.Error!void {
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

    pub fn getPrior(self: Kind) u8 {
        switch (self) {
            .equ, .neq, .les, .moreq => return 0,
            .orb => return 1,
            .andb => return 2,
            .add, .sub => return 3,
            .mul, .div, .rem => return 4,
        }
    }

    pub fn fromLexeme(lexeme: Lexeme) ?Kind {
        return switch (lexeme) {
            .bangeq => .neq,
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
