//! Derived bounds (draft §2D): interval arithmetic with a Lipschitz bound carried beside every value, run through the
//! shared evaluator and its builtin dispatch. Per row, a branch-and-bound over the field's interval extension finds the world AABB of its
//! surface; one more evaluation over that AABB gives L. Nothing is authored: an unbounded result is E211/E212.
//!
//! Precision: intervals are f64 without outward rounding, so they bound the f64 field. The GPU evaluates in f32, so
//! the AABB is padded by `PAD` (absolute) + `PAD_REL` (relative to its size); the truth gate samples both claims.

use crate::eval::{Eval, Scalar, Un, Val};
use loft_parse::ast::{BinOp, FnDecl};
use loft_ir::{Code, Diag, Res, Span};
use std::rc::Rc;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Iv {
    pub lo: f64,
    pub hi: f64,
    /// Lipschitz bound in the traced point; `INFINITY` is `Unbounded`.
    pub l: f64,
}

/// `m * l` with `0 * inf = 0`: a constant factor of an unbounded term, or an unbounded factor of a constant.
fn ml(m: f64, l: f64) -> f64 {
    if m == 0.0 || l == 0.0 { 0.0 } else { m * l }
}

impl Iv {
    fn new(lo: f64, hi: f64, l: f64) -> Iv {
        if lo.is_nan() || hi.is_nan() { Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: f64::INFINITY } } else { Iv { lo, hi, l } }
    }
    fn contains_zero(&self) -> bool {
        self.lo <= 0.0 && self.hi >= 0.0
    }
}

