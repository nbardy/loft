// ABI of the state returned by the Loft bend solver in custom compute passes.
struct SoftLimb { axis: vec3f, side: vec3f, upper: vec3f, lower: vec3f }
alias loft_type_SoftLimb = SoftLimb;
