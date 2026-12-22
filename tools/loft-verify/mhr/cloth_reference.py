"""Independent reference from the pinned upstream CPU-compatible NeDO modules."""

import hashlib
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.request import urlopen

import torch
from scarf import VERSION, checkpoint, panel, proposal


@torch.inference_mode()
def parity(folder):
    # Import only the two reviewed modules. The full package imports CUDA dependencies.
    with TemporaryDirectory() as tmp:
        for path, sha in [
            (
                "nn/network.py",
                "b717402756255907bde420b5bc744d76653231a26cc2d40f08e7eb85b8e6d419",
            ),
            (
                "state.py",
                "4edee73931662df933f2aa590833ffb9ac9f143b64490b0aac689160485bd046",
            ),
        ]:
            dest = Path(tmp) / "nedo_reference" / path
            dest.parent.mkdir(exist_ok=True, parents=True)
            with urlopen(
                f"https://raw.githubusercontent.com/zhojyu/nedo/{VERSION}/nedo/{path}",
                timeout=60,
            ) as f:
                source = f.read()
            if hashlib.sha256(source).hexdigest() != sha:
                raise ValueError("Unexpected upstream source")
            dest.write_bytes(source)
        sys.path.insert(0, tmp)
        from nedo_reference.nn.network import LearnedOptimizer, MeshGraph

        weights = checkpoint(folder)["network"]
        solver = LearnedOptimizer()
        solver.load_state_dict(weights)
        rest, free, _, _, graph = panel()
        mesh = MeshGraph.build(graph.nonzero().T, len(rest))
        history = solver.initial_history(rest[None])
        torch.manual_seed(413)
        peak = 0.0
        for i in range(12):
            grad = torch.randn_like(rest) * 0.001
            grad[~free] = 0
            local = (
                history.last_gradient[0],
                history.last_update[0] * free[:, None],
                history.log_scale[0, 0],
            )
            result, scale = proposal(weights, graph, free, grad, local, None)
            update, history = solver(
                gradient=grad[None], history=history, pinned=~free, graph=mesh
            )
            error = (update[0, free] - result[free]).abs().max()
            peak = max(peak, float(error))
            torch.testing.assert_close(
                scale, history.log_scale[0, 0], rtol=1e-5, atol=2e-5
            )
            torch.testing.assert_close(
                result[free], update[0, free], rtol=1e-4, atol=1.0e-7
            )
        print(
            "12 sequential free-node proposals match upstream. Max component difference (m)",
            peak,
        )


if __name__ == "__main__":
    torch.set_num_threads(1)
    parity(Path(sys.argv[1]))
