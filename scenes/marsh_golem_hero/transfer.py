"""Sample geometric visibility on the source sculpture, in its +Z-up coordinates."""
import numpy as np
from embreex.mesh_construction import TriangleMesh
from embreex.rtcore_scene import EmbreeScene

def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)

class Visibility:
    def __init__(self,vertices,faces):
        self.scene=EmbreeScene()
        self.mesh=TriangleMesh(self.scene,np.ascontiguousarray(vertices[:,:3]),np.ascontiguousarray(faces[:,:3]))

    def distance(self,p,d,r):
        return self.scene.run(np.ascontiguousarray(p,dtype='f'),np.ascontiguousarray(d,dtype='f'),
                              dists=np.ascontiguousarray(np.broadcast_to(r,len(p)),dtype='f'),query='DISTANCE')

    def sample(self,p,n):
        # Ambient accessibility and the solid angles of the two fixed studio sources.
        # Lamp transport remains dynamic. No view, camera projection or beauty pixels are baked.
        n=unit(n)
        u=unit(np.cross(n,np.where(abs(n[:,2:3])<0.88,[0,0,1],[0,1,0])))
        v=np.cross(n,u)
        origin=p+n*.012
        access=np.zeros(len(p))
        key=np.zeros(len(p))
        moon=np.zeros(len(p))
        for i in range(32):
            phi=i*2.39996323
            r=((i+.5)/32)**.5
            h=r*(u*np.cos(phi)+v*np.sin(phi))
            dist=self.distance(origin,h+n*(1-r*r)**.5,1.35)
            access+=np.clip(dist/0.92,0,1)**0.65/32
            if i%2:continue
            offset=.41*h
            to_key=np.array([-2.80,-4.25,5.76])+offset-origin
            limit=np.linalg.norm(to_key,axis=1)-.025
            key+=(self.distance(origin,unit(to_key),limit)>=limit-.001)/16
            d=unit(np.array([.86,.33,.58])+.11*h)
            moon+=(self.distance(origin,d,8.0)>7.99)/16
        return np.rint(255*np.clip(np.stack([access,key,moon],axis=1),0,1)).astype(np.uint32)
