use serde_json::{Value, json};
use std::{
    env,
    error::Error,
    f64::consts::PI,
    fs::{self, File},
    io::{BufWriter, Write},
    path::{Path, PathBuf},
    sync::mpsc,
    time::Instant,
};
use wgpu::util::DeviceExt;

type Result<T> = std::result::Result<T, Box<dyn Error>>;
type Quad = [f32; 4];
const C: f64 = 343.0;
const RHO: f64 = 1.204;
const SPONGE: f64 = 62_000.0;
const PORT_AREA: f64 = PI * 0.021 * 0.021;
const MIC_DISTANCE: f32 = 0.060;
const OUT: &str = "/Users/nicholasbardy/git/loft/out/audio_m0_fdtd3d";
const FDTD: &str = include_str!("../../../stdlib/audio/core/fdtd3d.wgsl");
const LARYNX: &str = include_str!("../../../stdlib/audio/core/larynx_2mass.wgsl");
const ANATOMY: &str = include_str!("../../../stdlib/audio/bio/gorilla_anatomy_3d.wgsl");
const VOXELIZER: &str = include_str!("../../../stdlib/audio/core/sdf_voxelizer.wgsl");

#[derive(Clone, Copy)]
struct Grid {
    n: [usize; 3],
    dx: f64,
    rate: usize,
}

impl Grid {
    fn checked(n: [usize; 3], dx: f64, rate: usize) -> Result<Self> {
        let s = C / (dx * rate as f64);
        let limit = 1.0 / 3.0_f64.sqrt();
        if !dx.is_finite() || dx <= 0.0 || !s.is_finite() || s >= limit {
            return Err(format!(
                "CFL rejected {dx} m at {rate} Hz: S={s:.9}, require S < {limit:.9}"
            )
            .into());
        }
        if !rate.is_multiple_of(48_000) || n.contains(&0) {
            return Err("a nonempty grid and integral decimation to 48 kHz are required".into());
        }
        Ok(Self { n, dx, rate })
    }

    fn cells(self) -> usize {
        self.n.iter().product()
    }
    fn h(self) -> f64 {
        1.0 / self.rate as f64
    }
    fn compliance(self) -> f64 {
        self.dx.powi(3) / (RHO * C * C)
    }
    fn inertance(self) -> f64 {
        RHO / self.dx
    }
    fn index(self, [x, y, z]: [usize; 3]) -> usize {
        x + self.n[0] * (y + self.n[1] * z)
    }
    fn coord(self, i: usize) -> [usize; 3] {
        let [nx, ny, _] = self.n;
        [i % nx, i / nx % ny, i / (nx * ny)]
    }
    fn metres(self, axis: usize, i: usize) -> f64 {
        (i as f64 + 0.5 - self.n[axis] as f64 / 2.0) * self.dx
    }
    fn nearest(self, axis: usize, metres: f64) -> usize {
        (metres / self.dx + self.n[axis] as f64 / 2.0).floor() as usize
    }
    fn mic(self, x: f64, y: f64, z: f64) -> usize {
        self.index([self.nearest(0, x), self.nearest(1, y), self.nearest(2, z)])
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Drive {
    Stencil,
    Closed,
    Valve,
    IncidentWave,
}

impl Drive {
    fn code(self) -> f32 {
        match self {
            Self::Stencil => 0.0,
            Self::Closed => 1.0,
            Self::Valve => 2.0,
            Self::IncidentWave => 3.0,
        }
    }
}

#[derive(Clone, Copy)]
struct Pose {
    jaw: f32,
    sac: f32,
    lung: f32,
}

const REST: Pose = Pose {
    jaw: 0.6,
    sac: 4.0,
    lung: 2050.0,
};

fn bytes(words: impl IntoIterator<Item = f32>) -> Vec<u8> {
    words.into_iter().flat_map(f32::to_le_bytes).collect()
}

fn floats(data: &[u8]) -> impl Iterator<Item = f32> + '_ {
    data.chunks_exact(4)
        .map(|word| f32::from_le_bytes(word.try_into().unwrap()))
}

fn quads(data: &[u8]) -> Vec<Quad> {
    data.chunks_exact(16)
        .map(|row| {
            let mut values = floats(row);
            std::array::from_fn(|_| values.next().unwrap())
        })
        .collect()
}

struct Gpu {
    device: wgpu::Device,
    queue: wgpu::Queue,
    name: String,
    layouts: [wgpu::BindGroupLayout; 3],
    flow: wgpu::ComputePipeline,
    predict: wgpu::ComputePipeline,
    solve: wgpu::ComputePipeline,
    correct: wgpu::ComputePipeline,
    voxel: wgpu::ComputePipeline,
}

impl Gpu {
    fn new() -> Result<Self> {
        let instance =
            wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle_from_env());
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            ..Default::default()
        }))?;
        let (device, queue) = pollster::block_on(adapter.request_device(&Default::default()))?;
        let layout = |count, read_only| {
            let entries: Vec<_> = (0..count)
                .map(|binding| wgpu::BindGroupLayoutEntry {
                    binding,
                    visibility: wgpu::ShaderStages::COMPUTE,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Storage { read_only },
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                })
                .collect();
            device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
                label: None,
                entries: &entries,
            })
        };
        let layouts = [layout(0, true), layout(2, true), layout(6, false)];
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("pressure-flow tables"),
            bind_group_layouts: &layouts.each_ref().map(Some),
            immediate_size: 0,
        });
        let module = |label, source: &str| -> Result<wgpu::ShaderModule> {
            let ir = naga::front::wgsl::parse_str(source).map_err(|e| e.emit_to_string(source))?;
            naga::valid::Validator::new(
                naga::valid::ValidationFlags::all(),
                naga::valid::Capabilities::default(),
            )
            .validate(&ir)
            .map_err(|e| e.emit_to_string(source))?;
            Ok(device.create_shader_module(wgpu::ShaderModuleDescriptor {
                label: Some(label),
                source: wgpu::ShaderSource::Naga(std::borrow::Cow::Owned(ir)),
            }))
        };
        let stencil = module(
            "staggered acoustics",
            &[FDTD, ANATOMY, VOXELIZER].join("\n"),
        )?;
        let larynx = module("two-stage larynx", LARYNX)?;
        let pipeline = |module, entry_point| {
            device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
                label: Some(entry_point),
                layout: Some(&pipeline_layout),
                module,
                entry_point: Some(entry_point),
                compilation_options: Default::default(),
                cache: None,
            })
        };
        Ok(Self {
            name: format!(
                "{} ({:?})",
                adapter.get_info().name,
                adapter.get_info().backend
            ),
            flow: pipeline(&stencil, "advance_flow"),
            predict: pipeline(&stencil, "predict_pressure"),
            solve: pipeline(&larynx, "solve_port"),
            correct: pipeline(&stencil, "correct_pressure"),
            voxel: pipeline(&stencil, "voxelize"),
            device,
            queue,
            layouts,
        })
    }

    fn encoder(&self) -> wgpu::CommandEncoder {
        self.device.create_command_encoder(&Default::default())
    }

    fn staging(&self, size: u64) -> wgpu::Buffer {
        self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("measurement readback"),
            size,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        })
    }

    fn wait(&self) -> Result<()> {
        self.device
            .poll(wgpu::PollType::wait_indefinitely())
            .map_err(|e| format!("{e:?}"))?;
        Ok(())
    }

    fn map(&self, buffer: &wgpu::Buffer) -> Result<Vec<u8>> {
        let slice = buffer.slice(..);
        let (sender, receiver) = mpsc::channel();
        slice.map_async(wgpu::MapMode::Read, move |result| {
            let _ = sender.send(result);
        });
        self.wait()?;
        receiver.recv()??;
        let data = slice.get_mapped_range()?.to_vec();
        buffer.unmap();
        Ok(data)
    }

    fn read(&self, buffer: &wgpu::Buffer) -> Result<Vec<u8>> {
        let staging = self.staging(buffer.size());
        let mut encoder = self.encoder();
        encoder.copy_buffer_to_buffer(buffer, 0, &staging, 0, buffer.size());
        self.queue.submit([encoder.finish()]);
        self.map(&staging)
    }
}

