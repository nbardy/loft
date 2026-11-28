//! Portable Loft bundle and replay codecs, plus WGSL parsing and validation.
//!
//! LOFTB001 preserves Naga IR tags and payloads as opaque data. The runtime
//! accepts these modules in memory through its separate loading API.

pub mod bundle;
pub mod replay;
pub mod wgsl;
