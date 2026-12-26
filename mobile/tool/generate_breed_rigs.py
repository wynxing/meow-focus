"""Generate eye-only textures from the four existing intact breed masters.

Requires Pillow, numpy, scipy. No generated body/ear/tail layers; originals
are never modified. Run from mobile/ with python tool/generate_breed_rigs.py.
"""
from pathlib import Path
import json
import math
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
from scipy.spatial import ConvexHull

ROOT = Path(__file__).resolve().parents[1]
CATS = ROOT / 'assets/images/v2/cats'
OUT = CATS / 'breed_rig'
DART = ROOT / 'lib/core/widgets/cat_breed_alive_specs.dart'

# Eye search boxes measured individually against the 1024px original masters.
BOXES = {
    'calico_home': [(226,315,311,376),(390,315,474,375)],
    'ragdoll_home': [(215,309,299,375),(381,310,458,375)],
    'siamese_home': [(212,307,295,374),(382,306,466,373)],
    'british_shorthair_home': [(208,299,285,362),(378,301,464,362)],
    'calico_study': [(215,311,273,354),(332,310,385,354)],
    'ragdoll_study': [(214,298,268,344),(315,298,371,344)],
    'siamese_study': [(229,304,282,350),(330,302,386,352)],
    'british_shorthair_study': [(209,304,268,352),(329,304,385,352)],
}

def hull_from_mask(mask):
    y,x=np.where(mask)
    points=np.column_stack((x,y))
    if len(points)<12:
        raise ValueError('insufficient pixels for eye contour')
    return points[ConvexHull(points).vertices].astype(float)

def poly_mask(poly, shape):
    im=Image.new('L',(shape[1],shape[0]))
    ImageDraw.Draw(im).polygon([tuple(p) for p in poly],fill=255)
    return np.array(im)>0

def grow(poly, px):
    center=poly.mean(axis=0)
    delta=poly-center
    n=np.maximum(np.linalg.norm(delta,axis=1,keepdims=True),1)
    return poly+px*delta/n

def iris_hue(rgb, breed):
    r,g,b=rgb.astype(float).transpose(2,0,1)
    if breed in ('ragdoll','siamese'):
        return (b-r>9)&(g-r>2)&(b>105)
    if breed=='calico':
        return (r>135)&(g>112)&(g-b>25)&(r-g<42)
    return (r-g>26)&(g-b>9)&(r>120)

def fill_from_mask(rgb, known, hole, sigma=1.8):
    """Interpolate local original colors; keep fine grain sampled from real fur/iris."""
    if not known.any():
        raise ValueError('empty sampling region')
    nearest=ndimage.distance_transform_edt(~known,return_distances=False,return_indices=True)
    sampled=rgb[tuple(nearest)].astype(float)
    soft=ndimage.gaussian_filter(sampled,(sigma,sigma,0))
    # Grain from the sampled pixels, without changing the surrounding master.
    grain=rgb.astype(float)-ndimage.gaussian_filter(rgb.astype(float),(1.0,1.0,0))
    fill=np.clip(soft+grain[tuple(nearest)]*0.7,0,255)
    result=rgb.copy()
    result[hole]=fill[hole].astype(np.uint8)
    return result