impl Scalar for Iv {
    fn frame_time()->Self{Iv::new(f64::NEG_INFINITY,f64::INFINITY,0.0)}
    fn c(x: f64) -> Iv {
        Iv { lo: x, hi: x, l: 0.0 }
    }
    fn add(&self, o: &Iv) -> Iv {
        Iv::new(self.lo + o.lo, self.hi + o.hi, self.l + o.l)
    }
    fn sub(&self, o: &Iv) -> Iv {
        Iv::new(self.lo - o.hi, self.hi - o.lo, self.l + o.l)
    }
    fn mul(&self, o: &Iv) -> Iv {
        let p = [self.lo * o.lo, self.lo * o.hi, self.hi * o.lo, self.hi * o.hi];
        let lo = p.iter().copied().fold(f64::INFINITY, f64::min);
        let hi = p.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        Iv::new(lo, hi, ml(self.mag(), o.l) + ml(o.mag(), self.l))
    }
    fn div(&self, o: &Iv) -> Iv {
        if o.contains_zero() {
            return Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: if self.l == 0.0 && o.l == 0.0 { 0.0 } else { f64::INFINITY } };
        }
        let r = Iv { lo: 1.0 / o.hi, hi: 1.0 / o.lo, l: 0.0 };
        let mut q = self.mul(&r);
        let m = o.mig();
        q.l = (ml(o.mag(), self.l) + ml(self.mag(), o.l)) / (m * m);
        q
    }
    fn neg(&self) -> Iv {
        Iv { lo: -self.hi, hi: -self.lo, l: self.l }
    }
    fn un(&self, f: Un) -> Iv {
        let Iv { lo, hi, l } = *self;
        let jump = |lo_i: f64, hi_i: f64| if lo_i == hi_i || l == 0.0 { 0.0 } else { f64::INFINITY };
        // Outside the domain or across a pole: no range and no L, whether or not the argument moves with the point
        // (a per-frame NaN or infinity is no safer to march).
        let unbounded = || Iv { lo: f64::NEG_INFINITY, hi: f64::INFINITY, l: f64::INFINITY };
        match f {
            Un::Sin => sin_iv(lo, hi, l),
            Un::Cos => sin_iv(lo + std::f64::consts::FRAC_PI_2, hi + std::f64::consts::FRAC_PI_2, l),
            Un::Sqrt => {
                let dl = if l == 0.0 {
                    0.0
                } else if lo > 0.0 {
                    l / (2.0 * lo.sqrt())
                } else {
                    f64::INFINITY
                };
                Iv::new(lo.max(0.0).sqrt(), hi.max(0.0).sqrt(), dl)
            }
            Un::Abs => {
                if lo >= 0.0 {
                    *self
                } else if hi <= 0.0 {
                    self.neg()
                } else {
                    Iv::new(0.0, (-lo).max(hi), l)
                }
            }
            Un::Exp => Iv::new(lo.exp(), hi.exp(), ml(hi.exp(), l)),
            Un::Floor => Iv::new(lo.floor(), hi.floor(), jump(lo.floor(), hi.floor())),
            Un::Fract => {
                if lo.floor() == hi.floor() {
                    Iv::new(lo - lo.floor(), hi - lo.floor(), l)
                } else {
                    Iv::new(0.0, 1.0, if l == 0.0 { 0.0 } else { f64::INFINITY })
                }
            }
            Un::Sign => {
                if lo > 0.0 {
                    Iv::c(1.0)
                } else if hi < 0.0 {
                    Iv::c(-1.0)
                } else {
                    Iv::new(if lo < 0.0 { -1.0 } else { 0.0 }, if hi > 0.0 { 1.0 } else { 0.0 }, jump(lo, hi))
                }
            }
            // F1. Each rule: the monotone image of [lo, hi], and sup |f'| over it times the argument's L.
            Un::Atan => Iv::new(lo.atan(), hi.atan(), ml(1.0 / (1.0 + self.mig() * self.mig()), l)),
            Un::Asin | Un::Acos => {
                if lo < -1.0 || hi > 1.0 {
                    // WGSL leaves asin/acos outside [-1, 1] indeterminate (NaN on every GPU we run).
                    return unbounded();
                }
                let m = self.mag();
                let slope = if m < 1.0 { ml(1.0 / (1.0 - m * m).sqrt(), l) } else if l == 0.0 { 0.0 } else { f64::INFINITY };
                match f {
                    Un::Asin => Iv::new(lo.asin(), hi.asin(), slope),
                    _ => Iv::new(hi.acos(), lo.acos(), slope),
                }
            }
            Un::Tan => {
                use std::f64::consts::{FRAC_PI_2, PI};
                // The branch (kπ - π/2, kπ + π/2) that holds `lo`; tan is increasing inside it.
                let k = ((lo + FRAC_PI_2) / PI).floor();
                let (start, end) = (k * PI - FRAC_PI_2, k * PI + FRAC_PI_2);
                if !(lo > start && hi < end) {
                    return unbounded();
                }
                let (a, b) = (lo.tan(), hi.tan());
                Iv::new(a, b, ml(1.0 + (a * a).max(b * b), l))
            }
            Un::Log => {
                if lo <= 0.0 {
                    return unbounded();
                }
                Iv::new(lo.ln(), hi.ln(), ml(1.0 / lo, l))
            }
        }
    }
    fn sqr(&self) -> Iv {
        let (a, b) = (self.mig() * self.mig(), self.mag() * self.mag());
        Iv::new(a, b, ml(2.0 * self.mag(), self.l))
    }
    /// The gradient of atan2(y, x) is (x, -y)/r², of norm 1/r, and |x dy - y dx| <= r |(dx, dy)| (Cauchy-Schwarz),
    /// so L <= hypot(L(x), L(y)) / r_min, r_min the distance from the (x, y) box to the origin. A box that avoids the
    /// origin and the cut {y = 0, x < 0} lies in one continuous branch and subtends less than pi, so its angle
    /// extremes are at its corners. One that meets either has no finite L: the value jumps by 2 pi across the cut.
    fn atan2(&self, x: &Iv) -> Iv {
        let y = self;
        let l = x.l.hypot(y.l);
        if (x.contains_zero() && y.contains_zero()) || (x.lo < 0.0 && y.contains_zero()) {
            use std::f64::consts::PI;
            return Iv::new(-PI, PI, if l == 0.0 { 0.0 } else { f64::INFINITY });
        }
        let corners = [(y.lo, x.lo), (y.lo, x.hi), (y.hi, x.lo), (y.hi, x.hi)].map(|(b, a)| b.atan2(a));
        let lo = corners.iter().copied().fold(f64::INFINITY, f64::min);
        let hi = corners.iter().copied().fold(f64::NEG_INFINITY, f64::max);
        Iv::new(lo, hi, ml(1.0 / x.mig().hypot(y.mig()), l))
    }
    fn min(&self, o: &Iv) -> Iv {
        Iv::new(self.lo.min(o.lo), self.hi.min(o.hi), self.l.max(o.l))
    }
    fn max(&self, o: &Iv) -> Iv {
        Iv::new(self.lo.max(o.lo), self.hi.max(o.hi), self.l.max(o.l))
    }
    fn csg_smin(&self, b: &Iv, k: &Iv) -> Option<Iv> {
        if !k.mag().is_finite() {
            return Some(Iv::new(f64::NEG_INFINITY, f64::INFINITY, f64::INFINITY));
        }
        fn distance(a: f64, b: f64, k: f64) -> f64 {
            let min = a.min(b);
            if k <= 0.0 || !min.is_finite() {
                return min;
            }
            let t = ((k - (a - b).abs()).max(0.0) / k) * 0.5;
            min - (k * t) * t
        }
        // The partials in a and b are nonnegative and sum to 1. The partial in
        // k is -t² (0 outside the blend), so its magnitude is at most 1/4.
        // These bounds also hold across the continuous hard limit at k = 0.
        let l = self.l.max(b.l) + if k.hi > 0.0 || !k.l.is_finite() { k.l * 0.25 } else { 0.0 };
        Some(Iv::new(distance(self.lo, b.lo, k.hi), distance(self.hi, b.hi, k.lo), l))
    }
    fn pow(&self, o: &Iv) -> Iv {
        match o.exact() {
            Some(k) if k >= 0.0 && k.fract() == 0.0 && k <= 16.0 => {
                // One value to an integer power, not k independent factors (F11): an even power never goes
                // negative. The L is the repeated product rule's own, k |x|^(k-1) L(x).
                let n = k as i32;
                if n == 0 {
                    return Iv::c(1.0);
                }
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
            BinOp::Add | BinOp::Sub | BinOp::Mul | BinOp::Div | BinOp::Rem | BinOp::And | BinOp::Or | BinOp::BitAnd | BinOp::BitOr | BinOp::BitXor | BinOp::Shl | BinOp::Shr => unreachable!("comparison"),
        };
        if all {
            Some(true)
        } else if none {
            Some(false)
        } else {
            None
        }
    }
    fn mag(&self) -> f64 {
        self.lo.abs().max(self.hi.abs())
    }
    fn mig(&self) -> f64 {
        if self.contains_zero() { 0.0 } else { self.lo.abs().min(self.hi.abs()) }
    }
    fn lip(&self) -> f64 {
        self.l
    }
    fn with_lip(self, l: f64) -> Iv {
        Iv { l, ..self }
    }
    fn exact(&self) -> Option<f64> {
        (self.lo == self.hi).then_some(self.lo)
    }
    fn range(&self) -> (f64, f64) {
        (self.lo, self.hi)
    }
    fn join(&self, o: &Iv) -> Iv {
        Iv::new(self.lo.min(o.lo), self.hi.max(o.hi), self.l.max(o.l))
    }
}

