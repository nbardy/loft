//! Derived bounds (draft §2D): interval arithmetic with a Lipschitz bound carried beside every value, run through the
//! shared evaluator and its builtin dispatch. Per row, a branch-and-bound over the field's interval extension finds
//! the world AABB of its surface; one more evaluation over that AABB gives L. Nothing is authored: an unbounded
//! result is E211/E212.

use crate::eval::{Eval, Scalar, Un, Val};
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::{BinOp, FnDecl};
use std::rc::Rc;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Iv {
    pub lo: f64,
    pub hi: f64,
    /// Lipschitz bound in the traced point; `INFINITY` is `Unbounded`.
    pub l: f64,
}

/// `m * l` with `0 * inf = 0`: a constant factor of an unbounded term, or an unbounded factor of a constant.
fn ml(m: f64, l: f64) -> f64 { if m == 0.0 || l == 0.0 { 0.0 } else { m * l } }

impl Iv {
    fn new(lo: f64, hi: f64, l: f64) -> Iv {
        if lo.is_nan() || hi.is_nan() { Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: f64::INFINITY } } else { Iv { lo, hi, l } }
    }
    fn contains_zero(&self) -> bool { self.lo <= 0.0 && self.hi >= 0.0 }
}

impl Scalar for Iv {
    fn frame_time() -> Self { Iv::new(f64::NEG_INFINITY, f64::INFINITY, 0.0) }
    fn c(x: f64) -> Iv { Iv { lo: x, hi: x, l: 0.0 } }
    fn add(&self, o: &Iv) -> Iv { Iv::new(self.lo + o.lo, self.hi + o.hi, self.l + o.l) }
    fn sub(&self, o: &Iv) -> Iv { Iv::new(self.lo - o.hi, self.hi - o.lo, self.l + o.l) }
    fn mul(&self, o: &Iv) -> Iv {
        let p = [self.lo * o.lo, self.lo * o.hi, self.hi * o.lo, self.hi * o.hi];
        Iv::new(p.iter().copied().fold(f64::INFINITY, f64::min), p.iter().copied().fold(f64::NEG_INFINITY, f64::max), ml(self.mag(), o.l) + ml(o.mag(), self.l))
    }
    fn div(&self, o: &Iv) -> Iv {
        if o.contains_zero() {
            return Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: if self.l == 0.0 && o.l == 0.0 { 0.0 } else { f64::INFINITY } };
        }
        let mut q = self.mul(&Iv { lo: 1.0 / o.hi, hi: 1.0 / o.lo, l: 0.0 });
        let m = o.mig();
        q.l = (ml(o.mag(), self.l) + ml(self.mag(), o.l)) / (m * m);
        q
    }
    fn neg(&self) -> Iv { Iv { lo: -self.hi, hi: -self.lo, l: self.l } }
    fn un(&self, f: Un) -> Iv {
        let Iv { lo, hi, l } = *self;
        let jump = |lo_i: f64, hi_i: f64| if lo_i == hi_i || l == 0.0 { 0.0 } else { f64::INFINITY };
        let unbounded = || Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: f64::INFINITY };
        match f {
            Un::Sin => sin_iv(lo, hi, l),
            Un::Cos => sin_iv(lo + std::f64::consts::FRAC_PI_2, hi + std::f64::consts::FRAC_PI_2, l),
            Un::Sqrt => {
                let dl = if l == 0.0 { 0.0 } else if lo > 0.0 { l / (2.0 * lo.sqrt()) } else { f64::INFINITY };
                Iv::new(lo.max(0.0).sqrt(), hi.max(0.0).sqrt(), dl)
            }
            Un::Abs => if lo >= 0.0 { *self } else if hi <= 0.0 { self.neg() } else { Iv::new(0.0, (-lo).max(hi), l) },
            Un::Exp => Iv::new(lo.exp(), hi.exp(), ml(hi.exp(), l)),
            Un::Floor => Iv::new(lo.floor(), hi.floor(), jump(lo.floor(), hi.floor())),
            Un::Fract => if lo.floor() == hi.floor() { Iv::new(lo - lo.floor(), hi - lo.floor(), l) }
                else { Iv::new(0.0, 1.0, if l == 0.0 { 0.0 } else { f64::INFINITY }) },
            Un::Sign => if lo > 0.0 { Iv::c(1.0) } else if hi < 0.0 { Iv::c(-1.0) }
                else { Iv::new(if lo < 0.0 { -1.0 } else { 0.0 }, if hi > 0.0 { 1.0 } else { 0.0 }, jump(lo, hi)) },
            Un::Atan => Iv::new(lo.atan(), hi.atan(), ml(1.0 / (1.0 + self.mig() * self.mig()), l)),
            Un::Asin | Un::Acos => {
                if lo < -1.0 || hi > 1.0 { return unbounded(); }
                let m = self.mag();
                let slope = if m < 1.0 { ml(1.0 / (1.0 - m * m).sqrt(), l) } else if l == 0.0 { 0.0 } else { f64::INFINITY };
                if matches!(f, Un::Asin) { Iv::new(lo.asin(), hi.asin(), slope) } else { Iv::new(hi.acos(), lo.acos(), slope) }
            }
            Un::Tan => {
                use std::f64::consts::{FRAC_PI_2, PI};
                let k = ((lo + FRAC_PI_2) / PI).floor();
                if !(lo > k * PI - FRAC_PI_2 && hi < k * PI + FRAC_PI_2) { return unbounded(); }
                let (a, b) = (lo.tan(), hi.tan());
                Iv::new(a, b, ml(1.0 + (a * a).max(b * b), l))
            }
            Un::Log => if lo <= 0.0 { unbounded() } else { Iv::new(lo.ln(), hi.ln(), ml(1.0 / lo, l)) },
        }
    }
    fn sqr(&self) -> Iv { Iv::new(self.mig() * self.mig(), self.mag() * self.mag(), ml(2.0 * self.mag(), self.l)) }
    fn atan2(&self, x: &Iv) -> Iv {
        let (y, l) = (self, x.l.hypot(self.l));
        if (x.contains_zero() && y.contains_zero()) || (x.lo < 0.0 && y.contains_zero()) {
            use std::f64::consts::PI;
            return Iv::new(-PI, PI, if l == 0.0 { 0.0 } else { f64::INFINITY });
        }
        let corners = [(y.lo, x.lo), (y.lo, x.hi), (y.hi, x.lo), (y.hi, x.hi)].map(|(b, a)| b.atan2(a));
        Iv::new(corners.iter().copied().fold(f64::INFINITY, f64::min), corners.iter().copied().fold(f64::NEG_INFINITY, f64::max),
            ml(1.0 / x.mig().hypot(y.mig()), l))
    }
    fn min(&self, o: &Iv) -> Iv { Iv::new(self.lo.min(o.lo), self.hi.min(o.hi), self.l.max(o.l)) }
    fn max(&self, o: &Iv) -> Iv { Iv::new(self.lo.max(o.lo), self.hi.max(o.hi), self.l.max(o.l)) }
    fn csg_smin(&self, b: &Iv, k: &Iv) -> Option<Iv> {
        if !k.mag().is_finite() { return Some(Iv::new(f64::NEG_INFINITY, f64::INFINITY, f64::INFINITY)); }
        fn distance(a: f64, b: f64, k: f64) -> f64 {
            let min = a.min(b);
            if k <= 0.0 || !min.is_finite() { return min; }
            let t = ((k - (a - b).abs()).max(0.0) / k) * 0.5;
            min - (k * t) * t
        }
        let l = self.l.max(b.l) + if k.hi > 0.0 || !k.l.is_finite() { k.l * 0.25 } else { 0.0 };
        Some(Iv::new(distance(self.lo, b.lo, k.hi), distance(self.hi, b.hi, k.lo), l))
    }
    fn pow(&self, o: &Iv) -> Iv {
        match o.exact() {
            Some(k) if k >= 0.0 && k.fract() == 0.0 && k <= 16.0 => {
                let n = k as i32;
                if n == 0 { return Iv::c(1.0); }
                let (a, b) = if n % 2 == 0 { (self.mig().powi(n), self.mag().powi(n)) } else { (self.lo.powi(n), self.hi.powi(n)) };
                Iv::new(a, b, ml(k * self.mag().powi(n - 1), self.l))
            }
            Some(k) if self.lo > 0.0 => {
                let (a, b) = (self.lo.powf(k), self.hi.powf(k));
                let d = (k * self.lo.powf(k - 1.0)).abs().max((k * self.hi.powf(k - 1.0)).abs());
                Iv::new(a.min(b), a.max(b), ml(d, self.l))
            }
            _ => Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: f64::INFINITY },
        }
    }
    fn cmp(&self, op: BinOp, o: &Iv) -> Option<bool> {
        let (all, none) = match op {
            BinOp::Lt => (self.hi < o.lo, self.lo >= o.hi),
            BinOp::Le => (self.hi <= o.lo, self.lo > o.hi),
            BinOp::Gt => (self.lo > o.hi, self.hi <= o.lo),
            BinOp::Ge => (self.lo >= o.hi, self.hi < o.lo),
            BinOp::Eq => (self.exact().is_some() && self.exact() == o.exact(), self.hi < o.lo || self.lo > o.hi),
            BinOp::Ne => (self.hi < o.lo || self.lo > o.hi, self.exact().is_some() && self.exact() == o.exact()),
            BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem | BinOp::And | BinOp::Or
            | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr => unreachable!("comparison"),
        };
        if all { Some(true) } else if none { Some(false) } else { None }
    }
    fn mag(&self) -> f64 { self.lo.abs().max(self.hi.abs()) }
    fn mig(&self) -> f64 { if self.contains_zero() { 0.0 } else { self.lo.abs().min(self.hi.abs()) } }
    fn lip(&self) -> f64 { self.l }
    fn with_lip(self, l: f64) -> Iv { Iv { l, ..self } }
    fn exact(&self) -> Option<f64> { (self.lo == self.hi).then_some(self.lo) }
    fn range(&self) -> (f64, f64) { (self.lo, self.hi) }
    fn join(&self, o: &Iv) -> Iv { Iv::new(self.lo.min(o.lo), self.hi.max(o.hi), self.l.max(o.l)) }
}