struct Simulation<'a> {
    gpu: &'a Gpu,
    grid: Grid,
    drive: Drive,
    groups: [wgpu::BindGroup; 3],
    control: wgpu::Buffer,
    pressure: wgpu::Buffer,
    flow: wgpu::Buffer,
    material: wgpu::Buffer,
    state: wgpu::Buffer,
    probes: wgpu::Buffer,
}

impl<'a> Simulation<'a> {
    fn new(
        gpu: &'a Gpu,
        grid: Grid,
        drive: Drive,
        steps: usize,
        port: &[[f32; 4]],
        mic: [usize; 3],
    ) -> Self {
        let usage = wgpu::BufferUsages::STORAGE
            | wgpu::BufferUsages::COPY_SRC
            | wgpu::BufferUsages::COPY_DST;
        let buffer = |label, size| {
            gpu.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size,
                usage,
                mapped_at_creation: false,
            })
        };
        let control = gpu
            .device
            .create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("Grid"),
                usage,
                contents: &bytes(
                    [
                        [
                            grid.n[0] as f32,
                            grid.n[1] as f32,
                            grid.n[2] as f32,
                            drive.code(),
                        ],
                        [grid.dx as f32, grid.h() as f32, C as f32, RHO as f32],
                        [REST.jaw, REST.sac, REST.lung, 0.0],
                        [
                            mic[0] as f32,
                            mic[1] as f32,
                            mic[2] as f32,
                            PORT_AREA as f32,
                        ],
                        [(SPONGE * 0.0075 / grid.dx) as f32, 105.0, 0.0, 0.0],
                        [grid.coord(port[0][0] as usize)[2] as f32, 0.0, 0.0, 0.0],
                    ]
                    .into_iter()
                    .flatten(),
                ),
            });
        let weights = gpu
            .device
            .create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("PortWeights"),
                usage,
                contents: &bytes(port.iter().flatten().copied()),
            });
        let pressure = buffer("Pressure", grid.cells() as u64 * 4);
        let flow = buffer("Flow", grid.cells() as u64 * 16);
        let material = buffer("Material", grid.cells() as u64 * 16);
        let state = buffer("PortState", 80);
        let probes = buffer("Probes", steps as u64 * 16);
        let midpoints = buffer("PortMidpoints", (grid.n[0] * grid.n[1]) as u64 * 16);
        let group = |index: usize, buffers: &[&wgpu::Buffer]| {
            let entries: Vec<_> = buffers
                .iter()
                .enumerate()
                .map(|(binding, buffer)| wgpu::BindGroupEntry {
                    binding: binding as u32,
                    resource: buffer.as_entire_binding(),
                })
                .collect();
            gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: None,
                layout: &gpu.layouts[index],
                entries: &entries,
            })
        };
        let groups = [
            group(0, &[]),
            group(1, &[&control, &weights]),
            group(
                2,
                &[&pressure, &flow, &material, &state, &probes, &midpoints],
            ),
        ];
        Self {
            gpu,
            grid,
            drive,
            groups,
            control,
            pressure,
            flow,
            material,
            state,
            probes,
        }
    }

    fn pass<'b>(&'b self, encoder: &'b mut wgpu::CommandEncoder) -> wgpu::ComputePass<'b> {
        let mut pass = encoder.begin_compute_pass(&Default::default());
        for (index, group) in self.groups.iter().enumerate() {
            pass.set_bind_group(index as u32, group, &[]);
        }
        pass
    }

    fn dispatch_grid(&self, pass: &mut wgpu::ComputePass<'_>) {
        let n = self.grid.n;
        pass.dispatch_workgroups(
            n[0].div_ceil(8) as u32,
            n[1].div_ceil(4) as u32,
            n[2].div_ceil(4) as u32,
        );
    }

    fn pose(&self, pose: Pose) {
        self.gpu.queue.write_buffer(
            &self.control,
            32,
            &bytes([pose.jaw, pose.sac, pose.lung, 0.0]),
        );
    }

    fn encode_voxelize(&self, encoder: &mut wgpu::CommandEncoder) {
        let mut pass = self.pass(encoder);
        pass.set_pipeline(&self.gpu.voxel);
        self.dispatch_grid(&mut pass);
    }

    fn encode_steps(&self, encoder: &mut wgpu::CommandEncoder, count: usize) {
        let mut pass = self.pass(encoder);
        for _ in 0..count {
            pass.set_pipeline(&self.gpu.flow);
            self.dispatch_grid(&mut pass);
            pass.set_pipeline(&self.gpu.predict);
            self.dispatch_grid(&mut pass);
            if self.drive != Drive::Stencil {
                pass.set_pipeline(&self.gpu.solve);
                pass.dispatch_workgroups(1, 1, 1);
                pass.set_pipeline(&self.gpu.correct);
                pass.dispatch_workgroups(1, 1, 1);
            }
        }
    }

    fn batch(&self, steps: usize, voxelize: bool) -> Result<()> {
        let mut encoder = self.gpu.encoder();
        if voxelize {
            self.encode_voxelize(&mut encoder);
        }
        self.encode_steps(&mut encoder, steps);
        self.gpu.queue.submit([encoder.finish()]);
        self.gpu.wait()
    }

    fn check_port(&self) -> Result<Value> {
        let state = quads(&self.gpu.read(&self.state)?);
        let failures = state[3][2];
        let residual = state[3][3];
        if failures != 0.0 || state.iter().flatten().any(|v| !v.is_finite()) {
            return Err(format!("port failed {failures} times; final state {state:?}").into());
        }
        Ok(json!({"committed_microsteps":state[0][0],"max_newton_residual_pa":residual}))
    }

    fn trace(&self, steps: usize) -> Result<Vec<Quad>> {
        for start in (0..steps).step_by(512) {
            self.batch((steps - start).min(512), false)?;
        }
        self.check_port()?;
        Ok(quads(&self.gpu.read(&self.probes)?))
    }
}

fn anatomy(gpu: &Gpu, grid: Grid, drive: Drive, steps: usize) -> Simulation<'_> {
    let z = grid.nearest(2, -0.145);
    let mut port = Vec::new();
    for y in 0..grid.n[1] {
        for x in 0..grid.n[0] {
            if grid.metres(0, x).hypot(grid.metres(1, y) + 0.027) < 0.021 {
                port.push([grid.index([x, y, z]) as f32, 0.0, 0.0, 0.0]);
            }
        }
    }
    let weight = 1.0 / port.len() as f32;
    for row in &mut port {
        row[1] = weight;
    }
    let mic = [
        grid.mic(-0.048, -0.028, 0.250),
        grid.mic(0.033, -0.038, 0.243),
        grid.mic(0.0, -0.030, 0.246),
    ];
    Simulation::new(gpu, grid, drive, steps, &port, mic)
}

