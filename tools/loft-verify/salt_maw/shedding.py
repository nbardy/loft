"""Check optical breakup on the same flights, times and lenses as Cataract."""
from pathlib import Path
import json
import sys

from negative import SCENE, expose, warm

def capture(root):
    scene=Path(SCENE).parent
    plan=json.loads((scene/'cataract.json').read_text())
    plan['live'].update(json.loads((scene/'shedding.json').read_text()))
    output=root/'shedding'
    output.mkdir(exist_ok=True)
    receipt=output/'plan.json'
    if receipt.exists() and json.loads(receipt.read_text())!=plan:
        raise ValueError("Choose a fresh output directory for the altered settings")
    receipt.write_text(json.dumps(plan,indent=2)+'\n')
    with warm(output, SCENE, plan['size']) as port:
        for shot,frames in zip(plan['shots'],[[53,26],[0,40,64,91,165,224]],strict=True):
            for i in frames:
                expose(port,output,plan['live'],shot,i,plan['size'],shot['samples'],True)


if __name__=='__main__':
    capture(Path(sys.argv[1]).resolve())