fn sin_iv(lo: f64, hi: f64, l: f64) -> Iv {
    use std::f64::consts::{FRAC_PI_2, TAU};
    if !(hi - lo).is_finite() || hi - lo >= TAU { return Iv::new(-1.0, 1.0, l); }
    let (a, b) = (lo.sin(), hi.sin());
    let (mut mn, mut mx) = (a.min(b), a.max(b));
    let has = |phase: f64| ((lo - phase) / TAU).ceil() <= ((hi - phase) / TAU).floor();
    if has(FRAC_PI_2) { mx = 1.0; }
    if has(-FRAC_PI_2) { mn = -1.0; }
    Iv::new(mn, mx, l)
}

#[derive(Clone, Debug)]
struct Form { basis: Rc<f64>, axes: [Option<Axis>; 4] }

#[derive(Clone, Debug)]
struct Axis { weight: f64, fold: Option<Rc<()>> }

impl Form {
    fn scaled(mut self, scale: f64) -> Option<Self> {
        for axis in self.axes.iter_mut().flatten() {
            let weight = axis.weight * scale;
            if !weight.is_finite() || weight.abs() < f64::MIN_POSITIVE / f64::EPSILON.powi(2) || axis.weight.mul_add(scale, -weight) != 0.0 {
                return None;
            }
            axis.weight = weight;
        }
        Some(self)
    }
    fn plus(mut self, other: &Self, sign: f64) -> Option<Self> {
        if !Rc::ptr_eq(&self.basis, &other.basis) { return None; }
        for (dest, src) in self.axes.iter_mut().zip(&other.axes) {
            if let Some(axis) = src {
                if dest.is_some() { return None; }
                *dest = Some(Axis { weight: sign * axis.weight, fold: axis.fold.clone() });
            }
        }
        Some(self)
    }
    fn abs(mut self) -> Option<Self> {
        let mut axes = self.axes.iter_mut().flatten();
        let axis = axes.next()?;
        if axes.next().is_some() { return None; }
        axis.weight = axis.weight.abs();
        axis.fold = Some(Rc::new(()));
        Some(self)
    }
}

