//! Texture declarations lower into an ordinary compute pass and an optional mip pass.
use crate::{Prog, program::ShaderModule, shader::naga_module_from_ir};
pub use loft_emit::bake_tex::Clock;
use loft_ir::{Res, Sources, BindAccess, DispatchExtent, ModuleId, PassBinding, PassDecl, PassId, PassRun, QueueClass, TableId, execution::ImageStorage};
pub use loft_parse::ast::TexDim;
use loft_parse::ast::BakeDecl;
use naga::StorageFormat;

const FORMATS: [(&str, StorageFormat, ImageStorage); 5] = [
    ("r8unorm", StorageFormat::R8Unorm, ImageStorage::R8Unorm),
    ("r16float", StorageFormat::R16Float, ImageStorage::R16Float),
    ("r32float", StorageFormat::R32Float, ImageStorage::R32Float),
    ("rgba8unorm", StorageFormat::Rgba8Unorm, ImageStorage::Rgba8Unorm),
    ("rgba16float", StorageFormat::Rgba16Float, ImageStorage::Rgba16Float),
];

#[derive(Clone, Debug)]
pub struct Bake {
    pub name: String,
    pub dim: TexDim,
    pub format: StorageFormat,
    pub clock: Clock,
    pub mips: bool,
    pub module: usize,
    pub rows_per_invocation: u32,
}

pub(crate) fn bake_module(p: &Prog, types: &[loft_parse::ast::Ty], decl: &BakeDecl, module: usize) -> Res<(Bake, String)> {
    let (bake, shader) = bake_shader(p, types, decl, module, None)?;
    Ok((bake, shader.wgsl))
}

/// Keep the IR alongside the source at callers that accept a shader module.
pub(crate) fn bake_shader(
    p: &Prog<'_>, types: &[loft_parse::ast::Ty], decl: &BakeDecl, module: usize, src: Option<&Sources>,
) -> Res<(Bake, ShaderModule)> {
    let (_, format, _) = FORMATS.into_iter().find(|(n, _, _)| *n == decl.format.name).expect("parser checks the bake format");
    let (clock, rows_per_invocation, lowered) = loft_emit::naga_ir::lower_bake(p, types, decl)?;
    let name = &decl.texel.name;
    let (shader, _) = naga_module_from_ir(&name.name, lowered, name.span, src)?;
    Ok((Bake { name: name.name.clone(), dim: decl.dim, format, clock, mips: decl.mips, module, rows_per_invocation }, shader))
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
            run: PassRun::Compute {
                module: ModuleId(self.module as u32), entry: "bake".into(),
                dispatch: DispatchExtent::Fixed(std::array::from_fn(|i| size[i].div_ceil(group[i]))),
            },
        }];
        if self.mip_count() > 1 {
            passes.push(PassDecl {
                id: PassId(first.0 + 1), wave: 1, queue: QueueClass::Graphics, bindings: Box::new([]),
                run: PassRun::GenerateMips { texture: table },
            });
        }
        passes
    }
}