fn box_material(grid: Grid, sigma: f64) -> Vec<Quad> {
    let loss = (0.5 * grid.h() * sigma) as f32;
    (0..grid.cells())
        .map(|i| {
            let g = grid.coord(i);
            let face = |axis: usize| {
                if g[axis] + 1 == grid.n[axis] {
                    -1.0
                } else {
                    loss
                }
            };
            [loss, face(0), face(1), face(2)]
        })
        .collect()
}

fn box_setup<'a>(
    gpu: &'a Gpu,
    grid: Grid,
    drive: Drive,
    steps: usize,
    mic: usize,
    pressure: &[f32],
    material: &[Quad],
) -> Simulation<'a> {
    let port = [[grid.index(grid.n.map(|d| d / 2)) as f32, 1.0, 0.0, 0.0]];
    let sim = Simulation::new(gpu, grid, drive, steps, &port, [mic; 3]);
    gpu.queue
        .write_buffer(&sim.pressure, 0, &bytes(pressure.iter().copied()));
    gpu.queue
        .write_buffer(&sim.material, 0, &bytes(material.iter().flatten().copied()));
    sim
}

fn eigenmodes(gpu: &Gpu) -> Result<Value> {
    let mut modes = Vec::new();
    for (n, mode) in [
        ([16, 12, 20], [1, 2, 1]),
        ([16, 12, 20], [4, 3, 2]),
        ([1, 1, 45], [0, 0, 4]),
    ] {
        let grid = Grid::checked(n, 0.0075, 96_000)?;
        let shape = |i| -> f64 {
            grid.coord(i)
                .into_iter()
                .enumerate()
                .map(|(axis, x)| (PI * mode[axis] as f64 * (x as f64 + 0.5) / n[axis] as f64).cos())
                .product()
        };
        let initial: Vec<_> = (0..grid.cells()).map(|i| shape(i) as f32).collect();
        let k: f64 = (0..3)
            .map(|j| (PI * mode[j] as f64 / (2.0 * n[j] as f64)).sin().powi(2))
            .sum();
        let expected = (C * grid.h() / grid.dx * k.sqrt()).asin() / (PI * grid.h());
        let steps = 2048;
        let sim = box_setup(
            gpu,
            grid,
            Drive::Closed,
            steps,
            0,
            &initial,
            &box_material(grid, 0.0),
        );
        let p = sim.trace(steps)?;
        let zeroes: Vec<_> = p
            .windows(2)
            .enumerate()
            .filter_map(|(i, pair)| {
                let [a, b] = [f64::from(pair[0][0]), f64::from(pair[1][0])];
                (a < 0.0 && b >= 0.0).then_some(i as f64 - a / (b - a))
            })
            .collect();
        if zeroes.len() < 2 {
            return Err("eigenmode trace contains fewer than two periods".into());
        }
        let measured =
            (zeroes.len() - 1) as f64 / (grid.h() * (zeroes.last().unwrap() - zeroes[0]));
        let relative = (measured / expected - 1.0).abs();
        modes.push(
            json!({"grid": n, "mode": mode, "analytic_hz":expected, "gpu_hz":measured,
                          "relative_error":relative,"pass": relative <= 0.002}),
        );
    }
    Ok(json!({"pass":modes.iter().all(|m| m["pass"] == true), "modes":modes}))
}

struct Snapshot {
    p: Vec<f64>,
    u: Vec<[f64; 3]>,
    state: Vec<Quad>,
}

fn history(sim: &Simulation<'_>, count: usize) -> Result<Vec<Snapshot>> {
    let p_bytes = sim.pressure.size();
    let u_bytes = sim.flow.size();
    let stride = p_bytes + u_bytes + sim.state.size();
    let staging = sim.gpu.staging(stride * count as u64);
    let mut encoder = sim.gpu.encoder();
    for tick in 0..count {
        if tick > 0 {
            sim.encode_steps(&mut encoder, 1);
        }
        let target = stride * tick as u64;
        encoder.copy_buffer_to_buffer(&sim.pressure, 0, &staging, target, p_bytes);
        encoder.copy_buffer_to_buffer(&sim.flow, 0, &staging, target + p_bytes, u_bytes);
        encoder.copy_buffer_to_buffer(
            &sim.state,
            0,
            &staging,
            target + p_bytes + u_bytes,
            sim.state.size(),
        );
    }
    sim.gpu.queue.submit([encoder.finish()]);
    sim.check_port()?;
    Ok(sim
        .gpu
        .map(&staging)?
        .chunks_exact(stride as usize)
        .map(|data| {
            let (p, remaining) = data.split_at(p_bytes as usize);
            let (u, state) = remaining.split_at(u_bytes as usize);
            Snapshot {
                p: floats(p).map(f64::from).collect(),
                u: quads(u)
                    .iter()
                    .map(|q| [q[0], q[1], q[2]].map(f64::from))
                    .collect(),
                state: quads(state),
            }
        })
        .collect())
}

fn neighbors(grid: Grid, i: usize) -> [Option<usize>; 3] {
    let g = grid.coord(i);
    let [nx, ny, _] = grid.n;
    std::array::from_fn(|j| (g[j] + 1 < grid.n[j]).then_some(i + [1, nx, nx * ny][j]))
}

fn grid_energy(grid: Grid, snap: &Snapshot) -> f64 {
    let mut energy = 0.0;
    for (i, &p) in snap.p.iter().enumerate() {
        energy += 0.5 * grid.compliance() * p * p;
        for (j, next) in neighbors(grid, i).into_iter().enumerate() {
            if let Some(k) = next {
                let u = snap.u[i][j];
                energy += 0.5 * (grid.inertance() * u * u - grid.h() * (snap.p[k] - p) * u);
            }
        }
    }
    energy
}

fn grid_loss(grid: Grid, material: &[Quad], old: &Snapshot, new: &Snapshot) -> f64 {
    material
        .iter()
        .enumerate()
        .map(|(i, a)| {
            let p = (old.p[i] + new.p[i]) * 0.5;
            let face_loss: f64 = (0..3)
                .map(|k| {
                    let u = (old.u[i][k] + new.u[i][k]) * 0.5;
                    f64::from(a[k + 1]).max(0.0) * grid.inertance() * u * u
                })
                .sum();
            2.0 * (f64::from(a[0]).max(0.0) * grid.compliance() * p * p + face_loss)
        })
        .sum()
}

fn advance_twin(grid: Grid, material: &[Quad], p: &mut [f64], u: &mut [[f64; 3]]) {
    let mut div = vec![0.0; p.len()];
    for (i, row) in u.iter_mut().enumerate() {
        for (j, next) in neighbors(grid, i).into_iter().enumerate() {
            if let Some(k) = next {
                let a = f64::from(material[i][j + 1]);
                row[j] =
                    ((1.0 - a) * row[j] - grid.h() / grid.inertance() * (p[k] - p[i])) / (1.0 + a);
                div[i] -= row[j];
                div[k] += row[j];
            }
        }
    }
    p.iter_mut().enumerate().for_each(|(i, p)| {
        let a = f64::from(material[i][0]);
        *p = ((1.0 - a) * *p + grid.h() / grid.compliance() * div[i]) / (1.0 + a);
    });
}

