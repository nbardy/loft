//! Parse and validate WGSL with the caller's capabilities and diagnostic policy.
use naga::{Module, WithSpan, front::wgsl::{Frontend, Options, ParseError}, valid::{Capabilities, ModuleInfo, ValidationError, ValidationFlags, Validator}};

#[derive(Debug)]
pub enum Error {
    Parse(ParseError),
    Validate(Box<WithSpan<ValidationError>>),
}

impl Error {
    pub fn emit_to_string(&self, source: &str) -> String {
        match self {
            Self::Parse(error) => error.emit_to_string(source),
            Self::Validate(error) => error.emit_to_string(source),
        }
    }
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Parse(error) => std::fmt::Display::fmt(error, f),
            Self::Validate(error) => std::fmt::Display::fmt(error, f),
        }
    }
}

pub fn validate(source: &str, validator: &mut Validator) -> Result<(Module, ModuleInfo), Error> {
    let module = parse(source, Capabilities::all()).map_err(Error::Parse)?;
    let info = validator.validate(&module).map_err(|e| Error::Validate(Box::new(e)))?;
    Ok((module, info))
}

/// Parse and validate WGSL against an exact capability set (enforcing both `enable` directives and IR rules).
pub fn validate_with_caps(source: &str, capabilities: Capabilities) -> Result<(Module, ModuleInfo), Error> {
    let module = parse(source, capabilities).map_err(Error::Parse)?;
    let info = Validator::new(ValidationFlags::all(), capabilities)
        .validate(&module)
        .map_err(|e| Error::Validate(Box::new(e)))?;
    Ok((module, info))
}

/// Parse with the extensions granted by the caller, preserving the module for reflection and compilation.
pub fn parse(source: &str, capabilities: Capabilities) -> Result<Module, ParseError> {
    let mut options = Options::new();
    options.capabilities = capabilities;
    Frontend::new_with_options(options).parse(source)
}