/// sin over [lo, hi]: the endpoints, plus ±1 where a crest or trough lies inside. |sin'| <= 1 keeps L.
fn sin_iv(lo: f64, hi: f64, l: f64) -> Iv {
    use std::f64::consts::{FRAC_PI_2, TAU};
    if !(hi - lo).is_finite() || hi - lo >= TAU {
        return Iv::new(-1.0, 1.0, l);
    }
    let (a, b) = (lo.sin(), hi.sin());
    let (mut mn, mut mx) = (a.min(b), a.max(b));
    // Crest at pi/2 + 2k pi, trough at -pi/2 + 2k pi.
    let has = |phase: f64| ((lo - phase) / TAU).ceil() <= ((hi - phase) / TAU).floor();
    if has(FRAC_PI_2) {
        mx = 1.0;
    }
    if has(-FRAC_PI_2) {
        mn = -1.0;
    }
    Iv::new(mn, mx, l)
}

// A row of a signed linear map on coordinates of one bounded vector. Each column
// can apply a 1-Lipschitz scalar fold before the matrix.
#[derive(Clone, Debug)]
struct Form {
    basis: Rc<f64>,
    axes: [Option<Axis>; 4],
}

#[derive(Clone, Debug)]
struct Axis {
    weight: f64,
    // An abs of a different expression is a different function of this coordinate.
    fold: Option<Rc<()>>,
}