#[derive(Clone, Debug)]
struct TraceIv { iv: Iv, form: Option<Form> }

impl From<Iv> for TraceIv { fn from(iv: Iv) -> Self { Self { iv, form: None } } }

impl TraceIv {
    fn sum(&self, o: &Self, iv: Iv, sign: f64) -> Self {
        let form = match (&self.form, &o.form) {
            (Some(a), _) if o.lip() == 0.0 => Some(a.clone()),
            (_, Some(b)) if self.lip() == 0.0 => b.clone().scaled(sign),
            (Some(a), Some(b)) => a.clone().plus(b, sign),
            _ => None,
        };
        Self { iv, form }
    }
    fn scaled(&self, iv: Iv, scale: Option<f64>) -> Self {
        Self { iv, form: scale.filter(|s| s.is_finite() && *s != 0.0).and_then(|s| self.form.clone()?.scaled(s)) }
    }
    fn constant(&self) -> Option<f64> { self.iv.exact().filter(|_| self.lip() == 0.0) }
}

impl Scalar for TraceIv {
    fn c(x: f64) -> Self { Iv::c(x).into() }
    fn frame_time() -> Self { Iv::frame_time().into() }
    fn add(&self, o: &Self) -> Self { self.sum(o, self.iv.add(&o.iv), 1.0) }
    fn sub(&self, o: &Self) -> Self { self.sum(o, self.iv.sub(&o.iv), -1.0) }
    fn mul(&self, o: &Self) -> Self {
        let iv = self.iv.mul(&o.iv);
        if let Some(scale) = self.constant() { o.scaled(iv, Some(scale)) } else { self.scaled(iv, o.constant()) }
    }
    fn div(&self, o: &Self) -> Self {
        let scale = o.constant().map(f64::recip).filter(|s| o.iv.lo.mul_add(*s, -1.0) == 0.0);
        self.scaled(self.iv.div(&o.iv), scale)
    }
    fn neg(&self) -> Self { self.scaled(self.iv.neg(), Some(-1.0)) }
    fn un(&self, f: Un) -> Self {
        let iv = self.iv.un(f);
        match f {
            Un::Abs if self.iv.lo >= 0.0 => self.clone(),
            Un::Abs if self.iv.hi <= 0.0 => self.neg(),
            Un::Abs => Self { iv, form: self.form.clone().and_then(Form::abs) },
            Un::Sin | Un::Cos | Un::Sqrt | Un::Exp | Un::Floor | Un::Fract | Un::Sign | Un::Acos | Un::Asin
            | Un::Atan | Un::Tan | Un::Log => iv.into(),
        }
    }
    fn min(&self, o: &Self) -> Self { self.iv.min(&o.iv).into() }
    fn max(&self, o: &Self) -> Self { self.iv.max(&o.iv).into() }
    fn csg_smin(&self, b: &Self, k: &Self) -> Option<Self> { self.iv.csg_smin(&b.iv, &k.iv).map(Self::from) }
    fn pow(&self, o: &Self) -> Self { self.iv.pow(&o.iv).into() }
    fn sqr(&self) -> Self { self.iv.sqr().into() }
    fn atan2(&self, x: &Self) -> Self { self.iv.atan2(&x.iv).into() }
    fn cmp(&self, op: BinOp, o: &Self) -> Option<bool> { self.iv.cmp(op, &o.iv) }
    fn mag(&self) -> f64 { self.iv.mag() }
    fn mig(&self) -> f64 { self.iv.mig() }
    fn lip(&self) -> f64 { self.iv.l }
    fn with_lip(self, l: f64) -> Self { self.iv.with_lip(l).into() }
    fn exact(&self) -> Option<f64> { self.iv.exact() }
    fn range(&self) -> (f64, f64) { self.iv.range() }
    fn join(&self, o: &Self) -> Self { self.iv.join(&o.iv).into() }
    fn project(mut self, l: f64) -> Self { self.iv.l = l; self }
    fn vector_basis(components: &mut [Self], l: f64) {
        let basis = (components.len() <= 4 && l.is_finite() && l > 0.0).then(|| Rc::new(l));
        for (i, c) in components.iter_mut().enumerate() {
            c.form = basis.as_ref().map(|basis| {
                let mut axes = [const { None }; 4];
                axes[i] = Some(Axis { weight: 1.0, fold: None });
                Form { basis: Rc::clone(basis), axes }
            });
        }
    }
    fn assembled_lip(components: &[Self], fallback: f64) -> f64 { assembled_lip(components).map_or(fallback, |l| l.min(fallback)) }
}

