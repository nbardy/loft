//! Topological DAG runner, shared compile/GPU session cache, and `blake3` step skip cache.
use loft_native::{Gpu, Loaded};
use loft_passes::{Compiled, Report, emit::Aov, program::Program, source::Graph};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    path::{Path, PathBuf},
    sync::Arc,
    time::Instant,
};

#[derive(Debug, Deserialize)]
pub struct PipelineGraph {
    pub scene: PathBuf,
    #[serde(default)]
    pub out_dir: Option<PathBuf>,
    pub steps: Vec<StepSpec>,
}

#[derive(Debug, Deserialize)]
pub struct StepSpec {
    pub id: String,
    pub tool: String,
    #[serde(default)]
    pub scene: Option<PathBuf>,
    #[serde(default)]
    pub after: Vec<String>,
    #[serde(default)]
    pub gate: bool,
    #[serde(default)]
    pub cache: bool,
    #[serde(default)]
    pub args: Value,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StepOutcome {
    pub id: String,
    pub tool: String,
    pub status: String, // "ok" | "warn" | "fail" | "cached"
    pub elapsed_ms: f64,
    pub artifacts: Vec<String>,
    pub metrics: Value,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
}

pub struct CompiledEntry {
    pub global_l_max: f32,
    pub program: Program,
    pub report: Report,
    pub compiled: Compiled,
}

pub fn max_bound(bounds: impl Iterator<Item = f32>) -> f32 {
    let mut largest = 0.0f32;
    for bound in bounds {
        if !bound.is_finite() { return bound; }
        largest = largest.max(bound);
    }
    largest
}

#[derive(Default, Serialize)]
pub struct Warnings(Vec<String>);

impl Warnings {
    fn push(&mut self, message: String) {
        if !self.0.contains(&message) {
            eprintln!("warning: {message}");
            self.0.push(message);
        }
    }

    pub fn check_bound(&mut self, bound: f32) {
        let reason = if !bound.is_finite() { "non-finite" } else if bound > 8.0 { "> 8.0" } else { return };
        self.push(format!("global_l_max = {bound:.1} ({reason}); sphere-tracing steps will shrink dramatically and surfaces may vanish — consider baking into a VolField (vol_build_custom) or tightening domain frequency"));
    }

