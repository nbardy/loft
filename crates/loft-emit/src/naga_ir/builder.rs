use super::types::H;
use loft_ir::Span;
use loft_parse::ast::BinOp;
use naga::{
    BinaryOperator as B, Block, Expression as X, Function, FunctionArgument, GlobalVariable, Handle,
    Literal, LocalVariable, MathFunction, Span as IrSpan, Statement as S,
};

pub(super) type E = Handle<X>;

/// Synthetic Naga ranges index original byte ranges, including their file IDs.
#[derive(Debug, Default)]
pub struct SpanTable(Vec<Span>);

impl SpanTable {
    pub fn origin(&self, span: IrSpan) -> Option<Span> {
        self.0.get(span.to_range()?.start).copied()
    }

    pub(super) fn record(&mut self, source: Span) -> IrSpan {
        if source == Span::NONE { return IrSpan::UNDEFINED; }
        let start = self.0.len() as u32;
        self.0.push(source);
        IrSpan::new(start, start + 1)
    }
}

#[derive(Clone, Copy)]
pub(super) enum MapStage {
    Mirror(E),
    Translate(E),
    Rotate(usize, E),
}

pub(super) enum Local {
    Value(E),
    Var(Handle<LocalVariable>),
    Global(Handle<GlobalVariable>),
    Map(E, Vec<MapStage>),
}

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
            function: Function { name: Some(name), ..Function::default() }, span, locals: Vec::new(), column: None,
            block_stack: vec![(Block::new(), 0)], emit_start: None,
        }
    }

    pub fn lookup(&self, name: &str) -> Option<&Local> {
        self.locals.iter().rev().find(|(n, _)| n == name).map(|(_, local)| local)
    }

    pub fn bind(&mut self, name: &str, local: Local) {
        self.locals.push((name.into(), local));
    }

    pub fn push_expr(&mut self, expr: X) -> E {
        if expr.needs_pre_emit() { return self.push_unemitted(expr); }
        let handle = self.function.expressions.append(expr, self.span);
        self.emit_start.get_or_insert(handle.index());
        handle
    }

    pub fn push_unemitted(&mut self, expr: X) -> E {
        self.flush_emit();
        self.function.expressions.append(expr, self.span)
    }

    fn flush_emit(&mut self) {
        // A root or a statement result splits the arena range even if it emits no statement.
        if let Some(first) = self.emit_start.take() {
            let range = self.function.expressions.range_from(first);
            self.block_stack.last_mut().expect("open block").0.push(S::Emit(range), IrSpan::UNDEFINED);
        }
    }

    pub fn push_stmt(&mut self, stmt: S) {
        self.flush_emit();
        self.block_stack.last_mut().expect("open block").0.push(stmt, self.span);
    }

    pub fn push_block(&mut self) {
        self.flush_emit();
        self.block_stack.push((Block::new(), self.locals.len()));
    }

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

    pub fn temp(&mut self, ty: H) -> E {
        let var = self.var(None, ty);
        self.push_expr(X::LocalVariable(var))
    }

    pub fn call(&mut self, function: Handle<Function>, arguments: Vec<E>, returns: bool) -> Option<E> {
        let result = returns.then(|| self.push_unemitted(X::CallResult(function)));
        self.push_stmt(S::Call { function, arguments, result });
        result
    }

    pub fn literal(&mut self, literal: Literal) -> E { self.push_expr(X::Literal(literal)) }

    pub fn field(&mut self, base: E, index: u32) -> E { self.push_expr(X::AccessIndex { base, index }) }

    pub fn load(&mut self, pointer: E) -> E { self.push_expr(X::Load { pointer }) }

    pub fn store(&mut self, pointer: E, value: E) { self.push_stmt(S::Store { pointer, value }); }

    pub fn image_load(
        &mut self, image: E, coordinate: E, array_index: Option<E>, sample: Option<E>, level: Option<E>,
    ) -> E {
        self.push_expr(X::ImageLoad { image, coordinate, array_index, sample, level })
    }

    pub fn image_query(&mut self, image: E, query: naga::ImageQuery) -> E {
        self.push_expr(X::ImageQuery { image, query })
    }

    pub fn image_sample(
        &mut self, image: E, sampler: E, coordinate: E, level: naga::SampleLevel,
    ) -> E {
        self.push_expr(X::ImageSample {
            image, sampler, gather: None, coordinate, array_index: None, offset: None,
            level, depth_ref: None, clamp_to_edge: false,
        })
    }

    pub fn image_store(&mut self, image: E, coordinate: E, array_index: Option<E>, value: E) {
        self.push_stmt(S::ImageStore { image, coordinate, array_index, value });
    }

    pub fn math(&mut self, fun: MathFunction, arg: E, rest: &[E]) -> E {
        self.push_expr(X::Math { fun, arg, arg1: rest.first().copied(), arg2: rest.get(1).copied(), arg3: rest.get(2).copied() })
    }

    pub fn bin(&mut self, op: BinOp, left: E, right: E) -> E {
        let op = match op {
            BinOp::Add => B::Add, BinOp::Sub => B::Subtract, BinOp::Mul => B::Multiply,
            BinOp::Div => B::Divide, BinOp::Rem => B::Modulo, BinOp::Lt => B::Less, BinOp::Le => B::LessEqual,
            BinOp::Gt => B::Greater, BinOp::Ge => B::GreaterEqual, BinOp::Eq => B::Equal, BinOp::Ne => B::NotEqual,
            BinOp::And => B::LogicalAnd, BinOp::Or => B::LogicalOr, BinOp::BitAnd => B::And,
            BinOp::BitOr => B::InclusiveOr, BinOp::BitXor => B::ExclusiveOr,
            BinOp::Shl => B::ShiftLeft, BinOp::Shr => B::ShiftRight,
        };
        self.push_expr(X::Binary { op, left, right })
    }
}