fn assembled_lip(components: &[TraceIv]) -> Option<f64> {
    if components.len() > 4 || components.iter().any(|c| !c.lip().is_finite()) { return None; }
    let rows = components.iter().filter(|c| c.lip() != 0.0);
    let basis = &rows.clone().next()?.form.as_ref()?.basis;
    let (mut matrix, mut columns): ([[f64; 4]; 4], [Option<&Axis>; 4]) = ([[0.0; 4]; 4], [None; 4]);
    for (row, component) in matrix.iter_mut().zip(rows) {
        let form = component.form.as_ref()?;
        if !Rc::ptr_eq(basis, &form.basis) { return None; }
        for (j, axis) in form.axes.iter().enumerate() {
            let Some(axis) = axis else { continue };
            if let Some(first) = columns[j] {
                match (&first.fold, &axis.fold) {
                    (None, None) => {}
                    (Some(a), Some(b)) if Rc::ptr_eq(a, b) => {}
                    _ => return None,
                }
            }
            columns[j] = Some(axis);
            row[j] = axis.weight;
        }
    }
    if matrix.iter().all(|row| row.iter().filter(|&&w| w != 0.0).count() <= 1)
        && (0..4).all(|j| matrix.iter().filter(|row| row[j] != 0.0).count() <= 1)
    {
        let scale = matrix.iter().flatten().map(|w| w.abs()).fold(0.0, f64::max);
        let l = scale * **basis;
        return l.is_finite().then(|| if scale.mul_add(**basis, -l) > 0.0 { l.next_up() } else { l });
    }
    let gram = |i: usize, j: usize| {
        let (mut lo, mut hi) = (0.0f64, 0.0f64);
        for row in matrix.iter().filter(|row| row[i] != 0.0 && row[j] != 0.0) {
            lo = row[i].mul_add(row[j], lo).next_down();
            hi = row[i].mul_add(row[j], hi).next_up();
        }
        lo.abs().max(hi.abs())
    };
    let norm_sq = (0..4).map(|i| (0..4).map(|j| gram(i, j)).filter(|x| *x > 0.0).fold(0.0, |sum, x| (sum + x).next_up()))
        .fold(0.0, f64::max);
    let l = (**basis * norm_sq.sqrt().next_up()).next_up();
    l.is_finite().then_some(l)
}

