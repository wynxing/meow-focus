"""Offline asset/geometry audit for the adapted rigs (not a Flutter test).

Run from any directory: python mobile/tool/verify_breed_rigs.py.
Requires Pillow, numpy, scipy (as generator). Original Dart CatPoseProfile
values are used. The Flutter painter and runtime still require Flutter CI.
"""
from pathlib import Path
import json,re,math
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT=Path(__file__).resolve().parents[1]
CATS=ROOT/'assets/images/v2/cats'
META=json.loads((CATS/'breed_rig/rig_meta.json').read_text())
SOURCE=(ROOT/'lib/core/widgets/cat_soft_mesh.dart').read_text()

def parse_profile(key):
    breed,pose=key.rsplit('_',1)
    search=rf"'{breed}': const CatPoseProfile\(\s*breed: '{breed}',\s*pose: CatMeshPose.{pose},(.*?)\n    \),"
    s=re.search(search,SOURCE,re.S).group(1)
    def values(pattern): return [float(x) for x in re.search(pattern,s).groups()]
    def ear(name):
        a=values(name+r': CatEarGeometry\(base: Offset\(([\d.]+), ([\d.]+)\), tip: Offset\(([\d.]+), ([\d.]+)\), radius: ([\d.]+)')
        return np.array(a[:2]),np.array(a[2:4]),a[4]
    a=values(r'tail: CatTailGeometry\(root: Offset\(([\d.]+), ([\d.]+)\), mid: Offset\(([\d.]+), ([\d.]+)\), tip: Offset\(([\d.]+), ([\d.]+)\), radius: ([\d.]+), maxSwingNorm: ([\d.]+)')
    face=values(r'faceCore: CatSoftRegion\(center: Offset\(([\d.]+), ([\d.]+)\), rx: ([\d.]+), ry: ([\d.]+)')
    paws=[tuple(map(float,x)) for x in re.findall(r'center: Offset\(([\d.]+), ([\d.]+)\), rx: ([\d.]+), ry: ([\d.]+)',re.search(r'paws: \[(.*?)\]',s,re.S).group(1))]
    match=re.search(r'earBendScale: ([\d.]+)',s)
    return dict(key=key,pose=pose,left=ear('leftEar'),right=ear('rightEar'),
                root=np.array(a[:2]),mid=np.array(a[2:4]),tip=np.array(a[4:6]),
                radius=a[6],maxSwing=a[7],face=face,paws=paws,earScale=float(match.group(1)) if match else 1.)

def smooth(a,b,x):
    t=np.clip((x-a)/(b-a),0,1)
    return t*t*(3-2*t)

def norm(v):return np.linalg.norm(v,axis=-1)

def segment(p,a,b):
    ab=b-a
    t=np.clip(np.sum((p-a)*ab,axis=-1)/np.sum(ab*ab),0,1)
    return norm(p-a-ab*t[...,None]),t

def motion(profile,p,left,right,tail):
    # Formula mirrors _profileJointOffset, using normalized coordinates.
    pose=profile['pose']; f=profile['face']
    face=smooth(1.22,.78,np.sqrt(((p[...,0]-f[0])/f[2])**2+((p[...,1]-f[1])/f[3])**2))
    lock=np.zeros(p.shape[:-1])
    for a in profile['paws']:
        dd=np.sqrt(((p[...,0]-a[0])/a[2])**2+((p[...,1]-a[1])/a[3])**2)
        lock=np.maximum(lock,smooth(1.42,.72,dd))
    cut=.905 if pose=='home' else .735
    bottom=smooth(cut-.035,cut+.025,p[...,1])*(smooth(.62,.48,p[...,0]) if pose=='home' else np.where(p[...,0]<.34,1.,smooth(.76,.68,p[...,0])*smooth(.56,.62,p[...,0])))
    protected=(1-np.maximum(lock,bottom))*(1-face)
    result=np.zeros_like(p)
    for name,degrees in [('left',left),('right',right)]:
        a,b,r=profile[name];ab=b-a
        t=np.clip(np.sum((p-a)*ab,axis=-1)/np.sum(ab*ab),-.15,1.35)
        distance=norm(p-a-ab*np.clip(t,0,1)[...,None])
        weight=smooth(r*1.45,r*.35,distance)*smooth(0,.95,t)
        angle=np.deg2rad(degrees)*weight
        c=np.cos(angle);s=np.sin(angle);v=p-a
        result+=np.stack((v[...,0]*c-v[...,1]*s,v[...,0]*s+v[...,1]*c),axis=-1)-v
    d1,t1=segment(p,profile['root'],profile['mid'])
    d2,t2=segment(p,profile['mid'],profile['tip'])
    along=np.where(d1<=d2,t1*.5,.5+t2*.5)
    strength=smooth(profile['radius']*1.45,profile['radius']*.4,np.minimum(d1,d2))*smooth(.02,.85,along)
    amp=profile['maxSwing']*(.33 if pose=='home' else .45)
    direction=np.array([.25,-.85] if pose=='home' else [.90,-.24])
    result+=(strength*amp*tail)[...,None]*direction
    return result*protected[...,None]

def run():
    total=0; maxstrain=0; masters=[]
    for key,eyes in META.items():
        profile=parse_profile(key)
        im=np.array(Image.open(CATS/f'cat_{key}.png').convert('RGBA'))
        assert im.shape==(1024,1024,4)
        for eye in eyes:
            l,t,r,b=eye['box']; assert 0<=l<r<=1024 and 0<=t<b<=1024
            for name in ['iris','pupil','lid']:
                asset=np.array(Image.open(CATS/'breed_rig'/f'{eye["stem"]}_{name}.png'))
                assert asset.shape==(b-t,r-l,4), (key,name)
                assert asset[:,:,3].max()==255
                total+=1
            for poly in ['maskPoly','coverPoly']:
                pts=np.array(eye[poly]);assert len(pts)>=4 and ((pts>=0)&(pts<=1)).all()
            pupil=np.array(Image.open(CATS/'breed_rig'/f'{eye["stem"]}_pupil.png'))[:,:,3]
            assert 0 < (pupil>0).sum() < pupil.size*.55
        p=np.stack(np.meshgrid(np.linspace(0,1,27),np.linspace(0,1,27)),axis=-1)
        maxdeg=(7.2 if profile['pose']=='study' else 9.8)*profile['earScale']
        for sign in (-1,1):
            u=motion(profile,p,-maxdeg*sign,maxdeg*sign,sign)
            strain=max(norm(np.diff(u,axis=0)).max(),norm(np.diff(u,axis=1)).max())*26
            maxstrain=max(maxstrain,strain)
            assert strain<.7,(key,strain)
            paws=np.array([[x[0],x[1]] for x in profile['paws']])
            assert norm(motion(profile,paws,-maxdeg*sign,maxdeg*sign,sign)).max()<1e-6
            assert norm(motion(profile,profile['root'],-maxdeg*sign,maxdeg*sign,sign))<1e-5
            assert norm(motion(profile,profile['tip'],-maxdeg*sign,maxdeg*sign,sign))*1024>1
            for a in ('left','right'):
                assert norm(motion(profile,profile[a][1],-maxdeg*sign,maxdeg*sign,sign))*1024>1
        masters.append(key)
        print(f'{key}: paired eye texture sizes, mask bounds, paw/root anchors, local joint movement PASS')
    assert total==48,len(masters)
    print(f'PASS: {len(masters)} pose rigs, {total} eye textures; max normalized neighboring joint strain {maxstrain:.3f} (<0.7)')
if __name__=='__main__': run()