    pub fn live_words(&mut self, entry: &CompiledEntry, live: &[(String, f32)]) -> Result<Vec<(usize, f32)>, String> {
        let mut words = Vec::with_capacity(live.len());
        if live.is_empty() { return Ok(words); }
        let prog = entry.compiled.prog();
        for (name, value) in live {
            let key = loft_passes::param_key(&entry.compiled.modules, name)
                .map_err(|d| format!("live param `{name}`: {}", d.msg))?;
            if let Some(word) = prog.param_word(&key) {
                words.push((word, *value));
            } else if prog.consts.get(key.as_str()).is_some_and(|c| c.comptime) {
                self.push(format!("live param '{name}' has no live scalar uniform and is ignored — use 'set' instead"));
            } else {
                self.push(format!("unknown live param '{name}' is ignored — check the declared parameter name"));
            }
        }
        Ok(words)
    }
}

#[derive(Hash, PartialEq, Eq, Clone)]
struct CompileKey {
    scene: PathBuf,
    overrides: Vec<(String, u64)>,
    aov: u8,
}

#[derive(Hash, PartialEq, Eq, Clone)]
struct LoadKey {
    compile: CompileKey,
    size: (u32, u32),
}

pub struct Session {
    pub out_dir: PathBuf,
    graphs: HashMap<PathBuf, Graph>,
    compiled: HashMap<CompileKey, Arc<CompiledEntry>>,
    gpu: Option<Gpu>,
    loaded: HashMap<LoadKey, Arc<Loaded>>,
    table_uploads: HashMap<(PathBuf, String), Vec<u8>>,
    pub outcomes: Vec<StepOutcome>,
}

fn aov_tag(a: Aov) -> u8 {
    match a {
        Aov::Beauty => 0,
        Aov::Albedo => 1,
        Aov::Normal => 2,
        Aov::Depth => 3,
        Aov::Id => 4,
        Aov::SdfSteps => 5,
        Aov::LipschitzRatio => 6,
        Aov::Overdraw => 7,
    }
}

pub fn pass_matches(pass_name: &str, pattern: &str) -> bool {
    let short = pass_name.rsplit("::").next().unwrap_or(pass_name);
    if let Some(prefix) = pattern.strip_suffix('*') {
        pass_name.starts_with(prefix) || short.starts_with(prefix)
    } else {
        pass_name == pattern || short == pattern
    }
}

pub fn resolve_omit_waves(
    pass_waves: &[(String, u16, bool)],
    skip_render: bool,
    omit_passes: &[String],
) -> Result<Vec<u16>, String> {
    let mut waves = Vec::new();
    if skip_render {
        for &(_, wave, is_render) in pass_waves {
            if is_render && !waves.contains(&wave) {
                waves.push(wave);
            }
        }
    }
    for pat in omit_passes {
        let mut matched = false;
        for (name, wave, _) in pass_waves {
            if pass_matches(name, pat) {
                matched = true;
                if !waves.contains(wave) {
                    waves.push(*wave);
                }
            }
        }
        if !matched {
            let known: Vec<&str> = pass_waves.iter().map(|(n, _, _)| n.as_str()).collect();
            return Err(format!(
                "omit_pass `{pat}` matched no pass (available: {})",
                known.join(", ")
            ));
        }
    }
    waves.sort_unstable();
    Ok(waves)
}

pub fn parse_omit_passes(v: Option<&Value>) -> Result<Vec<String>, String> {
    let Some(v) = v else { return Ok(Vec::new()); };
    if let Some(s) = v.as_str() {
        return Ok(vec![s.to_owned()]);
    }
    let arr = v.as_array().ok_or("omit_pass must be a string or array of pass names")?;
    arr.iter()
        .map(|item| {
            item.as_str()
                .map(str::to_owned)
                .ok_or_else(|| "omit_pass entries must be strings".to_owned())
        })
        .collect()
}

pub fn parse_overrides(v: &Value) -> Vec<(String, f64)> {
    let mut out = Vec::new();
    if let Some(obj) = v.as_object() {
        for (k, val) in obj {
            if let Some(n) = val.as_f64() {
                out.push((k.clone(), n));
            }
        }
    }
    out.sort_by(|a, b| a.0.cmp(&b.0));
    out
}

impl Session {
    pub fn new(out_dir: PathBuf) -> Result<Self, String> {
        fs::create_dir_all(&out_dir).map_err(|e| format!("{}: {e}", out_dir.display()))?;
        Ok(Self {
            out_dir,
            graphs: HashMap::new(),
            compiled: HashMap::new(),
            gpu: None,
            loaded: HashMap::new(),
            table_uploads: HashMap::new(),
            outcomes: Vec::new(),
        })
    }

    pub fn resolve_out(&self, rel: &str) -> PathBuf {
        let p = PathBuf::from(rel);
        if p.is_absolute() { p } else { self.out_dir.join(p) }
    }

    pub fn invalidate_scene(&mut self, scene: &Path) {
        self.graphs.remove(scene);
        self.compiled.retain(|k, _| k.scene != scene);
        self.loaded.retain(|k, _| k.compile.scene != scene);
        self.table_uploads.retain(|(s, _), _| s != scene);
    }

    pub fn write_table_all(&mut self, scene: &Path, table: &str, offset: u64, bytes: &[u8]) -> Result<usize, String> {
        let off = usize::try_from(offset).map_err(|_| "table offset overflow")?;
        let key = (scene.to_path_buf(), table.to_owned());
        let cached = self.table_uploads.entry(key).or_default();
        if off == 0 && bytes.len() >= cached.len() {
            cached.clear();
            cached.extend_from_slice(bytes);
        } else {
            let end = off.checked_add(bytes.len()).ok_or("table end overflow")?;
            if cached.len() < end { cached.resize(end, 0); }
            cached[off..end].copy_from_slice(bytes);
        }
        let mut count = 0usize;
        for (lk, loaded) in &self.loaded {
            if lk.compile.scene == scene {
                loaded.write_table(table, offset, bytes)?;
                count += 1;
            }
        }
        Ok(count)
    }

    pub fn table_names(&self, scene: &Path) -> Vec<String> {
        self.loaded.iter()
            .find(|(lk, _)| lk.compile.scene == scene)
            .map(|(_, l)| l.table_names())
            .unwrap_or_default()
    }

