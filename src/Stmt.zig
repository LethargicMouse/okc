const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Location = @import("Location.zig");
const Parser = @import("Parser.zig");

location: Location,
kind: Kind,

pub const Assign = @import("Stmt/Assign.zig");
pub const Block = @import("Stmt/Block.zig");
pub const Branch = @import("Stmt/Branch.zig");
pub const brek = @import("Stmt/brek.zig");
pub const Declare = @import("Stmt/Declare.zig");
pub const Defer = @import("Stmt/Defer.zig");
pub const Expr = @import("Stmt/Expr.zig");
pub const For = @import("Stmt/For.zig");
pub const ForRange = @import("Stmt/ForRange.zig");
pub const Iff = @import("Stmt/Iff.zig");
pub const Ignore = @import("Stmt/Ignore.zig");
pub const OpAssign = @import("Stmt/OpAssign.zig");
pub const Return = @import("Stmt/Return.zig");
pub const Switch = @import("Stmt/Switch.zig");
pub const unre = @import("Stmt/unre.zig");
pub const While = @import("Stmt/While.zig");

// numbered to enable `<`
pub const ControlFlow = enum(u2) {
    cont = 0,
    brek = 1,
    ret = 2,
    never = 3,
};

pub fn gen(self: @This(), ctx: *Codegen) error{ WriteFailed, OutOfMemory }!void {
    switch (self.kind) {
        .deferr => |deferr| try ctx.defers.append(ctx.gpa, deferr.inner),
        .swi => |swi| try swi.gen(ctx),
        .for_range => |forr| try forr.gen(ctx),
        .forr => |forr| try forr.gen(ctx),
        .op_assign => |op_assign| try op_assign.gen(ctx),
        .unre => try unre.gen(ctx),
        .ret => |ret| try ret.gen(ctx),
        .expr => |expr| _ = try expr.expr.gen(ctx),
        .declare => |declare| try declare.gen(ctx),
        .assign => |assign| try assign.gen(ctx),
        .iff => |iff| try iff.gen(ctx),
        .whi => |whi| try whi.gen(ctx),
        .ignore => |ignore| _ = try ignore.expr.gen(ctx),
        .brek => try brek.gen(ctx),
    }
}

pub fn parse(ctx: *Parser) error{ OutOfMemory, ParseFailed }!@This() {
    return ctx.either(.{
        Defer.parseStmt,
        Switch.parseStmt,
        unre.parseStmt,
        brek.parseStmt,
        Return.parseStmt,
        Declare.parseStmt,
        Iff.parseStmt,
        For.parseStmt,
        While.parseStmt,
        Ignore.parseStmt,
        Expr.parseStmt,
    }) catch |err| {
        try ctx.fail("<statement>");
        return err;
    };
}

pub fn check(self: *@This(), ctx: Check.Fun) Check.Error!ControlFlow {
    return switch (self.kind) {
        .deferr => |deferr| try deferr.check(ctx),
        .swi => |*swi| swi.check(ctx),
        .for_range => |*forr| forr.check(ctx),
        .forr => |*forr| forr.check(ctx),
        .unre => .never,
        .brek => brek.check(self.location, ctx.global()),
        .ret => |*ret| ret.check(self.location, ctx),
        .expr => |*expr| expr.check(ctx),
        .declare => |*named| named.check(self.location, ctx),
        .op_assign => |*op_assign| op_assign.check(ctx),
        .assign => |*assign| assign.check(ctx),
        .iff => |*iff| iff.check(ctx),
        .whi => |*whi| whi.check(ctx),
        .ignore => |*ignore| ignore.check(self.location, ctx),
    };
}

pub const Kind = union(enum) {
    assign: Assign,
    brek,
    declare: Declare.Named,
    deferr: Defer,
    expr: Expr,
    for_range: ForRange,
    forr: For,
    iff: Iff,
    ignore: Ignore,
    op_assign: OpAssign,
    ret: Return,
    swi: Switch,
    unre,
    whi: While,
};