// f64 postprocessing of the shader's physical constants and observed committed state.
fn valve_energy(state: &[Quad]) -> f64 {
    let x = state[1].map(f64::from);
    let v = state[2].map(f64::from);
    let mass = [0.00017, 0.00013, 0.00095];
    let spring = [132.0, 113.0, 260.0];
    let contact = [1350.0, 1550.0, 1950.0];
    let gap = [0.00042, 0.00046, 0.00115];
    let mechanical: f64 = (0..3)
        .map(|i| {
            mass[i] * v[i].powi(2)
                + spring[i] * x[i].powi(2)
                + contact[i] * (gap[i] + x[i]).min(0.0).powi(2)
        })
        .sum();
    0.5 * (mechanical + 57.0 * (x[0] - x[1]).powi(2) + (0.000029 / (RHO * C * C)) * x[3].powi(2))
}

fn ledger(gpu: &Gpu) -> Result<Value> {
    let grid = Grid::checked([12, 8, 12], 0.0075, 96_000)?;
    let n = grid.n;
    let steps = 384;
    let material = box_material(grid, 1400.0);
    let p: Vec<_> = (0..grid.cells())
        .map(|i| {
            let g = grid.coord(i);
            (0..3)
                .map(|j| (PI * (n[j] - 1) as f64 * (g[j] as f64 + 0.5) / n[j] as f64).cos())
                .product::<f64>() as f32
        })
        .collect();
    let p_peak = p.iter().copied().map(f32::abs).fold(0.0, f32::max);
    let p: Vec<_> = p.iter().map(|x| x / p_peak).collect();
    let sim = box_setup(gpu, grid, Drive::Closed, steps, 0, &p, &material);
    let trace = history(&sim, steps)?;
    let e0 = grid_energy(grid, &trace[0]);
    let mut twin = trace[0].p.clone();
    let mut twin_flow = trace[0].u.clone();
    let mut max_error: f64 = 0.0;
    let mut alternating: f64 = 0.0;
    let mut max_residual: f64 = 0.0;
    let mut max_increase: f64 = 0.0;
    let mut previous_error = 0.0;
    for (k, pair) in trace.windows(2).enumerate() {
        let [a, b] = [&pair[0], &pair[1]];
        let change = grid_energy(grid, b) - grid_energy(grid, a);
        max_residual = max_residual.max((change + grid_loss(grid, &material, a, b)).abs() / e0);
        max_increase = max_increase.max(change / e0);
        advance_twin(grid, &material, &mut twin, &mut twin_flow);
        max_error = max_error.max(
            b.p.iter()
                .zip(&twin)
                .map(|(p, expected)| (p - expected).abs())
                .fold(0.0, f64::max),
        );
        let error = b.p[0] - twin[0];
        alternating += if k % 2 == 0 { error } else { -error };
        previous_error = error;
    }
    // Remove an unmatched last sample from the Nyquist projection.
    if (steps - 1) % 2 != 0 {
        alternating -= previous_error;
    }
    let nyquist = alternating.abs() / (steps - 2) as f64;
    let final_ratio = grid_energy(grid, trace.last().unwrap()) / e0;

    let quiet = vec![0.0; grid.cells()];
    let mut valve_cases = Vec::new();
    for (name, lung, x) in [
        ("driven", 2050.0_f32, [0.0; 3]),
        ("closure_collision", 650.0, [-0.0007, 0.0, -0.0014]),
        ("reverse", -900.0, [0.0; 3]),
        ("silence", 0.0, [0.0; 3]),
    ] {
        let sim = box_setup(gpu, grid, Drive::Valve, steps, 0, &quiet, &material);
        sim.pose(Pose { lung, ..REST });
        gpu.queue
            .write_buffer(&sim.state, 16, &bytes([x[0], x[1], x[2], 0.0]));
        let trace = history(&sim, steps)?;
        let damping = [0.027, 0.024, 0.11];
        let mut max_excess: f64 = 0.0;
        let mut max_grid_residual: f64 = 0.0;
        let mut reverse = false;
        let mut closure = false;
        let mut collision = false;
        let mut response: f64 = 0.0;
        for pair in trace.windows(2) {
            let [a, b] = [&pair[0], &pair[1]];
            let state = &b.state;
            let [q1, q2] = [state[2][3], state[3][0]].map(f64::from);
            let [flow1, flow2, d1, d2] = state[4].map(f64::from);
            let [_, _, e, z] = state[0].map(f64::from);
            let eg_old = grid_energy(grid, a);
            let eg_new = grid_energy(grid, b);
            let ev_old = valve_energy(&a.state);
            let ev_new = valve_energy(state);
            let work = grid.h() * f64::from(lung) * flow1;
            let g_loss = grid_loss(grid, &material, a, b);
            let mechanical_loss: f64 = (0..3)
                .map(|i| damping[i] * f64::from(state[2][i]).powi(2))
                .sum();
            let loss = g_loss + grid.h() * (mechanical_loss + d1 * q1 + d2 * q2);
            let scale = 1e-13 + eg_new + eg_old + ev_new + ev_old + work.abs() + loss.abs();
            max_excess = max_excess.max((eg_new + ev_new - eg_old - ev_old - work + loss) / scale);
            let port_work = grid.h() * (e + z * flow2) * flow2;
            let grid_scale = 1e-13 + eg_new + eg_old + port_work.abs() + g_loss;
            max_grid_residual =
                max_grid_residual.max(((eg_new - eg_old) + g_loss - port_work).abs() / grid_scale);
            reverse |= q1 < 0.0 || q2 < 0.0;
            closure |= (state[1][0] <= -0.00042 || state[1][1] <= -0.00046) && q1 == 0.0
                || state[1][2] <= -0.00115 && q2 == 0.0;
            collision |= state[1][0] < -0.00042 || state[1][1] < -0.00046 || state[1][2] < -0.00115;
            response = response.max(b.p.iter().map(|p| p.abs()).fold(0.0, f64::max));
        }
        let exercised = match name {
            "driven" => response > 1.0,
            "closure_collision" => closure && collision,
            "reverse" => reverse,
            "silence" => response == 0.0 && valve_energy(&trace.last().unwrap().state) == 0.0,
            _ => unreachable!(),
        };
        valve_cases.push(json!({"case":name,"max_energy_excess_relative":max_excess,
            "max_grid_ledger_residual_relative":max_grid_residual,"peak_pressure_pa":response,
            "exact_closure_observed":closure,"collision_observed":collision,"reverse_observed":reverse,
            "pass":exercised && max_excess <= 5e-5 && max_grid_residual <= 5e-5}));
    }
    let pass = max_residual < 2e-6
        && max_increase <= 0.0
        && max_error < 1e-4
        && nyquist < 1e-6
        && final_ratio < 0.1
        && valve_cases.iter().all(|case| case["pass"] == true);
    Ok(json!({"pass":pass,"closed_port":{
        "initial_peak_pa":1.0,"raw_microsteps":steps - 1,"initial_energy_j":e0,"final_energy_ratio":final_ratio,
        "max_relative_ledger_residual":max_residual,"max_relative_energy_increase":max_increase,
        "max_f32_vs_f64_pressure_error_pa":max_error,"nyquist_residual_pa":nyquist},
        "valve":valve_cases}))
}

