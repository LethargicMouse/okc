const Block = @import("Block.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const CondBlock = @import("CondBlock.zig");
const For = @import("For.zig");
const Location = @import("Location.zig");
const main = @import("main.zig");
const Parse = @import("Parse.zig");
pub const Assign = @import("Stmt/Assign.zig");
pub const brek = @import("Stmt/brek.zig");
pub const Declare = @import("Stmt/Declare.zig");
pub const Defer = @import("Stmt/Defer.zig");
pub const Expr = @import("Stmt/Expr.zig");
pub const ForRange = @import("Stmt/ForRange.zig");
pub const Iff = @import("Stmt/Iff.zig");
pub const Ignore = @import("Stmt/Ignore.zig");
pub const OpAssign = @import("Stmt/OpAssign.zig");
pub const Return = @import("Stmt/Return.zig");
pub const Switch = @import("Stmt/Switch.zig");
pub const unre = @import("Stmt/unre.zig");
const While = @import("While.zig");

location: Location,
kind: Kind,

// numbered to enable `<`
pub const ControlFlow = enum(u2) {
    cont = 0,
    brek = 1,
    ret = 2,
    never = 3,
};

const Stmt = @This();

pub fn gen(self: Stmt, ctx: *Codegen) Codegen.Error!void {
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

pub fn parse(ctx: Parse) Parse.Error!Stmt {
    return Parse.either(.{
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
    }, ctx) catch |err| {
        try Parse.fail("<statement>", ctx);
        return err;
    };
}

pub fn check(self: *Stmt, ctx: Check) main.Error!ControlFlow {
    return switch (self.kind) {
        .deferr => |deferr| try deferr.check(ctx),
        .swi => |*swi| swi.check(ctx),
        .for_range => |*forr| forr.check(ctx),
        .forr => |*forr| forr.check(ctx),
        .unre => .never,
        .brek => brek.check(self.location, ctx),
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