def build_eye(master, box, breed, pose, side):
    l,t,r,b=box
    search=master[t:b,l:r,:3]
    hue=ndimage.binary_opening(iris_hue(search,breed),structure=np.ones((2,2)))
    labels,_=ndimage.label(hue)
    sizes=np.bincount(labels.ravel());sizes[0]=0
    mask=np.isin(labels,np.flatnonzero(sizes>=max(10,sizes.max()*0.10)))
    interior=hull_from_mask(mask)+np.array([l,t])
    # Include antialiased iris pixels and the top of the pupil, while leaving
    # the original external ink line on the full master.
    interior=grow(interior,1.25 if pose=='home' else 0.8)
    cover=grow(interior,10.0 if pose=='home' else 7.5)
    low=np.floor(cover.min(axis=0)-8).astype(int)
    high=np.ceil(cover.max(axis=0)+9).astype(int)
    l,t=low; r,b=high
    crop=master[t:b,l:r,:3].copy()
    shape=crop.shape[:2]
    origin=np.array([l,t])
    local=interior-origin
    coverLocal=cover-origin
    eye=poly_mask(local,shape)
    coverMask=poly_mask(coverLocal,shape)
    yy,xx=np.indices(shape)
    mid=(local.min(axis=0)+local.max(axis=0))/2
    width=float(local[:,0].max()-local[:,0].min())
    height=float(local[:,1].max()-local[:,1].min())
    # Dark pupil pixels within the central 70% of the iris. Fill the
    # enclosed specular highlight; do not extract the surrounding lash.
    lum=crop.astype(float).mean(axis=2)
    dark=(lum<115)&eye&(np.abs(xx-mid[0])<width*.36)
    labs,_=ndimage.label(dark)
    counts=np.bincount(labs.ravel());counts[0]=0
    if counts.max()<10: raise ValueError(f'no pupil {breed} {pose} {side}')
    pupilCore=labs==counts.argmax()
    pupilHull=poly_mask(hull_from_mask(pupilCore),shape)&eye
    pupilMask=ndimage.binary_dilation(pupilHull,iterations=1)&eye
    # Opaque core preserves the original pixels exactly when gaze is neutral.
    pupilAlpha=pupilMask.astype(np.uint8)*255
    irisKnown=eye & iris_hue(crop,breed) & ~ndimage.binary_dilation(pupilMask,iterations=1)
    iris=fill_from_mask(crop,irisKnown,pupilMask,sigma=1.25)
    # Sample the fur immediately outside the *expanded* opening, avoid dark
    # outline pixels and retain the actual breed's color/texture (including
    # different left and right calico patches).
    ring=ndimage.binary_dilation(coverMask,iterations=7)&~ndimage.binary_dilation(coverMask,iterations=2)
    # Exclude the dark eye ink/remaining pupil and original colored iris;
    # allow genuinely dark calico/pointed fur.
    min_lum = 96 if breed=='british_shorthair' else 57
    furKnown=ring & ~iris_hue(crop,breed) & (lum>min_lum)
    if furKnown.sum()<20: furKnown=ring & (lum>min_lum)
    # Normalized spatial blending avoids nearest-neighbor wedges on a
    # closed eyelid. Use the smallest neighborhood that reaches local
    # surrounding fur, preserving the two differently colored calico eyes.
    known=furKnown.astype(float)
    vals=crop.astype(float)*known[:,:,None]
    combined=np.zeros_like(vals); pending=coverMask.copy()
    for sigma in (2.5,5.0,8.0,12.0,18.0):
        den=ndimage.gaussian_filter(known,sigma)
        num=ndimage.gaussian_filter(vals,(sigma,sigma,0))
        done=pending & (den>.015)
        combined[done]=num[done]/den[done,None]
        pending &= ~done
    if pending.any():
        combined[pending]=np.median(crop[furKnown],axis=0)
    nearest=ndimage.distance_transform_edt(~furKnown,return_distances=False,return_indices=True)
    grain=crop.astype(float)-ndimage.gaussian_filter(crop.astype(float),(1.0,1.0,0))
    grain=np.clip(grain[tuple(nearest)],-9,9)
    lid=crop.copy()
    lid[coverMask]=np.clip(combined[coverMask]+grain[coverMask]*.45,0,255).astype(np.uint8)
    # Only the clipped opening and cover are rendered. Full crop retains
    # source coordinates for consistent head transforms.
    stem=f'{breed}_{pose}_eye_{side}'
    rgb_a=lambda rgb,alpha: Image.fromarray(np.dstack((rgb,alpha)).astype(np.uint8),'RGBA')
    full=np.full(shape,255,dtype=np.uint8)
    rgb_a(iris,full).save(OUT/f'{stem}_iris.png',optimize=True)
    rgb_a(crop,pupilAlpha).save(OUT/f'{stem}_pupil.png',optimize=True)
    # feather the outer 1px of the inpainted cover; preserve actual fur outside
    distance=ndimage.distance_transform_edt(coverMask)
    lidAlpha=np.clip(distance/2.3,0,1)*255
    rgb_a(lid,lidAlpha.astype(np.uint8)).save(OUT/f'{stem}_lid.png',optimize=True)
    pcoords=np.column_stack(np.where(pupilMask)[::-1])+origin
    center=interior.mean(axis=0)
    # corners use contour extremes (actual iris ink geometry, not orange's coordinates)
    left=interior[np.argmin(interior[:,0])];right=interior[np.argmax(interior[:,0])]
    # local center of pupil (including its original white highlight)
    pc=pcoords.mean(axis=0)
    fur_rgb=np.median(crop[furKnown],axis=0).astype(int)
    ink_rgb=np.median(crop[pupilCore],axis=0).astype(int)
    meta=dict(stem=stem,box=[int(l),int(t),int(r),int(b)],center=center.tolist(),
              pupilCenter=pc.tolist(),width=width,height=height,
              eyMin=float(interior[:,1].min()),eyMax=float(interior[:,1].max()),
              exMin=float(interior[:,0].min()),exMax=float(interior[:,0].max()),
              leftCorner=left.tolist(),rightCorner=right.tolist(),
              lidColor=fur_rgb.tolist(),inkColor=ink_rgb.tolist(),
              lashWidth=3.4 if pose=='home' else 2.65,
              maxGazeX=min(8.0,width*.10),maxGazeY=min(4.4,height*.08),
              maskPoly=(local/np.array([r-l,b-t])).tolist(),
              coverPoly=(coverLocal/np.array([r-l,b-t])).tolist())
    return meta