fn sponge_gate(gpu: &Gpu) -> Result<Value> {
    let count = 360;
    let packet = |nx, sponge| -> Result<Vec<f64>> {
        let grid = Grid::checked([nx, 4, 4], 0.0075, 96_000)?;
        let initial: Vec<_> = (0..grid.cells())
            .map(|i| {
                let x = grid.coord(i)[0] as f64 - 44.0;
                let a = (PI * 5000.0 * x * grid.dx / C).powi(2);
                ((1.0 - 2.0 * a) * (-a).exp()) as f32
            })
            .collect();
        let sim = box_setup(
            gpu,
            grid,
            Drive::Closed,
            count,
            grid.index([25, 2, 2]),
            &initial,
            &box_material(grid, 0.0),
        );
        if sponge {
            gpu.queue
                .write_buffer(&sim.control, 64, &bytes([SPONGE as f32, 0.0, 1.0, 0.0]));
            sim.batch(0, true)?;
        }
        Ok(sim
            .trace(count)?
            .iter()
            .map(|row| f64::from(row[0]))
            .collect())
    };
    let long = packet(180, false)?;
    let hard = packet(80, false)?;
    let absorbed = packet(80, true)?;
    let isolated = |p: &[f64]| -> Vec<f64> { p.iter().zip(&long).map(|(p, q)| p - q).collect() };
    let hard_echo = isolated(&hard);
    let sponge_echo = isolated(&absorbed);
    let hard_echo = &hard_echo[105..270];
    let sponge_echo = &sponge_echo[105..270];
    let magnitude = |signal: &[f64], hz: usize| {
        let f = 2.0 * PI * hz as f64 / 96_000.0;
        let (re, im) = signal
            .iter()
            .enumerate()
            .fold((0.0, 0.0), |(re, im), (k, p)| {
                let (s, c) = (k as f64 * f).sin_cos();
                (re + p * c, im + p * s)
            });
        re.hypot(im)
    };
    let db = |a: f64, b: f64| 20.0 * (a / b).log10();
    let mut bins = Vec::new();
    let mut worst = f64::NEG_INFINITY;
    for hz in (4000..=6000).step_by(250) {
        let reduction = db(magnitude(sponge_echo, hz), magnitude(hard_echo, hz));
        worst = worst.max(reduction);
        bins.push(json!({"hz":hz,"reflection_db":reduction}));
    }
    let peak = |a: &[f64]| a.iter().map(|x| x.abs()).fold(0.0, f64::max);
    let broadband = db(peak(sponge_echo), peak(hard_echo));
    Ok(json!({"pass":worst <= -40.0,"normal_incidence_degrees":0,
        "excluded_incidence":"oblique incidence was not measured","sponge_cells":10,"sigma_max_per_s":SPONGE,
        "probed_band_hz":[4000,6000],"bin_step_hz":250,"worst_bin_db":worst,
        "broadband_packet_peak_db":broadband,"bins":bins}))
}

fn verify(gpu: &Gpu, cfl_error: &str) -> Result<()> {
    let scored = |result: Result<Value>| match result {
        Ok(report) => report,
        Err(error) => json!({"pass":false,"error":error.to_string()}),
    };
    let gates = [
        json!({"pass":true,"rejected_before_device_creation":true,"error":cfl_error}),
        scored(eigenmodes(gpu)),
        scored(ledger(gpu)),
        scored(sponge_gate(gpu)),
    ];
    let pass = gates.iter().all(|gate| gate["pass"] == true);
    println!(
        "{}",
        serde_json::to_string_pretty(&json!({
            "adapter":gpu.name,"pass":pass,"gate_1_cfl":gates[0],"gate_2_dispersion":gates[1],
            "gate_3_work":gates[2],"gate_4_sponge":gates[3]
        }))?
    );
    if !pass {
        return Err("one or more numerical gates missed".into());
    }
    Ok(())
}

fn sinc(x: f64) -> f64 {
    if x.abs() < 1e-12 {
        1.0
    } else {
        (PI * x).sin() / (PI * x)
    }
}

fn decimate(raw: &[Quad], ratio: usize) -> Vec<[f64; 2]> {
    // Centred Blackman-windowed sinc. The cutoff is 21 kHz at either native rate.
    let radius = 32 * ratio;
    let cutoff = 21_000.0 / (48_000 * ratio) as f64;
    let mut taps: Vec<_> = (0..=2 * radius)
        .map(|i| {
            let t = (i as f64 - radius as f64) / radius as f64;
            let window = 0.42 + 0.5 * (PI * t).cos() + 0.08 * (2.0 * PI * t).cos();
            window * 2.0 * cutoff * sinc(2.0 * cutoff * t * radius as f64)
        })
        .collect();
    let dc: f64 = taps.iter().sum();
    taps.iter_mut().for_each(|tap| *tap /= dc);
    (0..raw.len() / ratio)
        .map(|i| {
            let base = (i * ratio) as isize - radius as isize;
            let mut y = [0.0; 2];
            for (j, &tap) in taps.iter().enumerate() {
                if let Some(row) = raw.get((base + j as isize) as usize) {
                    y[0] += f64::from(row[0]) * tap;
                    y[1] += f64::from(row[1]) * tap;
                }
            }
            y
        })
        .collect()
}

fn output(path: &Path) -> Result<BufWriter<File>> {
    if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
        fs::create_dir_all(parent)?;
    }
    Ok(BufWriter::new(File::create(path)?))
}

