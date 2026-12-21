// SPDX-License-Identifier: Apache-2.0
// Portable f32 + atomic<i32> fixed-point + 8 KiB workgroup backend for online_nrc.wgsl.

const NRC_LOSS_SLOT: u32 = 8736u;

@group(2) @binding(4) var<storage, read_write> GradWr: array<atomic<i32>>;

var<workgroup> nrc_wg_scratch: array<f32, 2048>;

fn nrc_grad_add(idx: u32, val: f32) {
    atomicAdd(&GradWr[idx], i32(clamp(val, -2.0, 2.0) * 65536.0));
}

fn nrc_loss_add(val: f32) {
    atomicAdd(&GradWr[NRC_LOSS_SLOT], i32(clamp(val, 0.0, 16.0) * 4096.0));
}

fn nrc_grad_take(idx: u32) -> f32 {
    let v = atomicLoad(&GradWr[idx]);
    atomicStore(&GradWr[idx], 0);
    return f32(v) * (1.0 / 65536.0);
}

fn nrc_loss_take() -> f32 {
    let v = atomicLoad(&GradWr[NRC_LOSS_SLOT]);
    atomicStore(&GradWr[NRC_LOSS_SLOT], 0);
    return f32(v) * (1.0 / 4096.0);
}

fn nrc_grad_zero(idx: u32) {
    atomicStore(&GradWr[idx], 0);
}

fn nrc_act_quant(x: f32) -> f32 {
    return x;
}

fn nrc_loss_reduce(local_loss: f32, lid_x: u32) -> f32 {
    nrc_wg_scratch[lid_x] = local_loss;
    workgroupBarrier();
    var stride = 128u;
    loop {
        if (stride == 0u) { break; }
        if (lid_x < stride) {
            nrc_wg_scratch[lid_x] += nrc_wg_scratch[lid_x + stride];
        }
        workgroupBarrier();
        stride = stride >> 1u;
    }
    return nrc_wg_scratch[0];
}
