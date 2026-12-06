pub mod engine;
pub mod gorilla;
pub mod silverback;
pub mod singing;
pub mod volcano;

use crate::{
    primitives::{junction::Load, waveguide::Tract},
    tier2::{PoseIr, Realization},
};

/// A baked receiver replaces the analytic tract. Without a bake, the
/// analytic passive port and the geometric tract share a series flow.
pub(crate) enum VocalLoad<const N: usize> {
    Analytic { duct: Tract<N>, port: Realization },
    Baked(PoseIr),
}

impl<const N: usize> VocalLoad<N> {
    fn new(duct: Tract<N>, baked: Option<PoseIr>, rate: u32) -> Self {
        match baked {
            Some(port) => Self::Baked(port),
            None => Self::Analytic {
                duct,
                port: Realization::analytic(rate, 20_000.0),
            },
        }
    }

    fn pose(&mut self, areas: [f64; N], jaw: f64, branch: f64) {
        match self {
            Self::Analytic { duct, port } => {
                duct.set_areas(areas, branch);
                port.pose(jaw, branch);
            }
            Self::Baked(port) => port.pose(jaw, branch),
        }
    }

    fn load(&self) -> (Load, Load) {
        match self {
            Self::Analytic { duct, port } => {
                let l = duct.load();
                let p = port.load();
                (
                    Load {
                        free_pressure: l.free_pressure + p.free_pressure,
                        impedance: l.impedance + p.impedance,
                    },
                    p,
                )
            }
            Self::Baked(port) => {
                let p = port.load();
                (p, p)
            }
        }
    }

    fn advance(&mut self, baked_load: Load, flow: f64) -> f64 {
        match self {
            Self::Analytic { duct, port } => {
                port.advance_flow(baked_load, flow);
                duct.advance(flow)
            }
            Self::Baked(port) => port.advance_flow(baked_load, flow),
        }
    }
}
