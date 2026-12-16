use super::types::H;
use loft_ir::Span;
use loft_parse::ast::BinOp;
use naga::{
    BinaryOperator as B, Block, Expression as X, Function, FunctionArgument, GlobalVariable, Handle,
    Literal, LocalVariable, MathFunction, RelationalFunction, ScalarKind, Span as IrSpan,
    Statement as S, SwizzleComponent as C, UnaryOperator, VectorSize,
};

pub(super) type E = Handle<X>;

/// Parsed WGSL uses byte offsets up to the last function boundary. Synthetic
/// ranges for the typed expressions follow, so the two origins never alias.
#[derive(Debug, Default)]
pub struct SpanTable { islands: Vec<(usize, Span)>, typed: Vec<Span> }

impl SpanTable {
    pub(super) fn island(&mut self, end: usize, at: Span) { self.islands.push((end, at)); }
    fn base(&self) -> usize { self.islands.last().map_or(0, |&(end, _)| end) }
    pub fn origin(&self, span: IrSpan) -> Option<Span> {
        let start = span.to_range()?.start;
        if let Some(index) = start.checked_sub(self.base()) { return self.typed.get(index).copied(); }
        let index = self.islands.partition_point(|&(end, _)| end <= start);
        Some(self.islands[index].1).filter(|s| *s != Span::NONE)
    }
    pub(super) fn record(&mut self, source: Span) -> IrSpan {
        if source == Span::NONE { return IrSpan::UNDEFINED; }
        let start = (self.base() + self.typed.len()) as u32;
        self.typed.push(source);
        IrSpan::new(start, start + 1)
    }
}

#[derive(Clone, Copy)]
pub(super) enum MapStage { Mirror(E), Translate(E), Rotate(usize, E) }
pub(super) enum Local { Value(E), Var(Handle<LocalVariable>), Global(Handle<GlobalVariable>), Map(E, Vec<MapStage>) }

pub(super) struct FnBuilder {
    pub function: Function,
    pub span: IrSpan,
    pub locals: Vec<(String, Local)>,
    pub column: Option<(u32, E)>,
    block_stack: Vec<(Block, usize)>,
    emit_start: Option<usize>,
}

impl FnBuilder {
    pub fn new(name: String, span: IrSpan) -> Self {
        Self {
            function: Function { name: Some(name), ..Function::default() }, span,
            locals: Vec::new(), column: None, block_stack: vec![(Block::new(), 0)], emit_start: None,
        }
    }

