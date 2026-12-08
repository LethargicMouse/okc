const Expr = @import("../Expr.zig");
const Location = @import("../Location.zig");
const Parser = @import("../Parser.zig");

kind: Kind,
location: Location,

const Postfix = @This();

const Kind = union(enum) {
    call: Expr.Call.Postfix,
    elem: Expr,
    field: Expr.Var,
    method: Expr.Method.Postfix,
    subslice: Expr.Subslice.Postfix,
};

pub fn parse(ctx: *Parser) Parser.Error!Postfix {
    return ctx.either(.{
        Expr.Method.parsePostfix,
        Expr.Call.parsePostfix,
        Expr.Field.parsePostfix,
        Expr.Subslice.parsePostfix,
        Expr.Elem.parsePostfix,
    });
}