fn wav(path: &Path, mut samples: Vec<[f64; 2]>) -> Result<Value> {
    if samples.iter().flatten().any(|x| !x.is_finite()) {
        return Err("nonfinite filtered probes".into());
    }
    let mut dc = [0.0; 2];
    let mut prev = [0.0; 2];
    let mut prev_out = [0.0; 2];
    let pole = (-2.0 * PI * 18.0 / 48_000.0).exp();
    for x in &mut samples {
        for k in 0..2 {
            dc[k] += x[k];
            // Pressure probes include steady gauge offset from lung loading.
            let out = x[k] - prev[k] + pole * prev_out[k];
            prev[k] = x[k];
            prev_out[k] = out;
            x[k] = out;
        }
    }
    let mut true_peak: f64 = 0.0;
    let mut taps = [[0.0; 33]; 4];
    for (phase, row) in taps.iter_mut().enumerate() {
        for (j, tap) in row.iter_mut().enumerate() {
            let distance = phase as f64 / 4.0 + 16.0 - j as f64;
            *tap = sinc(distance) * (0.5 + 0.5 * (PI * distance / 17.0).cos());
        }
    }
    for i in 0..samples.len() {
        for row in &taps {
            let mut y = [0.0; 2];
            for (j, &tap) in row.iter().enumerate() {
                if let Some(x) = samples.get((i as isize + j as isize - 16) as usize) {
                    y[0] += x[0] * tap;
                    y[1] += x[1] * tap;
                }
            }
            true_peak = true_peak.max(y[0].abs()).max(y[1].abs());
        }
    }
    if !(true_peak > 0.0 && true_peak.is_finite()) {
        return Err("silent or invalid microphone output".into());
    }
    let gain = 0.88 / true_peak;
    let mut writer = output(path)?;
    let n = u32::try_from(samples.len() * 4)?;
    writer.write_all(b"RIFF")?;
    writer.write_all(&(36 + n).to_le_bytes())?;
    writer.write_all(b"WAVEfmt ")?;
    writer.write_all(&16_u32.to_le_bytes())?;
    writer.write_all(&1_u16.to_le_bytes())?;
    writer.write_all(&2_u16.to_le_bytes())?;
    writer.write_all(&48_000_u32.to_le_bytes())?;
    writer.write_all(&192_000_u32.to_le_bytes())?;
    writer.write_all(&4_u16.to_le_bytes())?;
    writer.write_all(&16_u16.to_le_bytes())?;
    writer.write_all(b"data")?;
    writer.write_all(&n.to_le_bytes())?;
    let mut sum = [0.0; 2];
    let mut squares = [0.0; 2];
    let mut cross = 0.0;
    let mut max_step: f64 = 0.0;
    let mut previous = [0.0; 2];
    let mut pcm_peak: f64 = 0.0;
    for frame in &samples {
        let delivered = frame.map(|x| (x * gain * i16::MAX as f64).round() as i16);
        for k in 0..2 {
            writer.write_all(&delivered[k].to_le_bytes())?;
            let x = f64::from(delivered[k]) / i16::MAX as f64;
            pcm_peak = pcm_peak.max(x.abs());
            max_step = max_step.max((x - previous[k]).abs());
            sum[k] += x;
            squares[k] += x * x;
            previous[k] = x;
        }
        cross += previous[0] * previous[1];
    }
    writer.flush()?;
    let count = samples.len() as f64;
    let norm = |k: usize| squares[k] - sum[k] * sum[k] / count;
    let corr = (cross - sum[0] * sum[1] / count) / (norm(0) * norm(1)).sqrt();
    let rms = ((squares[0] + squares[1]) / (2.0 * count)).sqrt();
    Ok(
        json!({"frames": samples.len(),"sample_rate_hz":48000,"channels":2,
        "fir_cutoff_hz":21000,"dc_block_hz":18,"gain_full_scale_per_pa":gain,"true_peak_4x":true_peak * gain,
        "pcm_peak":pcm_peak,"pcm_max_step":max_step,"pcm_mean":sum.map(|x|x/count),
        "uncorrected_mean_pa":dc.map(|x|x/count),"lr_pearson":corr,"whole_file_crest_db":20.0*(pcm_peak/rms).log10()}),
    )
}

struct Slice {
    step: usize,
    jaw: f32,
    sac: f32,
    planes: [Vec<Quad>; 2],
}

fn pressure_slice(sim: &Simulation<'_>, step: usize, pose: Pose) -> Result<Slice> {
    let p: Vec<_> = floats(&sim.gpu.read(&sim.pressure)?).collect();
    let m = quads(&sim.gpu.read(&sim.material)?);
    if p.iter().any(|v| !v.is_finite()) {
        return Err("nonfinite pressure field".into());
    }
    let grid = sim.grid;
    let planes = [grid.n[0] / 2, grid.nearest(0, 0.088)].map(|x| {
        (0..grid.n[1])
            .rev()
            .flat_map(|y| {
                let p = &p;
                let m = &m;
                (0..grid.n[2]).map(move |z| {
                    let i = grid.index([x, y, z]);
                    let solid = m[i][0] < 0.0;
                    let edge = solid
                        && [
                            (y.saturating_sub(1), z),
                            ((y + 1).min(grid.n[1] - 1), z),
                            (y, z.saturating_sub(1)),
                            (y, (z + 1).min(grid.n[2] - 1)),
                        ]
                        .into_iter()
                        .any(|(y, z)| m[grid.index([x, y, z])][0] >= 0.0);
                    [p[i], u8::from(solid) as f32, u8::from(edge) as f32, 0.0]
                })
            })
            .collect()
    });
    Ok(Slice {
        step,
        jaw: pose.jaw,
        sac: pose.sac,
        planes,
    })
}

fn glyph(c: char) -> [u8; 5] {
    match c {
        'A' => [30, 5, 5, 5, 30],
        'B' => [31, 21, 21, 21, 10],
        'C' => [14, 17, 17, 17, 10],
        'D' => [31, 17, 17, 17, 14],
        'E' => [31, 21, 21, 21, 17],
        'F' => [31, 5, 5, 5, 1],
        'G' => [14, 17, 21, 21, 30],
        'H' => [31, 4, 4, 4, 31],
        'I' => [17, 17, 31, 17, 17],
        'J' => [8, 16, 16, 16, 15],
        'K' => [31, 4, 10, 17, 0],
        'L' => [31, 16, 16, 16, 16],
        'M' => [31, 2, 4, 2, 31],
        'N' => [31, 2, 4, 8, 31],
        'O' => [14, 17, 17, 17, 14],
        'P' => [31, 5, 5, 5, 2],
        'R' => [31, 5, 5, 13, 18],
        'S' => [18, 21, 21, 21, 9],
        'T' => [1, 1, 31, 1, 1],
        'U' => [15, 16, 16, 16, 15],
        'V' => [7, 8, 16, 8, 7],
        'W' => [31, 8, 4, 8, 31],
        'X' => [17, 10, 4, 10, 17],
        'Y' => [1, 2, 28, 2, 1],
        'Z' => [17, 25, 21, 19, 17],
        '0' => [14, 17, 17, 17, 14],
        '1' => [0, 18, 31, 16, 0],
        '2' => [18, 25, 21, 21, 18],
        '3' => [17, 21, 21, 21, 10],
        '4' => [7, 4, 4, 4, 31],
        '5' => [23, 21, 21, 21, 9],
        '6' => [14, 21, 21, 21, 8],
        '7' => [1, 1, 25, 5, 3],
        '8' => [10, 21, 21, 21, 10],
        '9' => [2, 21, 21, 21, 14],
        '+' => [4, 4, 14, 4, 4],
        '-' => [4; 5],
        '.' => [0, 0, 16, 0, 0],
        '/' => [16, 8, 4, 2, 1],
        _ => [0; 5],
    }
}

struct Canvas {
    w: usize,
    h: usize,
    pixels: Vec<u8>,
}

impl Canvas {
    fn set(&mut self, x: usize, y: usize, color: [u8; 3]) {
        let i = (x + self.w * y) * 3;
        self.pixels[i..i + 3].copy_from_slice(&color);
    }

    fn label(&mut self, x: usize, y: usize, text: &str, scale: usize, color: [u8; 3]) {
        for (letter, c) in text.chars().enumerate() {
            for (col, mask) in glyph(c).into_iter().enumerate() {
                for row in 0..5 {
                    if (mask >> row) & 1 == 0 {
                        continue;
                    }
                    for b in 0..scale {
                        for a in 0..scale {
                            self.set(
                                x + (letter * 6 + col) * scale + a,
                                y + row * scale + b,
                                color,
                            );
                        }
                    }
                }
            }
        }
    }
}

