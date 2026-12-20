//! Texture declarations lower into an ordinary compute pass and an optional mip pass.
use crate::{Prog, fail, program::ShaderModule, shader::naga_module_from_ir};
pub use loft_emit::bake_tex::Clock;
use loft_eval::{eval::RowVal, stage0};
use loft_ir::{
    BindAccess, Code, DispatchExtent, ModuleId, PassBinding, PassDecl, PassId, PassRun, QueueClass, Res, Sources, TableId,
    execution::{DIRTY_FLAG_CAMERA, DIRTY_FLAG_CUT, DIRTY_FLAG_FIRST_FRAME, DIRTY_FLAG_VIEWPORT, ImageStorage, PassTrigger},
};
pub use loft_parse::ast::TexDim;
use loft_parse::ast::{BakeDecl, ScheduleTrigger};
use naga::StorageFormat;

const FORMATS: [(&str, StorageFormat, ImageStorage); 5] = [
    ("r8unorm", StorageFormat::R8Unorm, ImageStorage::R8Unorm), ("r16float", StorageFormat::R16Float, ImageStorage::R16Float),
    ("r32float", StorageFormat::R32Float, ImageStorage::R32Float), ("rgba8unorm", StorageFormat::Rgba8Unorm, ImageStorage::Rgba8Unorm),
    ("rgba16float", StorageFormat::Rgba16Float, ImageStorage::Rgba16Float),
];

#[derive(Clone, Debug)]
pub struct Bake {
    pub name: String, pub dim: TexDim, pub format: StorageFormat, pub clock: Clock,
    pub trigger: Option<PassTrigger>,
    pub mips: bool, pub module: usize, pub rows_per_invocation: u32,
}

fn eval_u32_stage0(p: &Prog<'_>, types: &[loft_parse::ast::Ty], overrides: &[(String, f64)], e: &loft_parse::ast::Expr) -> Res<u32> {
    let mut scratch = types.to_vec();
    match stage0(p, &mut scratch, e, overrides)? {
        RowVal::U(n) => Ok(n),
        RowVal::I(n) if n >= 0 => Ok(n as u32),
        RowVal::F(n) if n.fract() == 0.0 && (0.0..=f64::from(u32::MAX)).contains(&f64::from(n)) => Ok(n as u32),
        RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => {
            fail(Code::E602, e.span, "invalid trigger cadence integer", "use a nonnegative integer expression")
        }
    }
}

/// Lower a texture bake directly to Naga IR alongside its WGSL representation.
pub(crate) fn bake_shader(
    p: &Prog<'_>,
    types: &[loft_parse::ast::Ty],
    overrides: &[(String, f64)],
    decl: &BakeDecl,
    module: usize,
    src: Option<&Sources>,
) -> Res<(Bake, ShaderModule)> {
    let (_, format, _) = FORMATS.into_iter().find(|(n, _, _)| *n == decl.format.name).expect("parser checks the bake format");
    let (clock, rows_per_invocation, lowered) = loft_emit::naga_ir::lower_bake(p, types, decl)?;
    let trigger = match decl.effective_trigger() {
        ScheduleTrigger::Load => None,
        ScheduleTrigger::Dirty(names) => {
            let (mut params, mut flags) = (Vec::new(), 0u8);
            for ident in &names {
                match ident.name.as_str() {
                    "viewport" => flags |= DIRTY_FLAG_VIEWPORT,
                    "camera" => flags |= DIRTY_FLAG_CAMERA,
                    "cut" => flags |= DIRTY_FLAG_CUT,
                    "first_frame" => flags |= DIRTY_FLAG_FIRST_FRAME,
                    other => if let Some(word) = p.param_word(other) { params.push(word); }
                }
            }
            (flags != 0).then_some(PassTrigger::Dirty { params, tables: Vec::new(), flags })
        }
        ScheduleTrigger::Every { period, phase, span } => {
            let period = eval_u32_stage0(p, types, overrides, &period)?;
            if period == 0 {
                return fail(Code::E602, span, "on every(N) requires N >= 1", "use a positive integer period");
            }
            let phase = match &phase {
                Some(e) => eval_u32_stage0(p, types, overrides, e)?,
                None => 0,
            };
            if phase >= period {
                return fail(Code::E602, span, format!("on every({period}, phase: {phase}) requires phase < period"), "use a phase in 0..period");
            }
            Some(PassTrigger::Every { period, phase })
        }
    };
    let (shader, _) = naga_module_from_ir(&decl.texel.name.name, lowered, decl.texel.name.span, src)?;
    Ok((Bake { name: decl.texel.name.name.clone(), dim: decl.dim, format, clock, trigger, mips: decl.mips, module, rows_per_invocation }, shader))
}

impl Bake {
    pub fn size(&self) -> [u32; 3] { loft_emit::bake_tex::size(self.dim) }
    pub fn workgroup(&self) -> [u32; 3] { loft_emit::bake_tex::workgroup(self.dim) }

    pub fn mip_count(&self) -> u32 {
        if !self.mips { return 1; }
        let [w, h, d] = self.size();
        let side = match self.dim { TexDim::D2(..) | TexDim::Cube(_) => w.max(h), TexDim::D3(..) => w.max(h).max(d) };
        u32::BITS - side.leading_zeros()
    }

    pub(crate) fn storage(&self) -> Result<ImageStorage, String> {
        FORMATS.into_iter().find(|(_, f, _)| *f == self.format).map(|(_, _, s)| s).ok_or_else(|| "unsupported bake image format".into())
    }

    pub fn passes(&self, table: TableId, first: PassId) -> Vec<PassDecl> {
        let (size, mut group) = (self.size(), self.workgroup());
        group[1] *= self.rows_per_invocation;
        let mut passes = vec![PassDecl {
            id: first, wave: 0, queue: QueueClass::Graphics,
            bindings: Box::new([PassBinding { group: 3, slot: 0, resource: table, access: BindAccess::StorageTex }]),
            run: PassRun::Compute { module: ModuleId(self.module as u32), entry: "bake".into(), dispatch: DispatchExtent::Fixed(std::array::from_fn(|i| size[i].div_ceil(group[i]))) },
        }];
        if self.mip_count() > 1 {
            passes.push(PassDecl { id: PassId(first.0 + 1), wave: 1, queue: QueueClass::Graphics, bindings: Box::new([]), run: PassRun::GenerateMips { texture: table } });
        }
        passes
    }
}
