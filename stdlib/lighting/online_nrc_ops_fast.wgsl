// SPDX-License-Identifier: Apache-2.0
// Fast f16 + subgroupAdd + atomic<f32> + 32 KiB workgroup backend for online_nrc.wgsl.
enable f16;

const NRC_LOSS_SLOT: u32 = 8736u;

@group(2) @binding(4) var<storage, read_write> GradWr: array<atomic<f32>>;

var<workgroup> nrc_wg_scratch: array<f32, 8192>;

fn nrc_grad_add(idx: u32, val: f32) {
    atomicAdd(&GradWr[idx], clamp(val, -2.0, 2.0));
}

fn nrc_loss_add(val: f32) {
    atomicAdd(&GradWr[NRC_LOSS_SLOT], clamp(val, 0.0, 16.0));
}

fn nrc_grad_take(idx: u32) -> f32 {
    let v = atomicLoad(&GradWr[idx]);
    atomicStore(&GradWr[idx], 0.0);
    return v;
}

fn nrc_loss_take() -> f32 {
    let v = atomicLoad(&GradWr[NRC_LOSS_SLOT]);
    atomicStore(&GradWr[NRC_LOSS_SLOT], 0.0);
    return v;
}

fn nrc_grad_zero(idx: u32) {
    atomicStore(&GradWr[idx], 0.0);
}

fn nrc_act_quant(x: f32) -> f32 {
    return f32(f16(clamp(x, -65000.0, 65000.0)));
}

fn nrc_loss_reduce(local_loss: f32, lid_x: u32) -> f32 {
    let sg_sum = f32(subgroupAdd(f16(clamp(local_loss, 0.0, 65000.0))));
    let sg_cnt = f32(max(subgroupAdd(1u), 1u));
    nrc_wg_scratch[lid_x] = sg_sum / sg_cnt;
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