def dart_spec(m):
    def f(x):return f'{float(x):.4f}'
    def off(p):return f'Offset({f(p[0])}, {f(p[1])})'
    def col(c):return 'Color(0xFF'+''.join(f'{int(i):02X}' for i in c)+')'
    def poly(a):return '['+', '.join(off(x) for x in a)+']'
    base='assets/images/v2/cats/breed_rig/'+m['stem']
    return f"""CatOrangeEyeSpec(
      irisAsset: '{base}_iris.png',
      pupilAsset: '{base}_pupil.png',
      lidAsset: '{base}_lid.png',
      box: Rect.fromLTRB({', '.join(f(x) for x in m['box'])}),
      center: {off(m['center'])},
      pupilCenter: {off(m['pupilCenter'])},
      width: {f(m['width'])}, height: {f(m['height'])},
      eyMin: {f(m['eyMin'])}, eyMax: {f(m['eyMax'])},
      exMin: {f(m['exMin'])}, exMax: {f(m['exMax'])},
      leftCorner: {off(m['leftCorner'])}, rightCorner: {off(m['rightCorner'])},
      lidColor: {col(m['lidColor'])}, inkColor: {col(m['inkColor'])},
      lashWidth: {f(m['lashWidth'])}, maxGazeX: {f(m['maxGazeX'])},
      maxGazeY: {f(m['maxGazeY'])},
      maskPoly: {poly(m['maskPoly'])},
      coverPoly: {poly(m['coverPoly'])},
    )"""

def main():
    OUT.mkdir(exist_ok=True)
    data={}
    for key,boxes in BOXES.items():
        breed,pose=key.rsplit('_',1)
        master=np.array(Image.open(CATS/f'cat_{key}.png').convert('RGBA'))
        if master.shape != (1024,1024,4):
            raise ValueError(key)
        data[key]=[build_eye(master,b,breed,pose,side) for b,side in zip(boxes,('left','right'))]
    (OUT/'rig_meta.json').write_text(json.dumps(data,indent=2)+'\n')
    lines=["// Generated by tool/generate_breed_rigs.py; do not hand-edit eye contours.",
           "part of 'cat_orange_alive_rig.dart';",
           "const _breedEyeSpecs = <String, (CatOrangeEyeSpec, CatOrangeEyeSpec)>{"]
    for key,eyes in data.items():
        lines.append(f"  '{key}': (\n    {dart_spec(eyes[0])},\n    {dart_spec(eyes[1])},\n  ),")
    lines.append('};')
    DART.write_text('\n'.join(lines)+'\n')
    print(f'Generated {len(data)} pose rigs, {len(data)*6} eye textures.')
if __name__=='__main__': main()