impl Form {
    fn scaled(mut self, scale: f64) -> Option<Self> {
        for axis in self.axes.iter_mut().flatten() {
            let weight = axis.weight * scale;
            // Keep signed coefficients exact. Rounded coefficients could cancel
            // at assembly even though the real coefficients do not.
            if !weight.is_finite() || weight.abs() < f64::MIN_POSITIVE / f64::EPSILON.powi(2)
                || axis.weight.mul_add(scale, -weight) != 0.0
            {
                return None;
            }
            axis.weight = weight;
        }
        Some(self)
    }

    fn plus(mut self, other: &Self, sign: f64) -> Option<Self> {
        if !Rc::ptr_eq(&self.basis, &other.basis) {
            return None;
        }
        for (dest, src) in self.axes.iter_mut().zip(&other.axes) {
            if let Some(axis) = src {
                // Two terms on one coordinate may be distinct nonlinear folds.
                if dest.is_some() {
                    return None;
                }
                *dest = Some(Axis { weight: sign * axis.weight, fold: axis.fold.clone() });
            }
        }
        Some(self)
    }

    fn abs(mut self) -> Option<Self> {
        let mut axes = self.axes.iter_mut().flatten();
        let axis = axes.next()?;
        if axes.next().is_some() {
            return None;
        }
        // |k h(x) + b| = |k| |h(x) + b/k|, so the new axis still contracts.
        axis.weight = axis.weight.abs();
        axis.fold = Some(Rc::new(()));
        Some(self)
    }
}

/// The ordinary interval evaluator also serves the solver. Only spatial trace
/// derivation needs provenance for vector coordinate projections.
#[derive(Clone, Debug)]
struct TraceIv {
    iv: Iv,
    form: Option<Form>,
}

impl From<Iv> for TraceIv {
    fn from(iv: Iv) -> Self { Self { iv, form: None } }
}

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
        let form = scale.filter(|s| s.is_finite() && *s != 0.0)
            .and_then(|s| self.form.clone()?.scaled(s));
        Self { iv, form }
    }

    fn constant(&self) -> Option<f64> {
        self.iv.exact().filter(|_| self.lip() == 0.0)
    }
}

impl Scalar for TraceIv {
    fn c(x: f64) -> Self { Iv::c(x).into() }
    fn frame_time() -> Self { Iv::frame_time().into() }
    fn add(&self, o: &Self) -> Self { self.sum(o, self.iv.add(&o.iv), 1.0) }
    fn sub(&self, o: &Self) -> Self { self.sum(o, self.iv.sub(&o.iv), -1.0) }
    fn mul(&self, o: &Self) -> Self {
        let iv = self.iv.mul(&o.iv);
        if let Some(scale) = self.constant() {
            o.scaled(iv, Some(scale))
        } else {
            self.scaled(iv, o.constant())
        }
    }
    fn div(&self, o: &Self) -> Self {
        let scale = o.constant().map(f64::recip)
            .filter(|s| o.iv.lo.mul_add(*s, -1.0) == 0.0);
        self.scaled(self.iv.div(&o.iv), scale)
    }
    fn neg(&self) -> Self { self.scaled(self.iv.neg(), Some(-1.0)) }
    fn un(&self, f: Un) -> Self {
        let iv = self.iv.un(f);
        match f {
            Un::Abs if self.iv.lo >= 0.0 => self.clone(),
            Un::Abs if self.iv.hi <= 0.0 => self.neg(),
            Un::Abs => Self { iv, form: self.form.clone().and_then(Form::abs) },
            Un::Sin | Un::Cos | Un::Sqrt | Un::Exp | Un::Floor | Un::Fract | Un::Sign | Un::Acos | Un::Asin | Un::Atan
            | Un::Tan | Un::Log => iv.into(),
        }
    }
    fn min(&self, o: &Self) -> Self { self.iv.min(&o.iv).into() }
    fn max(&self, o: &Self) -> Self { self.iv.max(&o.iv).into() }
    fn csg_smin(&self, b: &Self, k: &Self) -> Option<Self> {
        self.iv.csg_smin(&b.iv, &k.iv).map(Self::from)
    }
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

    fn project(mut self, l: f64) -> Self {
        self.iv.l = l;
        self
    }

