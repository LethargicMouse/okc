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
const Declare = @import("Declare.zig");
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

pub const ControlFlow = enum(u2) {
    cont,
    brek,
    ret,
    never,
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
    switch (self.kind) {
        .deferr => |deferr| try deferr.check(ctx),
        .swi => |*swi| return swi.check(ctx),
        .for_range => |*forr| return forr.check(ctx),
        .forr => |*forr| return forr.check(ctx),
        .unre => return .never,
        .brek => return brek.check(self.location, ctx),
        .ret => |*ret| {
            try ret.check(self.location, ctx);
            return .ret;
        },
        .expr => |*expr| return expr.check(ctx),
        .declare => |*named| try named.b.check(.{ .b = named.name, .loc = self.location }, ctx),
        .op_assign => |*op_assign| try op_assign.check(ctx),
        .assign => |*assign| try assign.check(ctx),
        .iff => |*iff| return iff.check(ctx),
        .whi => |*whi| return whi.check(ctx),
        .ignore => |*ignore| try ignore.check(self.location, ctx),
    }
    return .cont;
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