fn filmstrip(path: &Path, grid: Grid, shots: &[Slice]) -> Result<f32> {
    let [_, ny, nz] = grid.n;
    let zoom = 4;
    let pad = 22;
    let panel_w = nz * zoom;
    let panel_h = ny * zoom;
    let width = pad + shots.len() * (panel_w + pad);
    let height = 112 + 2 * panel_h + 76;
    let mut canvas = Canvas {
        w: width,
        h: height,
        pixels: [12, 18, 26].repeat(width * height),
    };
    let mut pressures: Vec<_> = shots
        .iter()
        .flat_map(|s| s.planes.iter().flatten())
        .map(|q| q[0].abs())
        .filter(|v| *v > 0.0005)
        .collect();
    pressures.sort_by(f32::total_cmp);
    let scale = pressures
        .get(pressures.len() * 82 / 100)
        .copied()
        .unwrap_or(1.0)
        .max(0.001);
    let white = [221, 230, 237];
    let muted = [140, 160, 178];
    let warm = [255, 139, 60];
    let cold = [63, 192, 248];
    canvas.label(pad, 19, "GORILLA / ACOUSTIC PRESSURE", 3, white);
    canvas.label(
        pad,
        47,
        &format!(
            "MIDLINE AND AIR SAC SECTIONS   {} KHZ   {:.1} MM CELLS",
            grid.rate / 1000,
            grid.dx * 1000.0
        ),
        2,
        muted,
    );
    for (shot, snap) in shots.iter().enumerate() {
        let x0 = pad + shot * (panel_w + pad);
        canvas.label(
            x0,
            77,
            &format!(
                "{:.3} S   JAW {:.2}   SAC {:.1} L",
                snap.step as f64 / grid.rate as f64,
                snap.jaw,
                snap.sac
            ),
            2,
            white,
        );
        for (plane, field) in snap.planes.iter().enumerate() {
            let y0 = 110 + plane * (panel_h + 28);
            canvas.label(
                x0,
                y0 - 12,
                if plane == 0 {
                    "MIDLINE"
                } else {
                    "AIR SAC / 88 MM OFF MIDLINE"
                },
                1,
                muted,
            );
            for y in 0..panel_h {
                for x in 0..panel_w {
                    let mid = field[x / zoom + nz * (y / zoom)];
                    let gx = (x as f32 / zoom as f32 - 0.5).clamp(0.0, (nz - 1) as f32);
                    let gy = (y as f32 / zoom as f32 - 0.5).clamp(0.0, (ny - 1) as f32);
                    let (i, j) = (gx as usize, gy as usize);
                    let (fx, fy) = (gx.fract(), gy.fract());
                    let px = |z: usize, y: usize| field[z + nz * y];
                    let sample = |z, y| {
                        let row = px(z, y);
                        if row[1] == 0.0 { row[0] } else { mid[0] }
                    };
                    let p0 = sample(i, j) * (1.0 - fx) + sample((i + 1).min(nz - 1), j) * fx;
                    let p1 = sample(i, (j + 1).min(ny - 1)) * (1.0 - fx)
                        + sample((i + 1).min(nz - 1), (j + 1).min(ny - 1)) * fx;
                    let p = p0 * (1.0 - fy) + p1 * fy;
                    let base = [18_u8, 30, 42];
                    let color = if mid[1] > 0.0 {
                        if mid[2] > 0.0 {
                            [117, 130, 145]
                        } else {
                            [42, 48, 61]
                        }
                    } else {
                        let a = 1.0 - (-p.abs() / scale).exp();
                        let target = if p > 0.0 { warm } else { cold };
                        std::array::from_fn(|k| {
                            (f32::from(base[k]) * (1.0 - a) + f32::from(target[k]) * a) as u8
                        })
                    };
                    canvas.set(x0 + x, y0 + y, color);
                }
            }
        }
    }
    canvas.label(pad, height - 22, "+ COMPRESSION", 2, warm);
    canvas.label(pad + 200, height - 22, "- RAREFACTION", 2, cold);
    canvas.label(
        pad + 408,
        height - 22,
        &format!("DISPLAY SCALE {:.2} PA", scale),
        2,
        muted,
    );
    let mut encoder = png::Encoder::new(output(path)?, canvas.w as u32, canvas.h as u32);
    encoder.set_color(png::ColorType::Rgb);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header()?;
    writer.write_image_data(&canvas.pixels)?;
    writer.finish()?;
    let scene_file = path.with_extension("slice.json");
    let frame = &shots[2].planes[0];
    let mut target = output(&scene_file)?;
    let rows = std::iter::once([nz as f32, ny as f32, scale, 0.0])
        .chain(frame.iter().copied())
        .collect::<Vec<_>>();
    serde_json::to_writer(&mut target, &json!({"table":"WaveSlice","rows":rows}))?;
    target.flush()?;
    Ok(scale)
}

