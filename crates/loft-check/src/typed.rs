//! The checked program: the source AST plus what checking decided about each expression.
//!
//! Checking is the one place that resolves a name, a member or a call. It records the decision here by expression ID.
//! Evaluation, WGSL emission and library pass instantiation read it back through [`Typed::op`], one exhaustive view.
//! They never re-resolve `callee.name` or re-test shadowing. Design: `agent_notes/2026-11-20_v1/design/metaengine.md`
//! §2. Interface frozen for the slices in §5.1.
use crate::world::WorldCall;
use loft_builtins::Builtin;
use loft_parse::ast::{Arg, BinOp, Expr, ExprBlock, ExprKind, Ident, NumSuffix, Ty, TyExpr, UnOp};

/// What a `Name` expression refers to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NameRef {
    /// A `let`/`var`, a parameter, a loop variable or a map name in scope.
    Local,
    /// `time`: the frame clock, or the tick clock inside motion code.
    Time,
    /// A scene `param`, by its slot in the parameter block.
    Param(u32),
    /// A `const`. A runtime constant is computed once by a generated function.
    Const { runtime: bool },
    /// A world: 0 is `SceneWorld`, n is the n-th declared `world`.
    World(u32),
    /// A function used as a value: a schedule argument such as `light: sun_sky`.
    Fn,
    /// A kind used as a value: `for k in Drawables` binds one, `K.hit(...)` calls its adapter.
    Kind,
    /// The baked texture operand of `sample`/`sample_lod`.
    Bake,
    /// The baked scan operand of `sample_c2`/`loft_dsample`.
    Scan,
    /// The reason operand of `unknown(...)`.
    Reason,
    /// The event tag operand of `emit_event(...)`.
    EventTag,
}

/// What a `Member` expression reads.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MemberRef {
    /// A struct or row field, a swizzle, or a part of a frame or point.
    Field,
    /// `m.cell` of a mirror map `m`.
    MapCell,
    /// `m.to_parent` or `m.from_parent` of a map `m`, applied with `*`.
    MapSide { to_parent: bool },
    /// A kernel table field declared atomic: the read is an atomic load.
    AtomicLoad,
}

/// What a `Call` invokes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Callee {
    /// A catalog builtin that no authored function shadows.
    Builtin(Builtin),
    /// An authored function, lobe or generated derivative, named by the call.
    Fn,
    /// A world query (`trace`, `visible`, `material`, `light`, `pick_light`, `sky`, `medium`).
    World,
    /// A compiler intrinsic outside the pure catalog.
    Intrinsic(Intrinsic),
}

/// Calls with effects or stage-specific meaning, which the builtin catalog leaves to their own dispatch.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Intrinsic {
    AtomicAdd,
    EmitEvent,
    WorkgroupBarrier,
    SubgroupAdd,
    GlobalId,
    InscatterJoint,
}

/// The decision recorded for one expression.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Resolved {
    /// The syntax is the meaning: literals, operators, `if`, constructors, indexing and blocks.
    Syntax,
    Name(NameRef),
    Member(MemberRef),
    Call(Callee),
}