    fn vector_basis(components: &mut [Self], l: f64) {
        let basis = (components.len() <= 4 && l.is_finite() && l > 0.0).then(|| Rc::new(l));
        for (i, c) in components.iter_mut().enumerate() {
            c.form = basis.as_ref().map(|basis| {
                let mut axes = [const { None }; 4];
                axes[i] = Some(Axis { weight: 1.0, fold: None });
                Form { basis: basis.clone(), axes }
            });
        }
    }

    fn assembled_lip(components: &[Self], fallback: f64) -> f64 {
        assembled_lip(components).map_or(fallback, |l| l.min(fallback))
    }
}

fn assembled_lip(components: &[TraceIv]) -> Option<f64> {
    if components.len() > 4 || components.iter().any(|c| !c.lip().is_finite()) {
        return None;
    }
    let rows = components.iter().filter(|c| c.lip() != 0.0);
    let basis = &rows.clone().next()?.form.as_ref()?.basis;
    let mut matrix = [[0.0f64; 4]; 4];
    let mut columns: [Option<&Axis>; 4] = [None; 4];
    for (row, component) in matrix.iter_mut().zip(rows) {
        let form = component.form.as_ref()?;
        if !Rc::ptr_eq(basis, &form.basis) {
            return None;
        }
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
    // A diagonal map with optional permutations only needs its largest scale.
    if matrix.iter().all(|row| row.iter().filter(|&&w| w != 0.0).count() <= 1)
        && (0..4).all(|j| matrix.iter().filter(|row| row[j] != 0.0).count() <= 1)
    {
        let scale = matrix.iter().flatten().map(|w| w.abs()).fold(0.0, f64::max);
        let l = scale * **basis;
        return l.is_finite().then(|| if scale.mul_add(**basis, -l) > 0.0 { l.next_up() } else { l });
    }
    // Each coordinate fold contracts. Gershgorin on the signed MᵀM then
    // bounds ||M||₂², including cancellation between Givens coefficients.
    let gram = |i: usize, j: usize| {
        let (mut lo, mut hi) = (0.0f64, 0.0f64);
        for row in matrix.iter().filter(|row| row[i] != 0.0 && row[j] != 0.0) {
            lo = row[i].mul_add(row[j], lo).next_down();
            hi = row[i].mul_add(row[j], hi).next_up();
        }
        lo.abs().max(hi.abs())
    };
    let norm_sq = (0..4).map(|i| (0..4).map(|j| gram(i, j))
        .filter(|x| *x > 0.0).fold(0.0, |sum, x| (sum + x).next_up()))
        .fold(0.0, f64::max);
    let l = (**basis * norm_sq.sqrt().next_up()).next_up();
    l.is_finite().then_some(l)
}

/// The search region for a surface: a cube of half-size `REACH` m about the world origin.
pub const REACH: f64 = 1024.0;
/// Bisect until a cell is at most this many metres.
pub const CELL: f64 = 1.0 / 16.0;
/// The breadth-first phase stops when its cells are 1/RESOLVE of the surface's extent.
pub const RESOLVE: f64 = 4.0;
pub const PAD: f64 = 1e-3;
pub const PAD_REL: f64 = 1e-4;

/// One row's derived world AABB and Lipschitz bound, and how many field evaluations it took.
pub struct Derived {
    pub lo: [f64; 3],
    pub hi: [f64; 3],
    pub l: f64,
    pub evals: u32,
}

type Cell = ([f64; 3], [f64; 3]);

/// Derives one row's bounds and L for a kind's `trace` query.
pub fn derive<'a>(ev: &mut Eval<'_, 'a, Iv>, trace: &'a FnDecl, kind: usize, row: usize, span: Span) -> Res<Derived> {
    let mut traced = Eval::new(ev.p, ev.types, std::mem::take(&mut ev.tables), ev.overrides);
    traced.luts = ev.luts;
    traced.time = ev.time.into();
    traced.steps = ev.steps;
    traced.cause = ev.cause.take();
    let result = derive_trace(&mut traced, trace, kind, row, span);
    ev.tables = traced.tables;
    ev.steps = traced.steps;
    ev.cause = traced.cause;
    result
}