    pub fn pass_waves(&self, scene: &Path) -> Vec<(String, u16, bool)> {
        self.loaded.iter()
            .find(|(lk, _)| lk.compile.scene == scene)
            .map(|(_, l)| l.pass_waves().to_vec())
            .unwrap_or_default()
    }

    pub fn loaded_for(&self, scene: &Path) -> Option<Arc<Loaded>> {
        self.loaded.iter()
            .find(|(lk, _)| lk.compile.scene == scene && lk.compile.aov == aov_tag(Aov::Beauty))
            .or_else(|| self.loaded.iter().find(|(lk, _)| lk.compile.scene == scene))
            .map(|(_, l)| Arc::clone(l))
    }

    pub fn read_table_bytes(&mut self, scene: &Path, table: &str) -> Result<Vec<u8>, String> {
        let loaded = self.loaded_for(scene)
            .ok_or_else(|| format!("no loaded instance for `{}`", scene.display()))?;
        let gpu = self.gpu()?;
        loaded.read_table_bytes(gpu, table)
    }

    pub fn read_table_f32(&mut self, scene: &Path, table: &str) -> Result<Vec<f32>, String> {
        let loaded = self.loaded_for(scene)
            .ok_or_else(|| format!("no loaded instance for `{}`", scene.display()))?;
        let gpu = self.gpu()?;
        loaded.read_table_f32(gpu, table)
    }

    pub fn graph(&mut self, scene: &Path) -> Result<&Graph, String> {
        let key = scene.to_path_buf();
        if !self.graphs.contains_key(&key) {
            let g = loft_cli::sources(scene)?;
            self.graphs.insert(key.clone(), g);
        }
        Ok(&self.graphs[&key])
    }

    pub fn compile(&mut self, scene: &Path, overrides: &[(String, f64)], aov: Aov) -> Result<Arc<CompiledEntry>, String> {
        let key = CompileKey {
            scene: scene.to_path_buf(),
            overrides: overrides.iter().map(|(k, v)| (k.clone(), v.to_bits())).collect(),
            aov: aov_tag(aov),
        };
        if let Some(hit) = self.compiled.get(&key) {
            return Ok(Arc::clone(hit));
        }
        let g = self.graph(scene)?;
        let (program, report, compiled) = loft_passes::compile_aov(g, overrides, aov).map_err(|d| d.render(g))?;
        let global_l_max = max_bound(program.kinds.iter().flat_map(|k| k.lipschitz.iter().copied()));
        let entry = Arc::new(CompiledEntry { global_l_max, program, report, compiled });
        self.compiled.insert(key, Arc::clone(&entry));
        Ok(entry)
    }

    pub fn gpu(&mut self) -> Result<&Gpu, String> {
        if self.gpu.is_none() {
            self.gpu = Some(loft_native::gpu()?);
        }
        Ok(self.gpu.as_ref().expect("gpu initialized"))
    }

    pub fn load(
        &mut self,
        scene: &Path,
        overrides: &[(String, f64)],
        aov: Aov,
        size: (u32, u32),
    ) -> Result<(Arc<CompiledEntry>, Arc<Loaded>), String> {
        let entry = self.compile(scene, overrides, aov)?;
        let ckey = CompileKey {
            scene: scene.to_path_buf(),
            overrides: overrides.iter().map(|(k, v)| (k.clone(), v.to_bits())).collect(),
            aov: aov_tag(aov),
        };
        let lkey = LoadKey { compile: ckey, size };
        if let Some(hit) = self.loaded.get(&lkey) {
            return Ok((entry, Arc::clone(hit)));
        }
        let gpu = self.gpu()?;
        let loaded = Arc::new(Loaded::with_aov(gpu, &entry.program, size, None, aov)?);
        for ((s, tname), data) in &self.table_uploads {
            if s == scene {
                let _ = loaded.write_table(tname, 0, data);
            }
        }
        self.loaded.insert(lkey, Arc::clone(&loaded));
        Ok((entry, loaded))
    }