/// One expression, with its syntax and its resolution paired. Each consumer matches this once.
#[derive(Clone, Debug)]
pub enum Op<'a> {
    Num { value: f64, suffix: NumSuffix, text: &'a str, float: bool },
    Bool(bool),
    /// A stage-0 string literal.
    Str(&'a str),
    Local(&'a str),
    Time,
    Param(u32),
    Const { name: &'a str, runtime: bool },
    WorldName(u32),
    FnValue(&'a str),
    KindRef(&'a str),
    Bake(&'a str),
    Scan(&'a str),
    Reason(&'a str),
    EventTag(&'a str),
    Field(&'a Expr, &'a Ident),
    MapCell { map: &'a str },
    MapSide { map: &'a str, to_parent: bool },
    AtomicLoad(&'a Expr, &'a Ident),
    Index(&'a Expr, &'a Expr),
    Unary(UnOp, &'a Expr),
    Binary(BinOp, &'a Expr, &'a Expr),
    If { condition: &'a Expr, then: &'a ExprBlock, otherwise: &'a ExprBlock },
    Ctor { ty: &'a TyExpr, args: &'a [Arg] },
    Builtin(Builtin, &'a [Arg]),
    Call(&'a Ident, &'a [Arg]),
    Query(WorldCall<&'a Expr>),
    Intrinsic(Intrinsic, &'a [Arg]),
    Unproved { step_scale: &'a Expr, body: &'a ExprBlock },
    FiniteDiff { function: &'a Ident, parameter: &'a Ident, args: &'a [Arg] },
}

/// Types and resolutions by `Expr::id`.
#[derive(Clone, Debug, Default)]
pub struct Typed {
    pub types: Vec<Ty>,
    pub resolved: Vec<Resolved>,
}

impl Typed {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn ty(&self, e: &Expr) -> &Ty {
        self.types.get(e.id as usize).unwrap_or_else(|| unchecked(e))
    }

    pub fn set_ty(&mut self, e: &Expr, ty: Ty) {
        self.grow(e);
        self.types[e.id as usize] = ty;
    }

    pub fn resolve(&mut self, e: &Expr, r: Resolved) {
        self.grow(e);
        self.resolved[e.id as usize] = r;
    }

    pub fn resolved(&self, e: &Expr) -> Resolved {
        self.resolved.get(e.id as usize).copied().unwrap_or(Resolved::Syntax)
    }

    fn grow(&mut self, e: &Expr) {
        let n = e.id as usize + 1;
        if self.types.len() < n {
            self.types.resize(n, Ty::Void);
        }
        if self.resolved.len() < n {
            self.resolved.resize(n, Resolved::Syntax);
        }
    }

    /// Pair the expression's syntax with its recorded resolution.
    /// A pairing that checking never produces is a checker bug, reported with the expression's span.
    pub fn op<'a>(&self, e: &'a Expr) -> Op<'a> {
        let r = self.resolved(e);
        match &e.kind {
            ExprKind::Num { value, suffix, text, float } => {
                syntax(e, r, Op::Num { value: *value, suffix: *suffix, text, float: *float })
            }
            ExprKind::Bool(b) => syntax(e, r, Op::Bool(*b)),
            ExprKind::String(s) => syntax(e, r, Op::Str(s)),
            ExprKind::Index(a, i) => syntax(e, r, Op::Index(a, i)),
            ExprKind::Unary(op, x) => syntax(e, r, Op::Unary(*op, x)),
            ExprKind::Binary(op, a, b) => syntax(e, r, Op::Binary(*op, a, b)),
            ExprKind::If { condition, then, otherwise } => syntax(e, r, Op::If { condition, then, otherwise }),
            ExprKind::Ctor { ty, args } => syntax(e, r, Op::Ctor { ty, args }),
            ExprKind::Unproved { step_scale, body } => syntax(e, r, Op::Unproved { step_scale, body }),
            ExprKind::FiniteDiff { function, parameter, args } => {
                syntax(e, r, Op::FiniteDiff { function, parameter, args })
            }
            ExprKind::Name(n) => {
                let Resolved::Name(name) = r else { mismatch(e, r) };
                match name {
                    NameRef::Local => Op::Local(n),
                    NameRef::Time => Op::Time,
                    NameRef::Param(slot) => Op::Param(slot),
                    NameRef::Const { runtime } => Op::Const { name: n, runtime },
                    NameRef::World(i) => Op::WorldName(i),
                    NameRef::Fn => Op::FnValue(n),
                    NameRef::Kind => Op::KindRef(n),
                    NameRef::Bake => Op::Bake(n),
                    NameRef::Scan => Op::Scan(n),
                    NameRef::Reason => Op::Reason(n),
                    NameRef::EventTag => Op::EventTag(n),
                }
            }
            ExprKind::Member(base, m) => {
                let Resolved::Member(member) = r else { mismatch(e, r) };
                match member {
                    MemberRef::Field => Op::Field(base, m),
                    MemberRef::AtomicLoad => Op::AtomicLoad(base, m),
                    MemberRef::MapCell => Op::MapCell { map: map_name(e, r, base) },
                    MemberRef::MapSide { to_parent } => Op::MapSide { map: map_name(e, r, base), to_parent },
                }
            }
            ExprKind::Call { callee, args } => {
                let Resolved::Call(call) = r else { mismatch(e, r) };
                match call {
                    Callee::Builtin(b) => Op::Builtin(b, args),
                    Callee::Fn => Op::Call(callee, args),
                    Callee::Intrinsic(i) => Op::Intrinsic(i, args),
                    Callee::World => {
                        let operands = args.iter().map(|a| &a.value).collect::<Vec<_>>();
                        match WorldCall::resolve(&callee.name, &operands, e.span) {
                            Ok(Some(query)) => Op::Query(query),
                            Ok(None) | Err(_) => mismatch(e, r),
                        }
                    }
                }
            }
        }
    }
}

fn syntax<'a>(e: &Expr, r: Resolved, op: Op<'a>) -> Op<'a> {
    if r != Resolved::Syntax {
        mismatch(e, r)
    }
    op
}

fn map_name<'a>(e: &Expr, r: Resolved, base: &'a Expr) -> &'a str {
    let ExprKind::Name(n) = &base.kind else { mismatch(e, r) };
    n
}

fn mismatch(e: &Expr, r: Resolved) -> ! {
    panic!("checker bug: expression {} at {:?} was resolved as {r:?}, which its syntax cannot take", e.id, e.span)
}

fn unchecked(e: &Expr) -> ! {
    panic!("checker bug: expression {} at {:?} has no type", e.id, e.span)
}