pub const REACH: f64 = 1024.0;
pub const CELL: f64 = 1.0 / 16.0;
pub const RESOLVE: f64 = 4.0;
pub const PAD: f64 = 1e-3;
pub const PAD_REL: f64 = 1e-4;

pub struct Derived { pub lo: [f64; 3], pub hi: [f64; 3], pub l: f64, pub evals: u32 }

type Cell = ([f64; 3], [f64; 3]);

/// Derives one row's bounds and L for a kind's `trace` query.
pub fn derive<'a>(ev: &mut Eval<'_, 'a, Iv>, trace: &'a FnDecl, kind: usize, row: usize, span: Span) -> Res<Derived> {
    let mut traced = Eval::new(ev.p, ev.types, std::mem::take(&mut ev.tables), ev.overrides);
    (traced.luts, traced.time, traced.steps, traced.cause) = (ev.luts, ev.time.into(), ev.steps, ev.cause.take());
    let result = derive_trace(&mut traced, trace, kind, row, span);
    (ev.tables, ev.steps, ev.cause) = (traced.tables, traced.steps, traced.cause);
    result
}

fn derive_trace<'a>(ev: &mut Eval<'_, 'a, TraceIv>, trace: &'a FnDecl, kind: usize, row: usize, span: Span) -> Res<Derived> {
    let evals = std::cell::Cell::new(0u32);
    let once = |ev: &mut Eval<'_, 'a, TraceIv>, (lo, hi): Cell| -> Res<Iv> {
        evals.set(evals.get() + 1);
        let p = Val::vector((0..3).map(|i| Iv { lo: lo[i], hi: hi[i], l: 1.0 }.into()).collect(), 1.0);
        match ev.call_fn(trace, vec![Val::Row(kind, row), p], span)? {
            Val::S(s) => Ok(s.iv),
            other @ (Val::Void | Val::V(..) | Val::B(_) | Val::U(_) | Val::I(_) | Val::X(_) | Val::Row(..) | Val::MapRef(..) | Val::Bsdf(_)) =>
                unreachable!("checked: trace returns f32, got {other:?}"),
        }
    };
    let field = |ev: &mut Eval<'_, 'a, TraceIv>, c: Cell| -> Res<Iv> {
        let iv = once(ev, c)?;
        if iv.lo > 0.0 || iv.hi <= 0.0 || !iv.l.is_finite() { return Ok(iv); }
        let mid = [0, 1, 2].map(|i| 0.5 * (c.0[i] + c.1[i]));
        let at = once(ev, (mid, mid))?;
        let r = 0.5 * (0..3).map(|i| (c.1[i] - c.0[i]).powi(2)).sum::<f64>().sqrt();
        Ok(Iv { lo: iv.lo.max(at.lo - iv.l * r), hi: iv.hi.min(at.hi + iv.l * r), l: iv.l })
    };
    let split = |(lo, hi): Cell| -> [Cell; 8] {
        let mid = [0, 1, 2].map(|i| 0.5 * (lo[i] + hi[i]));
        std::array::from_fn(|k| ([0, 1, 2].map(|i| if k >> i & 1 == 0 { lo[i] } else { mid[i] }), [0, 1, 2].map(|i| if k >> i & 1 == 0 { mid[i] } else { hi[i] })))
    };
    let size = |(lo, hi): &Cell| (0..3).map(|i| hi[i] - lo[i]).fold(0.0, f64::max);
    let none = || Diag::new(Code::E212, span, format!("row {row}: the field has no surface within ±{REACH} m of the origin"),
        "check the row's values; a field that is positive everywhere draws nothing");
    let mut alive: Vec<Cell> = vec![([-REACH; 3], [REACH; 3])];
    loop {
        let (mut lo, mut hi) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
        for c in &alive { for i in 0..3 { lo[i] = lo[i].min(c.0[i]); hi[i] = hi[i].max(c.1[i]); } }
        let extent = (0..3).map(|i| hi[i] - lo[i]).fold(0.0, f64::max);
        let cell = alive.first().map_or(0.0, size);
        if alive.is_empty() || cell <= CELL || cell * RESOLVE <= extent { break; }
        let mut next = vec![];
        for c in alive.iter().flat_map(|c| split(*c)) { if field(ev, c)?.lo <= 0.0 { next.push(c); } }
        alive = next;
    }
    if alive.is_empty() { return Err(none()); }
    let leaf = {
        let ext = (0..3).map(|i| alive.iter().map(|c| c.1[i]).fold(f64::NEG_INFINITY, f64::max) - alive.iter().map(|c| c.0[i]).fold(f64::INFINITY, f64::min)).fold(0.0, f64::max);
        CELL.max(ext / 64.0)
    };
    let (mut lo, mut hi) = ([0.0; 3], [0.0; 3]);
    for axis in 0..3 {
        for sign in [1.0f64, -1.0] {
            let key_of = |x: &Cell| if sign > 0.0 { x.1[axis] } else { -x.0[axis] };
            let sort = |v: &mut [Cell]| v.sort_by(|a, b| key_of(a).total_cmp(&key_of(b)));
            let (mut best, mut stack) = (f64::NEG_INFINITY, alive.clone());
            sort(&mut stack);
            while let Some(c) = stack.pop() {
                let key = key_of(&c);
                if key <= best { continue; }
                let iv = field(ev, c)?;
                if iv.lo > 0.0 { continue; }
                if iv.hi <= 0.0 || size(&c) <= leaf { best = key; continue; }
                let mut kids = split(c);
                sort(&mut kids);
                stack.extend(kids);
            }
            if best == f64::NEG_INFINITY { return Err(none()); }
            if best.abs() >= REACH {
                return Err(Diag::new(Code::E212, span, format!("row {row}: the surface reaches the search limit ±{REACH} m, so it has no finite bound"),
                    "bound the shape (intersect with `sd_box`), or keep it within the search region"));
            }
            if sign > 0.0 { hi[axis] = best; } else { lo[axis] = -best; }
        }
    }
    pad_bounds(&mut lo, &mut hi);
    (ev.cause, ev.vector_bound_changed) = (None, false);
    let l = field(ev, (lo, hi))?.l;
    if !l.is_finite() {
        let (at, why) = ev.cause.clone().unwrap_or((span, "unbounded".into()));
        return Err(Diag::new(Code::E211, span, format!("sphere tracer requires a proven Lipschitz bound; row {row} derives `Unbounded`"),
            format!("for a point-dependent branch, {}. For a divisor, clamp it away from zero, or move the term to `material`", crate::eval::BRANCH_FIX)).note(at, why));
    }
    let l = l.max(1e-6);
    let nearest = l as f32;
    let l = if ev.vector_bound_changed && f64::from(nearest) < l { f64::from(nearest.next_up()) } else { l };
    Ok(Derived { lo, hi, l, evals: evals.get() })
}

