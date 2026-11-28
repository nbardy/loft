/// Stable symbol word also used by the host when looking up an authored tag.
pub fn event_tag(name: &str) -> u32 {
    u32::from_le_bytes(blake3::hash(name.as_bytes()).as_bytes()[..4].try_into().unwrap())
}

/// Bind the returned outbox as read/write storage in the pass declaration.
pub fn event_wgsl(group: u8, slot: u32, tick: &str) -> String {
    format!("\nstruct OutboxEvent {{ tag: u32, instance_id: u32, site_id: u32, tick: u32, payload: vec4<f32> }}\n\
struct OutboxHeader {{ write_count: atomic<u32>, capacity: u32, dropped: atomic<u32>, frame_idx: u32 }}\n\
struct Outbox {{ header: OutboxHeader, events: array<OutboxEvent> }}\n\
@group({group}) @binding({slot}) var<storage, read_write> loft_outbox: Outbox;\n\
fn emit_event(tag: u32, instance_id: u32, site_id: u32, payload: vec4<f32>) {{\n\
    let slot = atomicAdd(&loft_outbox.header.write_count, 1u);\n\
    if slot < loft_outbox.header.capacity {{\n\
        loft_outbox.events[slot] = OutboxEvent(tag, instance_id, site_id, {tick}, payload);\n\
    }} else {{\n\
        atomicAdd(&loft_outbox.header.dropped, 1u);\n\
    }}\n}}\n")
}