    pub fn lookup(&self, name: &str) -> Option<&Local> { self.locals.iter().rev().find(|(n, _)| n == name).map(|(_, l)| l) }
    pub fn bind(&mut self, name: &str, local: Local) { self.locals.push((name.into(), local)); }
    pub fn push_expr(&mut self, expr: X) -> E {
        if expr.needs_pre_emit() { return self.push_unemitted(expr); }
        let handle = self.function.expressions.append(expr, self.span);
        self.emit_start.get_or_insert(handle.index());
        handle
    }
    pub fn push_unemitted(&mut self, expr: X) -> E { self.flush_emit(); self.function.expressions.append(expr, self.span) }
    fn flush_emit(&mut self) {
        if let Some(first) = self.emit_start.take() {
            let range = self.function.expressions.range_from(first);
            self.block_stack.last_mut().expect("open block").0.push(S::Emit(range), IrSpan::UNDEFINED);
        }
    }
    pub fn push_stmt(&mut self, stmt: S) { self.flush_emit(); self.block_stack.last_mut().expect("open block").0.push(stmt, self.span); }
    pub fn push_block(&mut self) { self.flush_emit(); self.block_stack.push((Block::new(), self.locals.len())); }
    pub fn pop_block(&mut self) -> Block {
        self.flush_emit();
        let (block, mark) = self.block_stack.pop().expect("open block");
        self.locals.truncate(mark);
        block
    }
    pub fn finish(mut self) -> Function {
        self.function.body = self.pop_block();
        if self.function.result.is_none() { naga::proc::ensure_block_returns(&mut self.function.body); }
        self.function
    }
    pub fn argument(&mut self, name: &str, ty: H, binding: Option<naga::Binding>) -> E {
        let index = self.function.arguments.len() as u32;
        self.function.arguments.push(FunctionArgument { name: Some(name.into()), ty, binding });
        self.push_expr(X::FunctionArgument(index))
    }
    pub fn var(&mut self, name: Option<String>, ty: H) -> Handle<LocalVariable> {
        self.function.local_variables.append(LocalVariable { name, ty, init: None }, self.span)
    }
    pub fn temp(&mut self, ty: H) -> E { let v = self.var(None, ty); self.local(v) }
    pub fn store_temp(&mut self, ty: H, value: E) -> E { let p = self.temp(ty); self.store(p, value); p }
    pub fn call(&mut self, function: Handle<Function>, arguments: Vec<E>, returns: bool) -> Option<E> {
        let result = returns.then(|| self.push_unemitted(X::CallResult(function)));
        self.push_stmt(S::Call { function, arguments, result });
        result
    }
    pub fn literal(&mut self, literal: Literal) -> E { self.push_expr(X::Literal(literal)) }
    pub fn f32(&mut self, v: f32) -> E { self.literal(Literal::F32(v)) }
    pub fn u32(&mut self, v: u32) -> E { self.literal(Literal::U32(v)) }
    pub fn field(&mut self, base: E, index: u32) -> E { self.push_expr(X::AccessIndex { base, index }) }
    pub fn access(&mut self, base: E, index: E) -> E { self.push_expr(X::Access { base, index }) }
    pub fn load(&mut self, pointer: E) -> E { self.push_expr(X::Load { pointer }) }
    pub fn store(&mut self, pointer: E, value: E) { self.push_stmt(S::Store { pointer, value }); }
    pub fn global(&mut self, g: Handle<GlobalVariable>) -> E { self.push_expr(X::GlobalVariable(g)) }
    pub fn local(&mut self, v: Handle<LocalVariable>) -> E { self.push_expr(X::LocalVariable(v)) }
    pub fn neg(&mut self, expr: E) -> E { self.push_expr(X::Unary { op: UnaryOperator::Negate, expr }) }
    pub fn cast(&mut self, expr: E, kind: ScalarKind) -> E { self.push_expr(X::As { expr, kind, convert: Some(4) }) }
    pub fn splat(&mut self, size: VectorSize, value: E) -> E { self.push_expr(X::Splat { size, value }) }
    pub fn splat_lit(&mut self, size: VectorSize, lit: Literal) -> E { let v = self.literal(lit); self.splat(size, v) }
    pub fn compose(&mut self, ty: H, components: Vec<E>) -> E { self.push_expr(X::Compose { ty, components }) }
    pub fn swizzle(&mut self, size: VectorSize, vector: E, pattern: [C; 4]) -> E { self.push_expr(X::Swizzle { size, vector, pattern }) }
    pub fn swizzle_xyz(&mut self, vector: E) -> E { self.swizzle(VectorSize::Tri, vector, [C::X, C::Y, C::Z, C::X]) }
    pub fn select(&mut self, condition: E, accept: E, reject: E) -> E { self.push_expr(X::Select { condition, accept, reject }) }
    pub fn select_lit(&mut self, condition: E, accept: Literal, reject: Literal) -> E {
        let (a, r) = (self.literal(accept), self.literal(reject));
        self.select(condition, a, r)
    }
    pub fn rel(&mut self, fun: RelationalFunction, argument: E) -> E { self.push_expr(X::Relational { fun, argument }) }
    pub fn guard(&mut self, condition: E, stmt: S) {
        let mut accept = Block::new();
        accept.push(stmt, self.span);
        self.push_stmt(S::If { condition, accept, reject: Block::new() });
    }
    pub fn math(&mut self, fun: MathFunction, arg: E, rest: &[E]) -> E {
        self.push_expr(X::Math { fun, arg, arg1: rest.first().copied(), arg2: rest.get(1).copied(), arg3: rest.get(2).copied() })
    }
    pub fn bin(&mut self, op: BinOp, left: E, right: E) -> E {
        let op = match op {
            BinOp::Add => B::Add, BinOp::Sub => B::Subtract, BinOp::Mul => B::Multiply, BinOp::Div => B::Divide,
            BinOp::Rem => B::Modulo, BinOp::Lt => B::Less, BinOp::Le => B::LessEqual, BinOp::Gt => B::Greater,
            BinOp::Ge => B::GreaterEqual, BinOp::Eq => B::Equal, BinOp::Ne => B::NotEqual, BinOp::And => B::LogicalAnd,
            BinOp::Or => B::LogicalOr, BinOp::BitAnd => B::And, BinOp::BitOr => B::InclusiveOr,
            BinOp::BitXor => B::ExclusiveOr, BinOp::Shl => B::ShiftLeft, BinOp::Shr => B::ShiftRight,
        };
        self.push_expr(X::Binary { op, left, right })
    }
    pub fn bin_lit(&mut self, op: BinOp, left: E, right: Literal) -> E { let r = self.literal(right); self.bin(op, left, r) }
}
