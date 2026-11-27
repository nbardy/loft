use loft_wgpu::{
    error::RunnerError,
    ray_query::{TriangleMeshInput, validate_tlas_instance},
};

const POSITIONS: [[f32; 3]; 3] = [[0., 0., 0.], [1., 0., 0.], [0., 1., 0.]];
const INDICES: [u32; 3] = [0, 1, 2];
const IDENTITY: [f32; 12] = [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0.];

#[test]
fn validates_triangle_inputs_without_a_device() {
    assert_eq!(TriangleMeshInput { positions: &POSITIONS, indices: &INDICES }.validate(), Ok(()));
    for (positions, indices) in [
        (&[][..], &[][..]),
        (&POSITIONS[..], &[][..]),
        (&POSITIONS[..], &[0, 1]),
        (&[[f32::NAN, 0., 0.]][..], &[0, 0, 0]),
        (&POSITIONS[..], &[0, 1, 3]),
    ] {
        assert_eq!(
            TriangleMeshInput { positions, indices }.validate(),
            Err(RunnerError::AbiMismatch),
        );
    }
}

#[test]
fn validates_tlas_instance_data_without_a_device() {
    assert_eq!(validate_tlas_instance(&IDENTITY, 0x00ff_ffff), Ok(()));
    let mut transform = IDENTITY;
    transform[11] = f32::INFINITY;
    assert_eq!(validate_tlas_instance(&transform, 0), Err(RunnerError::AbiMismatch));
    assert_eq!(validate_tlas_instance(&IDENTITY, 0x0100_0000), Err(RunnerError::AbiMismatch));
}

#[cfg(not(target_arch = "wasm32"))]
pub mod native {
    use super::*;
    use loft_wgpu::ray_query::{
        TlasInstanceDesc, build_triangle_blas, create_dynamic_tlas, has_triangle_capacity, update_tlas,
    };
    use std::{future::Future, pin::pin, task::{Context, Poll, Waker}};
    use wgpu as gpu;

    fn ready<F: Future>(future: F) -> F::Output {
        // wgpu-core's native adapter and device requests return ready futures.
        match pin!(future).poll(&mut Context::from_waker(Waker::noop())) {
            Poll::Ready(value) => value,
            Poll::Pending => panic!("expected a synchronous native wgpu request"),
        }
    }

    #[test]
    fn triangle_blas_and_tlas_require_the_device_feature() {
        let instance = gpu::Instance::new(gpu::InstanceDescriptor::new_without_display_handle_from_env());
        let Ok(adapter) = ready(instance.request_adapter(&Default::default())) else { return };
        let (device, queue) = ready(adapter.request_device(&Default::default())).unwrap();
        assert!(!has_triangle_capacity(&device, POSITIONS.len(), INDICES.len()));
        assert!(matches!(
            build_triangle_blas(&device, &queue, TriangleMeshInput { positions: &POSITIONS, indices: &INDICES }),
            Err(RunnerError::Unsupported(_)),
        ));
        assert!(matches!(create_dynamic_tlas(&device, 2), Err(RunnerError::Unsupported(_))));
    }

    /// GPU smoke test for a native harness that owns a wgpu experimental opt-in token.
    /// The token constructor in wgpu 30 requires the host's explicit unsafe opt-in.
    pub fn triangle_blas_and_dynamic_tlas(adapter: &gpu::Adapter, opt_in: gpu::ExperimentalFeatures) {
        let feature = gpu::Features::EXPERIMENTAL_RAY_QUERY;
        if !adapter.features().contains(feature) {
            return;
        }
        let (device, queue) = ready(adapter.request_device(&gpu::DeviceDescriptor {
            required_features: feature,
            required_limits: loft_wgpu::ray_query::limits(gpu::Limits::default(), adapter.limits()),
            experimental_features: opt_in,
            ..Default::default()
        })).unwrap();

        let mesh = TriangleMeshInput { positions: &POSITIONS, indices: &INDICES };
        let triangle = build_triangle_blas(&device, &queue, mesh).unwrap();
        assert_eq!((triangle.vertex_count, triangle.index_count), (3, 3));
        let mut tlas = create_dynamic_tlas(&device, 2).unwrap();
        let mut translated = IDENTITY;
        translated[3] = 2.;
        let instances = [
            TlasInstanceDesc { blas: &triangle.blas, transform: IDENTITY, custom_data: 1, mask: 0xff },
            TlasInstanceDesc { blas: &triangle.blas, transform: translated, custom_data: 0x00ff_ffff, mask: 0x80 },
        ];

        let mut encoder = device.create_command_encoder(&Default::default());
        update_tlas(&device, &mut encoder, &mut tlas, &instances).unwrap();
        queue.submit([encoder.finish()]);
        let moved = tlas[1].as_ref().unwrap();
        assert_eq!(moved.transform, translated);
        assert_eq!(moved.custom_data, 0x00ff_ffff);
        assert_eq!(moved.mask, 0x80);

        let mut encoder = device.create_command_encoder(&Default::default());
        let invalid = [
            TlasInstanceDesc { custom_data: 3, ..instances[0] },
            TlasInstanceDesc { custom_data: 0x0100_0000, ..instances[1] },
        ];
        assert_eq!(
            update_tlas(&device, &mut encoder, &mut tlas, &invalid),
            Err(RunnerError::AbiMismatch),
        );
        assert_eq!(tlas[0].as_ref().unwrap().custom_data, 1);
        update_tlas(&device, &mut encoder, &mut tlas, &instances[1..]).unwrap();
        queue.submit([encoder.finish()]);
        assert_eq!(tlas[0].as_ref().unwrap().transform, translated);
        assert!(tlas[1].is_none());
        device.poll(gpu::PollType::wait_indefinitely()).unwrap();
    }
}