    /// Load a fresh full-schedule instance (including fixed-step laws and clean initial tables)
    /// reusing the cached compilation and GPU device.
    pub fn load_fresh_schedule(
        &mut self,
        scene: &Path,
        overrides: &[(String, f64)],
        size: (u32, u32),
    ) -> Result<(Arc<CompiledEntry>, Loaded), String> {
        let entry = self.compile(scene, overrides, Aov::Beauty)?;
        let gpu = self.gpu()?;
        let loaded = Loaded::for_schedule(gpu, &entry.program, size)?;
        for ((s, tname), data) in &self.table_uploads {
            if s == scene {
                let _ = loaded.write_table(tname, 0, data);
            }
        }
        Ok((entry, loaded))
    }

    pub fn step_cache_hash(&mut self, scene: &Path, step: &StepSpec) -> Result<String, String> {
        let g = self.graph(scene)?;
        let mut h = blake3::Hasher::new();
        h.update(b"loft-tools-v1");
        h.update(step.tool.as_bytes());
        let args_s = serde_json::to_string(&step.args).unwrap_or_default();
        h.update(args_s.as_bytes());
        for (name, text) in &g.files {
            h.update(name.as_bytes());
            h.update(text.as_bytes());
        }
        Ok(h.finalize().to_hex().to_string())
    }
}

pub fn topo_sort(steps: &[StepSpec]) -> Result<Vec<usize>, String> {
    let mut id_to_idx: BTreeMap<&str, usize> = BTreeMap::new();
    for (i, s) in steps.iter().enumerate() {
        if id_to_idx.insert(s.id.as_str(), i).is_some() {
            return Err(format!("duplicate step id `{}`", s.id));
        }
    }
    let mut order = Vec::with_capacity(steps.len());
    let mut visited = vec![0u8; steps.len()]; // 0=unvisited, 1=visiting, 2=done
    fn dfs(i: usize, steps: &[StepSpec], map: &BTreeMap<&str, usize>, vis: &mut [u8], out: &mut Vec<usize>) -> Result<(), String> {
        if vis[i] == 2 { return Ok(()); }
        if vis[i] == 1 { return Err(format!("cycle detected at step `{}`", steps[i].id)); }
        vis[i] = 1;
        for dep in &steps[i].after {
            let &di = map.get(dep.as_str()).ok_or_else(|| format!("step `{}` depends on unknown step `{dep}`", steps[i].id))?;
            dfs(di, steps, map, vis, out)?;
        }
        vis[i] = 2;
        out.push(i);
        Ok(())
    }
    for i in 0..steps.len() {
        dfs(i, steps, &id_to_idx, &mut visited, &mut order)?;
    }
    Ok(order)
}

pub fn run_graph(
    graph: &PipelineGraph,
    dispatch: impl Fn(&mut Session, &Path, &StepSpec) -> Result<StepOutcome, String>,
) -> Result<(Vec<StepOutcome>, bool), String> {
    let out_dir = graph.out_dir.clone().unwrap_or_else(|| PathBuf::from("out/loft_tools"));
    let mut session = Session::new(out_dir.clone())?;
    let order = topo_sort(&graph.steps)?;
    let mut gate_failed = false;
    let mut seen_cache: HashSet<String> = HashSet::new();

    for idx in order {
        let step = &graph.steps[idx];
        let scene = step.scene.as_deref().unwrap_or(graph.scene.as_path());
        let cache_meta = session.out_dir.join(format!(".cache_{}.json", step.id));
        if step.cache && let Ok(hash) = session.step_cache_hash(scene, step)
            && seen_cache.insert(step.id.clone())
            && let Ok(text) = fs::read_to_string(&cache_meta)
            && let Ok(prev) = serde_json::from_str::<Value>(&text)
            && prev.get("hash").and_then(Value::as_str) == Some(hash.as_str())
            && let Some(prev_out) = prev.get("outcome")
            && let Ok(mut cached) = serde_json::from_value::<StepOutcome>(prev_out.clone())
            && cached.artifacts.iter().all(|a| Path::new(a).is_file())
        {
            cached.status = "cached".into();
            cached.elapsed_ms = 0.0;
            println!("[cached] {} ({})", step.id, step.tool);
            session.outcomes.push(cached);
            continue;
        }

        let t0 = Instant::now();
        let mut outcome = dispatch(&mut session, scene, step)?;
        outcome.elapsed_ms = (t0.elapsed().as_secs_f64() * 1000.0 * 10.0).round() / 10.0;
        println!("[{}] {} ({}) {:.1} ms -> {:?}", outcome.status, outcome.id, outcome.tool, outcome.elapsed_ms, outcome.artifacts);

        if step.cache && outcome.status == "ok" && let Ok(hash) = session.step_cache_hash(scene, step) {
            let blob = json!({ "hash": hash, "outcome": &outcome });
            let _ = fs::write(&cache_meta, serde_json::to_string_pretty(&blob).unwrap_or_default());
        }
        let failed = outcome.status == "fail";
        session.outcomes.push(outcome);
        if failed && step.gate {
            eprintln!("gate `{}` failed — halting downstream pipeline steps.", step.id);
            gate_failed = true;
            break;
        }
    }

    let report = json!({
        "scene": graph.scene.display().to_string(),
        "out_dir": out_dir.display().to_string(),
        "gate_failed": gate_failed,
        "steps": &session.outcomes,
    });
    let report_path = out_dir.join("report.json");
    fs::write(&report_path, serde_json::to_string_pretty(&report).map_err(|e| e.to_string())? + "\n")
        .map_err(|e| format!("{}: {e}", report_path.display()))?;
    Ok((session.outcomes, gate_failed))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolve_omit_waves_handles_render_exact_suffix_glob_and_unknown() {
        let passes = vec![
            ("pose_acting".into(), 0, false),
            ("audio::step_fdtd".into(), 1, false),
            ("audio::spatialize".into(), 2, false),
            ("caldera_transport".into(), 3, true),
            ("caldera_film".into(), 4, true),
        ];
        assert_eq!(resolve_omit_waves(&passes, true, &[]).unwrap(), vec![3, 4]);
        assert_eq!(
            resolve_omit_waves(&passes, false, &["step_fdtd".into()]).unwrap(),
            vec![1]
        );
        assert_eq!(
            resolve_omit_waves(&passes, false, &["audio::*".into()]).unwrap(),
            vec![1, 2]
        );
        assert_eq!(
            resolve_omit_waves(&passes, true, &["audio::*".into()]).unwrap(),
            vec![1, 2, 3, 4]
        );
        let err = resolve_omit_waves(&passes, false, &["nonexistent".into()]).unwrap_err();
        assert!(err.contains("nonexistent") && err.contains("pose_acting"));
    }

    #[test]
    fn lowered_bundle_reports_pass_waves_for_compute_and_draw() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(
            dir.path().join("step.wgsl"),
            "@group(2) @binding(0) var<storage, read_write> Out: array<f32>;\n@compute @workgroup_size(1) fn step() { Out[0] += 1.0; }\n",
        )
        .unwrap();
        fs::write(
            dir.path().join("draw.wgsl"),
            "@group(1) @binding(0) var<storage, read> Out: array<f32>;\n@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f { let p = array(vec2(-1.,-1.), vec2(3.,-1.), vec2(-1.,3.)); return vec4(p[i], 0., 1.); }\n@fragment fn fs() -> @location(0) vec4f { return vec4f(Out[0], 0., 0., 1.); }\n",
        )
        .unwrap();
        let text = r#"
struct Word { v: f }
schedule Main {
    table(Out, row: Word, capacity: 4)
    pass step_sim reads [] writes [Out] {
        for _ in 0..4 {
            dispatch("step.wgsl", "step", 1)
        }
    }
    pass present reads [FrameUniform, Out] writes [Swapchain] {
        draw("draw.wgsl", "vs", "fs", vertices: 3, cull: none)
    }
}
"#;
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let src = loft_passes::source::Graph::text(&root, &dir.path().join("test.loft"), text);
        let (program, _, _) = loft_passes::compile(&src, &[]).expect("compile scene");
        let plan = loft_passes::bundle::lower_program(
            &program,
            vec![],
            (64, 64),
            loft_passes::bundle::Options::default(),
            |_, _| vec![0u8; loft_passes::program::abi::FRAME_BYTES as usize],
        )
        .expect("lower bundle");
        assert_eq!(
            plan.pass_waves,
            vec![
                ("step_sim".to_owned(), 0, false),
                ("present".to_owned(), 1, true),
            ]
        );
        assert_eq!(resolve_omit_waves(&plan.pass_waves, true, &[]).unwrap(), vec![1]);
        assert_eq!(
            resolve_omit_waves(&plan.pass_waves, false, &["step_sim".into()]).unwrap(),
            vec![0]
        );
    }
}