pub(crate) fn pad_bounds(lo: &mut [f64; 3], hi: &mut [f64; 3]) {
    for i in 0..3 {
        let pad = PAD + PAD_REL * (hi[i] - lo[i]);
        lo[i] -= pad;
        hi[i] += pad;
    }
}

pub const SURFACE_CELLS: usize = 16;

pub fn derive_surface<'a>(ev: &mut Eval<'_, 'a, Iv>, surface: &'a FnDecl, kind: usize, row: usize, span: Span) -> Res<Derived> {
    let n = SURFACE_CELLS;
    let (mut lo, mut hi) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
    for i in 0..n {
        for j in 0..n {
            let iv = |k: usize| Iv { lo: k as f64 / n as f64, hi: (k + 1) as f64 / n as f64, l: 0.0 };
            let Val::V(c, _) = ev.call_fn(surface, vec![Val::Row(kind, row), Val::S(iv(i)), Val::S(iv(j))], span)? else {
                unreachable!("checked: surface returns a point")
            };
            for a in 0..3 { lo[a] = lo[a].min(c[a].lo); hi[a] = hi[a].max(c[a].hi); }
        }
    }
    if (0..3).any(|a| !(hi[a] - lo[a]).is_finite()) {
        return Err(Diag::new(Code::E212, span, format!("row {row}: the surface has no finite bound over the unit square"),
            "keep the surface's terms bounded (no division by a value that may be 0)"));
    }
    pad_bounds(&mut lo, &mut hi);
    Ok(Derived { lo, hi, l: 0.0, evals: (n * n) as u32 })
}