fn derive_trace<'a>(ev: &mut Eval<'_, 'a, TraceIv>, trace: &'a FnDecl, kind: usize, row: usize, span: Span) -> Res<Derived> {
    let evals = std::cell::Cell::new(0u32);
    let once = |ev: &mut Eval<'_, 'a, TraceIv>, (lo, hi): Cell| -> Res<Iv> {
        evals.set(evals.get() + 1);
        let p = Val::vector((0..3).map(|i| Iv { lo: lo[i], hi: hi[i], l: 1.0 }.into()).collect(), 1.0);
        match ev.call_fn(trace, vec![Val::Row(kind, row), p], span)? {
            Val::S(s) => Ok(s.iv),
            other @ Val::Void | other @ Val::V(..) | other @ Val::B(_) | other @ Val::U(_) | other @ Val::I(_) | other @ Val::X(_) | other @ Val::Row(..) | other @ Val::MapRef(..) | other @ Val::Bsdf(_) => unreachable!("checked: trace returns f32, got {other:?}"),
        }
    };
    // The natural interval, tightened by the centred (mean value) form f(c) ± L·r with the cell's own derived L.
    // Both enclose f over the cell, so their intersection does; for a distance field it is near exact, where the
    // natural interval alone loses to the dependency problem (`pa` appears twice in `sd_capsule`).
    let field = |ev: &mut Eval<'_, 'a, TraceIv>, c: Cell| -> Res<Iv> {
        let iv = once(ev, c)?;
        // Decided already (or no finite L to centre with): skip the second evaluation.
        if iv.lo > 0.0 || iv.hi <= 0.0 || !iv.l.is_finite() {
            return Ok(iv);
        }
        let mid = [0, 1, 2].map(|i| 0.5 * (c.0[i] + c.1[i]));
        let at = once(ev, (mid, mid))?;
        let r = 0.5 * (0..3).map(|i| (c.1[i] - c.0[i]).powi(2)).sum::<f64>().sqrt();
        Ok(Iv { lo: iv.lo.max(at.lo - iv.l * r), hi: iv.hi.min(at.hi + iv.l * r), l: iv.l })
    };
    let split = |(lo, hi): Cell| -> Vec<Cell> {
        let mid = [0, 1, 2].map(|i| 0.5 * (lo[i] + hi[i]));
        (0..8)
            .map(|k| {
                let pick = |i: usize| if k >> i & 1 == 0 { (lo[i], mid[i]) } else { (mid[i], hi[i]) };
                let (a, b, c) = (pick(0), pick(1), pick(2));
                ([a.0, b.0, c.0], [a.1, b.1, c.1])
            })
            .collect()
    };
    let size = |(lo, hi): &Cell| (0..3).map(|i| hi[i] - lo[i]).fold(0.0, f64::max);
    let none = || Diag::new(
        Code::E212,
        span,
        format!("row {row}: the field has no surface within ±{REACH} m of the origin"),
        "check the row's values; a field that is positive everywhere draws nothing",
    );
    // Breadth first until the surface is resolved by ~RESOLVE cells across: those cells seed all six searches.
    // (A single-cell descent stalls when a row straddles a split plane of the search cube: every grid scene does.)
    let mut alive: Vec<Cell> = vec![([-REACH; 3], [REACH; 3])];
    loop {
        let (mut lo, mut hi) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
        for c in &alive {
            for i in 0..3 {
                lo[i] = lo[i].min(c.0[i]);
                hi[i] = hi[i].max(c.1[i]);
            }
        }
        let extent = (0..3).map(|i| hi[i] - lo[i]).fold(0.0, f64::max);
        let cell = alive.first().map_or(0.0, size);
        if alive.is_empty() || cell <= CELL || cell * RESOLVE <= extent {
            break;
        }
        let mut next = vec![];
        for c in alive.iter().flat_map(|c| split(*c)) {
            if field(ev, c)?.lo <= 0.0 {
                next.push(c);
            }
        }
        alive = next;
    }
    if alive.is_empty() {
        return Err(none());
    }
    // Leaves need not be finer than 1/64 of the surface's extent: a leaf is kept whole (sound), so a coarser leaf
    // only pads the bound, and a 77 m sand slab no longer costs millions of evaluations.
    let leaf = {
        let ext = (0..3).map(|i| alive.iter().map(|c| c.1[i]).fold(f64::NEG_INFINITY, f64::max) - alive.iter().map(|c| c.0[i]).fold(f64::INFINITY, f64::min)).fold(0.0, f64::max);
        CELL.max(ext / 64.0)
    };
    let mut lo = [0.0; 3];
    let mut hi = [0.0; 3];
    for axis in 0..3 {
        for sign in [1.0f64, -1.0] {
            let mut best = f64::NEG_INFINITY;
            let mut stack = alive.clone();
            stack.sort_by(|a, b| {
                let k = |x: &Cell| if sign > 0.0 { x.1[axis] } else { -x.0[axis] };
                k(a).total_cmp(&k(b))
            });
            while let Some(c) = stack.pop() {
                let key = if sign > 0.0 { c.1[axis] } else { -c.0[axis] };
                if key <= best {
                    continue;
                }
                let iv = field(ev, c)?;
                if iv.lo > 0.0 {
                    continue;
                }
                if iv.hi <= 0.0 || size(&c) <= leaf {
                    best = key;
                    continue;
                }
                let mut kids = split(c);
                kids.sort_by(|a, b| {
                    let k = |x: &Cell| if sign > 0.0 { x.1[axis] } else { -x.0[axis] };
                    k(a).total_cmp(&k(b))
                });
                stack.extend(kids);
            }
            if best == f64::NEG_INFINITY {
                return Err(none());
            }
            if best.abs() >= REACH {
                return Err(Diag::new(
                    Code::E212,
                    span,
                    format!("row {row}: the surface reaches the search limit ±{REACH} m, so it has no finite bound"),
                    "bound the shape (intersect with `sd_box`), or keep it within the search region",
                ));
            }
            if sign > 0.0 {
                hi[axis] = best;
            } else {
                lo[axis] = -best;
            }
        }
    }
    for i in 0..3 {
        let pad = PAD + PAD_REL * (hi[i] - lo[i]);
        lo[i] -= pad;
        hi[i] += pad;
    }
    ev.cause = None;
    ev.vector_bound_changed = false;
    let l = field(ev, (lo, hi))?.l;
    if !l.is_finite() {
        let (at, why) = ev.cause.clone().unwrap_or((span, "unbounded".into()));
        return Err(Diag::new(
            Code::E211,
            span,
            format!("sphere tracer requires a proven Lipschitz bound; row {row} derives `Unbounded`"),
            "clamp the denominator away from zero, keep branches out of the field, or move the term to `material`",
        )
        .note(at, why));
    }
    let l = l.max(1e-6);
    // The row table stores f32. Preserve a new vector proof through that conversion.
    let nearest = l as f32;
    let l = if ev.vector_bound_changed && f64::from(nearest) < l {
        f64::from(nearest.next_up())
    } else {
        l
    };
    Ok(Derived { lo, hi, l, evals: evals.get() })
}