fn smooth(x: f32) -> f32 {
    let t = x.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn performance(time: f32, duration: f32) -> Pose {
    let phase = time / duration;
    let rise = smooth(phase / 0.12);
    let fall = 1.0 - smooth((phase - 0.73) / 0.27);
    let jaw = 0.16 + 0.71 * rise * fall + 0.05 * rise * fall * (time * 11.0).sin();
    let sac = 2.0 + 3.8 * smooth(phase / 0.48) * (1.0 - smooth((phase - 0.58) / 0.42));
    let lung =
        rise * fall * (2380.0 + 340.0 * (time * 19.4).sin() + 230.0 * (time * 31.1 + 0.7).sin());
    Pose { jaw, sac, lung }
}

fn fixed_timing(gpu: &Gpu, grid: Grid, drive: Drive, count: usize) -> Result<f64> {
    let sim = anatomy(gpu, grid, drive, count + 256);
    sim.batch(256, true)?;
    let start = Instant::now();
    for i in (0..count).step_by(1024) {
        sim.batch((count - i).min(1024), false)?;
    }
    let seconds = start.elapsed().as_secs_f64();
    sim.check_port()?;
    Ok(seconds)
}

fn roar(
    gpu: &Gpu,
    grid: Grid,
    duration: f64,
    wav_path: &Path,
    slice_path: &Path,
    started: Instant,
) -> Result<()> {
    let frames = (duration * 48_000.0).round() as usize;
    let steps = frames * (grid.rate / 48_000);
    let timing_steps = 4096;
    let stencil_s = fixed_timing(gpu, grid, Drive::Stencil, timing_steps)?;
    let coupled_s = fixed_timing(gpu, grid, Drive::Valve, timing_steps)?;
    let sim = anatomy(gpu, grid, Drive::Valve, steps);
    let caption = [0.095, 0.27, 0.52, 0.79].map(|t| (steps as f64 * t).round().max(1.0) as usize);
    let mut shots = Vec::new();
    let mut tick = 0;
    let run_started = Instant::now();
    let mut last_log = 0;
    while tick < steps {
        let next_shot = caption
            .iter()
            .copied()
            .find(|&target| target > tick)
            .unwrap_or(steps);
        let end = (tick + grid.rate / 125).min(steps).min(next_shot);
        let pose = performance(
            (tick + end) as f32 / (2.0 * grid.rate as f32),
            duration as f32,
        );
        sim.pose(pose);
        sim.batch(end - tick, true)?;
        tick = end;
        if caption.contains(&tick) {
            shots.push(pressure_slice(&sim, tick, pose)?);
        }
        if tick - last_log >= grid.rate / 4 {
            eprintln!(
                "roar: {tick}/{steps} microsteps in {:.1} s",
                run_started.elapsed().as_secs_f64()
            );
            last_log = tick;
        }
    }
    let moving_seconds = run_started.elapsed().as_secs_f64();
    let port = sim.check_port()?;
    let raw = quads(&gpu.read(&sim.probes)?);
    if raw.iter().flatten().any(|s| !s.is_finite()) {
        return Err("nonfinite raw microphone samples".into());
    }
    let max_p = raw
        .iter()
        .flat_map(|row| &row[..3])
        .map(|p| p.abs())
        .fold(0.0, f32::max);
    let active = &raw[steps / 4..steps * 3 / 4];
    let flow_mean = active.iter().map(|row| f64::from(row[3])).sum::<f64>() / active.len() as f64;
    let flow_ac_rms = (active
        .iter()
        .map(|row| (f64::from(row[3]) - flow_mean).powi(2))
        .sum::<f64>()
        / active.len() as f64)
        .sqrt();
    let mut audio = wav(wav_path, decimate(&raw, grid.rate / 48_000))?;
    audio["fir_taps"] = json!(64 * (grid.rate / 48_000) + 1);
    let pressure_scale = filmstrip(slice_path, grid, &shots)?;
    println!(
        "{}",
        serde_json::to_string_pretty(&json!({
            "adapter":gpu.name,"dimensions":grid.n,"dx_m":grid.dx,"native_rate_hz":grid.rate,"microsteps":steps,
            "timing":{"contention":"cooperative GPU allocation; wall times include encoding, submission and waits",
                      "fixed_pose_steps_per_measurement":timing_steps,"stencil_only_s":stencil_s,
                      "coupled_s":coupled_s,"animated_solve_s":moving_seconds,"end_to_end_s":started.elapsed().as_secs_f64()},
            "port":port, "max_raw_probe_pressure_pa":max_p,"delivery":audio,
        "active_false_fold_flow":{"mean_m3_s":flow_mean,"ac_rms_m3_s":flow_ac_rms},
            "slice_pressure_display_scale_pa":pressure_scale,"wav":wav_path,"slice":slice_path
        }))?
    );
    Ok(())
}

fn bake_ir(gpu: &Gpu, grid: Grid, path: &Path) -> Result<()> {
    let started = Instant::now();
    let jaws = [0.15_f32, 0.40, 0.65, 0.90];
    let sacs = [2.0_f32, 6.0];
    let len = 512 * (grid.rate / 48_000);
    let mut h_rad = Vec::new();
    let mut r_in = Vec::new();
    let mut poses = Vec::new();
    for jaw in jaws {
        for sac in sacs {
            let sim = anatomy(gpu, grid, Drive::IncidentWave, len);
            sim.pose(Pose {
                jaw,
                sac,
                lung: 0.0,
            });
            sim.batch(len, true)?;
            let port = sim.check_port()?;
            let raw = quads(&gpu.read(&sim.probes)?);
            let energy: f64 = raw.iter().map(|row| f64::from(row[3]).powi(2)).sum();
            let peak = raw.iter().map(|row| row[2].abs()).fold(0.0, f32::max);
            if raw.iter().flatten().any(|x| !x.is_finite()) || energy > 1.00005 || peak <= 0.0 {
                return Err(format!("invalid IR at jaw={jaw}, sac={sac}: reflected energy {energy}, receiver peak {peak}").into());
            }
            h_rad.extend(raw.iter().map(|q| q[2]));
            r_in.extend(raw.iter().map(|q| q[3]));
            poses.push(json!({"jaw":jaw,"sac_l":sac,"reflected_energy_fraction":energy,"receiver_peak_pa":peak,"port":port}));
        }
    }
    let mut writer = output(path)?;
    writer.write_all(b"LOFTIR01")?;
    for field in [
        grid.rate as u32,
        jaws.len() as u32,
        sacs.len() as u32,
        len as u32,
        2,
        0,
    ] {
        writer.write_all(&field.to_le_bytes())?;
    }
    writer.write_all(&bytes([
        grid.dx as f32,
        C as f32,
        jaws[0],
        jaws[3],
        sacs[0],
        sacs[1],
        MIC_DISTANCE,
        0.0,
    ]))?;
    writer.write_all(&bytes(h_rad))?;
    writer.write_all(&bytes(r_in))?;
    writer.flush()?;
    println!(
        "{}",
        serde_json::to_string_pretty(
            &json!({"adapter":gpu.name,"out_ir":path,"sample_rate_hz":grid.rate,
        "ir_len":len,"poses":poses,"wall_s":started.elapsed().as_secs_f64()})
        )?
    );
    Ok(())
}

enum Mode {
    Verify,
    Roar,
    BakeIr,
}

fn main() -> Result<()> {
    let started = Instant::now();
    let mut mode = Mode::Verify;
    let mut fine = false;
    let mut rate = None;
    let mut dx = None;
    let mut duration = 2.0_f64;
    let mut wav_path = Path::new(OUT).join("gorilla_3d_fdtd_roar.wav");
    let mut slice_path = Path::new(OUT).join("gorilla_3d_pressure_slices.png");
    let mut ir_path = Path::new(OUT).join("gorilla_pose_ir.loftir");
    let mut args = env::args().skip(1);
    while let Some(arg) = args.next() {
        let mut value = || args.next().ok_or_else(|| format!("{arg} needs a value"));
        match arg.as_str() {
            "--mode" => {
                mode = match value()?.as_str() {
                    "verify" => Mode::Verify,
                    "roar" => Mode::Roar,
                    "bake-ir" => Mode::BakeIr,
                    other => return Err(format!("unknown mode {other}").into()),
                }
            }
            "--fine" => fine = true,
            "--rate" => rate = Some(value()?.parse()?),
            "--dx" => dx = Some(value()?.parse()?),
            "--duration" => duration = value()?.parse()?,
            "--out-wav" => wav_path = PathBuf::from(value()?),
            "--out-slice" => slice_path = PathBuf::from(value()?),
            "--out-ir" => ir_path = PathBuf::from(value()?),
            "--help" => {
                println!(
                    "audio_gorilla_fdtd --mode verify|roar|bake-ir [--fine] [--dx METRES] [--rate HZ]\n  roar: --duration SECONDS --out-wav PATH --out-slice PATH\n  bake-ir: --out-ir PATH"
                );
                return Ok(());
            }
            _ => return Err(format!("unknown option {arg}").into()),
        }
    }
    let (n, default_dx, default_rate) = if fine {
        ([96, 96, 128], 0.005, 144_000)
    } else {
        ([64, 64, 96], 0.0075, 96_000)
    };
    let grid = Grid::checked(n, dx.unwrap_or(default_dx), rate.unwrap_or(default_rate))?;
    let cfl = match Grid::checked([96, 96, 128], 0.005, 96_000) {
        Err(error) => error.to_string(),
        Ok(_) => return Err("unstable reference configuration escaped the CFL gate".into()),
    };
    if matches!(mode, Mode::Roar | Mode::BakeIr)
        && (grid.dx != default_dx || grid.rate != default_rate)
    {
        return Err(
            "anatomy runs require the documented coarse or --fine grid/rate pairing".into(),
        );
    }
    if !(0.025..=20.0).contains(&duration) {
        return Err("duration must be between 0.025 and 20 seconds".into());
    }
    let gpu = Gpu::new()?;
    match mode {
        Mode::Verify => verify(&gpu, &cfl),
        Mode::Roar => roar(&gpu, grid, duration, &wav_path, &slice_path, started),
        Mode::BakeIr => bake_ir(&gpu, grid, &ir_path),
    }
}
