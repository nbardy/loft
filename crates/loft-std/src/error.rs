#[derive(Debug, PartialEq, Eq)]
pub enum RunnerError {
    UnknownInstance,
    UnknownResource,
    AbiMismatch,
    Readback,
    Bundle(loft_format::bundle::BundleError),
    Capacity,
    InvalidShader(String),
    Unsupported(&'static str),
    TextureAccess { format: String, access: String },
}
impl From<crate::bundle::InvalidResources> for RunnerError {
    fn from(error: crate::bundle::InvalidResources) -> Self {
        use crate::bundle::InvalidResources;
        match error {
            InvalidResources::Layout => Self::AbiMismatch,
            InvalidResources::AttachmentCount => Self::Unsupported("multiple host attachments of one kind"),
        }
    }
}
pub type Result<T> = std::result::Result<T, RunnerError>;
impl From<crate::events::InvalidOutbox> for RunnerError {
    fn from(_: crate::events::InvalidOutbox) -> Self {
        Self::AbiMismatch
    }
}
/// What each refusal of the shared plan reader was before it existed, so no host's public result changes. The
/// error types here are unit or `&'static str` variants, so the `LinkError` text cannot ride along; `{:?}` of the
/// `LinkError` is what `loft show --plan` and `loft_std::linked::link` callers get.
impl From<crate::linked::LinkError> for RunnerError {
    fn from(error: crate::linked::LinkError) -> Self {
        use crate::linked::LinkError::*;
        match error {
            ModuleTarget(_) => Self::Unsupported("shader target"),
            ConditionalLoop(_) => Self::Unsupported("conditional loop requires shader lowering"),
            VertexAttributes(_) => Self::Unsupported("vertex attributes require a layout; use storage vertex pulling"),
            UnknownModule { .. } | UnknownTable { .. } => Self::UnknownResource,
            WebBaseline { .. } => Self::Unsupported("browser baseline"),
            DuplicatePass(_) | DuplicateModule(_) | BindingGroup { .. } | DuplicateSlot { .. } | Extent(_) | DrawOffset(_)
            | IndexFormat { .. } | Targets(_) | Descriptor | Initializer(_) | UnknownPass(_) | View { .. } => Self::AbiMismatch,
        }
    }
}
