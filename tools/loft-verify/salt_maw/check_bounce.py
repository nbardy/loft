# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Catch a false angular response under flat light and a missing horizon correction."""
from pathlib import Path
import json
import sys
import numpy as np
from negative import buffer, warm

def check(folder):
    folder.mkdir(exist_ok=True,parents=True)
    with warm(folder, "tools/loft-verify/salt_maw/bounce.loft", "97x16") as port:
        records=[]
        for contrast,counts in [(0,[1,4,8]),(1,[6,8,12,16,32,64])]:
            for rays in counts:
                case=dict(t=0,live=dict(rays=rays,contrast=contrast))
                lights=buffer(port,'VertexLamps',**case)
                axis=np.frombuffer(lights,'<f4').reshape(97,16)[:,4:7].astype('f8')
                raw=buffer(port,'MeshGradient',skip_render=True,**case)
                slopes=np.frombuffer(raw,'<f4').reshape(97,3,4)[:,:,:3]
                # Each colour has its own test direction. With n normal to
                # a receiver, the Jacobian is .375 * (2/3) * (I - nn^T).
                predicted=.25*contrast*(np.eye(3)-axis[:,:,None]*axis[:,None,:])
                error=float(np.max(np.abs(slopes-predicted)))
                limit=2.e-5 if contrast else 0.
                records.append(dict(contrast=contrast,rays=rays,error=error,limit=limit))
    (folder/'response.json').write_text(json.dumps(records,indent=2)+'\n')
    for row in records:
        print(row)
        if not row['error']<=row['limit']:
            raise ValueError("Unexpected horizon response")

if __name__=='__main__':
    check(Path(sys.argv[1]).resolve())