/// Cells per side of the (u, v) square when bounding a parametric surface.
pub const SURFACE_CELLS: usize = 16;

/// A surface's bound: the union of the interval images of a `SURFACE_CELLS`² split of the unit square (each image
/// encloses its patch, so the union encloses the surface). No L: a surface is rasterised, never traced.
pub fn derive_surface<'a>(ev: &mut Eval<'_, 'a, Iv>, surface: &'a FnDecl, kind: usize, row: usize, span: Span) -> Res<Derived> {
    let n = SURFACE_CELLS;
    let (mut lo, mut hi) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
    for i in 0..n {
        for j in 0..n {
            let iv = |k: usize| Iv { lo: k as f64 / n as f64, hi: (k + 1) as f64 / n as f64, l: 0.0 };
            let Val::V(c, _) = ev.call_fn(surface, vec![Val::Row(kind, row), Val::S(iv(i)), Val::S(iv(j))], span)? else {
                unreachable!("checked: surface returns a point")
            };
            for a in 0..3 {
                lo[a] = lo[a].min(c[a].lo);
                hi[a] = hi[a].max(c[a].hi);
            }
        }
    }
    if (0..3).any(|a| !(hi[a] - lo[a]).is_finite()) {
        return Err(Diag::new(Code::E212, span, format!("row {row}: the surface has no finite bound over the unit square"), "keep the surface's terms bounded (no division by a value that may be 0)"));
    }
    for i in 0..3 {
        let pad = PAD + PAD_REL * (hi[i] - lo[i]);
        lo[i] -= pad;
        hi[i] += pad;
    }
    Ok(Derived { lo, hi, l: 0.0, evals: (n * n) as u32 })
}
