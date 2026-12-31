const Assign = @import("Assign.zig");
const Check = @import("Check.zig");
const Codegen = @import("Codegen.zig");
const Declare = @import("Declare.zig");
const Defer = @import("Defer.zig");
const Expr = @import("Expr.zig");
const For = @import("For.zig");
const If = @import("If.zig");
const Location = @import("Location.zig");
const ok = @import("ok.zig");
const Error = ok.Error;
const Parse = @import("Parse.zig");
pub const brek = @import("Stmt/brek.zig");
pub const Ignore = @import("Stmt/Ignore.zig");
pub const OpAssign = @import("Stmt/OpAssign.zig");
pub const Return = @import("Stmt/Return.zig");
pub const Switch = @import("Stmt/Switch.zig");
pub const unre = @import("Stmt/unre.zig");

const Stmt = @This();
location: Location,
kind: Kind,

pub const ExprPostfix = union(enum) {
    assign: Expr,
    none,
    op_assign: Stmt.OpAssign.Postfix,

    pub fn parse(ctx: Parse) Parse.Error!ExprPostfix {
        return Parse.either(.{
            Assign.parsePostfix,
            Stmt.OpAssign.parsePostfix,
        }, ctx) catch .none;
    }
};

pub const Kind = union(enum) {
    assign: Assign,
    brek,
    declare: Declare.Named,
    deferr: Defer,
    expr: Expr,
    forr: For,
    iff: If,
    ignore: Ignore,
    op_assign: OpAssign,
    ret: Return,
    swi: Switch,
    unre,
};

pub const ControlFlow = enum(u2) {
    cont = 0,
    brek = 1,
    ret = 2,
    never = 3,
};

pub fn gen(self: Stmt, ctx: *Codegen) Codegen.Error!void {
    switch (self.kind) {
        .deferr => |deferr| try ctx.defers.append(ok.gpa, deferr.inner),
        .swi => |swi| try swi.gen(ctx),
        .forr => |forr| try forr.gen(ctx),
        .op_assign => |op_assign| try op_assign.gen(ctx),
        .unre => try unre.gen(ctx),
        .ret => |ret| try ret.gen(ctx),
        .expr => |expr| _ = try expr.gen(ctx),
        .declare => |declare| try declare.gen(ctx),
        .assign => |assign| try assign.gen(ctx),
        .iff => |iff| try iff.gen(ctx),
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
        If.parseStmt,
        For.parseStmt,
        Ignore.parseStmt,
        parseExprStmt,
    }, ctx) catch |err| {
        try Parse.fail("<statement>", ctx);
        return err;
    };
}

pub fn check(self: *Stmt, ctx: Check) Error!ControlFlow {
    switch (self.kind) {
        .deferr => |deferr| try deferr.check(ctx),
        .swi => |*swi| return swi.check(ctx),
        .forr => |*forr| return forr.check(ctx),
        .unre => return .never,
        .brek => return brek.check(self.location, ctx),
        .ret => |*ret| {
            try ret.check(self.location, ctx);
            return .ret;
        },
        .expr => |*expr| return expr.checkStmt(ctx),
        .declare => |*named| try named.b
            .checkAndReg(.{ .b = named.name, .loc = self.location }, ctx),
        .op_assign => |*op_assign| try op_assign.check(ctx),
        .assign => |*assign| try assign.check(ctx),
        .iff => |*iff| return iff.check(ctx),
        .ignore => |*ignore| try ignore.check(self.location, ctx),
    }
    return .cont;
}

pub fn parseExprStmt(ctx: Parse) Parse.Error!Stmt {
    const expr = try Expr.parse(.quiet, ctx);
    const postfix = try ExprPostfix.parse(ctx);
    try Parse.expect(.semi, .loud, ctx);
    switch (postfix) {
        .none => return .{
            .location = expr.location,
            .kind = .{ .expr = expr },
        },
        .assign => |right| {
            return .{
                .location = expr.location.combine(right.location),
                .kind = .{ .assign = .{
                    .left = expr,
                    .expr = right,
                } },
            };
        },
        .op_assign => |op_assign| {
            const location = expr.location.combine(op_assign.expr.location);
            return .{
                .location = location,
                .kind = .{ .op_assign = .{
                    .left = expr,
                    .kind = op_assign.kind,
                    .right = op_assign.expr,
                } },
            };
        },
    }
}
