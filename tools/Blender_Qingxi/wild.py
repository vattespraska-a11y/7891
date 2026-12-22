"""Blender 4.0.2. Convert CC0 scans, model the crags, firs and walking terrain."""
import bpy,os,sys,random,json,math
from math import sin,cos,pi,tau,sqrt,exp
from mathutils import noise as N,Vector as V
from pathlib import Path
from mathutils.bvhtree import BVHTree
Path("valley/assets").mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
N.seed_set(174)
rng=random.Random(3107)
rand=rng.uniform
def mesh(name,v,f,uv=None):
 m=bpy.data.meshes.new(name)
 m.from_pydata(v,[],f)
 m.update()
 for p in m.polygons:p.use_smooth=True
 if uv:
    u=m.uv_layers.new()
    for l in m.loops:u.data[l.index].uv=uv[l.vertex_index]
 ob=bpy.data.objects.new(name,m)
 bpy.context.scene.collection.objects.link(ob)
 return ob
def export(name,objects):
 bpy.ops.object.select_all(action='DESELECT')
 for ob in objects:ob.select_set(True)
 bpy.ops.export_scene.gltf(filepath=os.path.abspath('valley/assets/'+name+'.glb'),export_format='GLB',export_materials='NONE',use_selection=True,export_yup=True)
def species():
 keep=[]
 for name in ['fern_02','grass_medium_01','rock_07']:
    # Blender imports mesh geometry and UVs. External textures are assigned in Godot.
    d=json.load(open('raw/'+name+'.gltf'))
    for k in ['textures','images','materials','samplers']:d.pop(k,None)
    for m in d['meshes']:
        for p in m['primitives']:p.pop('material',None)
    Path('raw/shape.gltf').write_text(json.dumps(d))
    bpy.ops.import_scene.gltf(filepath=os.path.abspath('raw/shape.gltf'))
    objects=list(bpy.context.selected_objects)
    for i,o in enumerate(sorted(objects,key=lambda o:len(o.data.polygons))):
        print(name,i,len(o.data.polygons),[round(t,3) for t in o.dimensions])
        lod=len(o.data.polygons)
        if name=='grass_medium_01' and i not in (2,4,7) or name=='fern_02' and i not in (0,3):
            bpy.data.objects.remove(o,do_unlink=True);continue
        o.location=(0,0,0)
        if name=='rock_07':
            bpy.context.view_layer.objects.active=o
            m=o.modifiers.new("Erosion LOD","DECIMATE")
            m.ratio=.095
            bpy.ops.object.modifier_apply(modifier=m.name)
        bpy.context.view_layer.update()
        v=[o.matrix_world@p.co for p in o.data.vertices]
        lo,hi=[V([f(p[k] for p in v) for k in range(3)]) for f in (min,max)]
        center=(lo+hi)*.5
        r=hi.z-lo.z
        if name!='rock_07':center.z=lo.z+.04*r
        else:r=max(hi-lo)
        for p,q in zip(o.data.vertices,v):p.co=(q-center)/r
        o.matrix_world.identity()
        o.name={'grass_medium_01':'Grass','rock_07':'Stone','fern_02':'Fern'}[name]+str(i)
        keep.append(o)
 export('flora',keep)

def fir(name,low=False):
 bark,branches=[],[]
 for g in (bark,branches):g.extend([[],[],[]])
 def tube(pts,radii,sides):
    v,f,uv=bark
    for i,p in enumerate(pts):
        n=(pts[min(i+1,len(pts)-1)]-pts[max(i-1,0)]).normalized()
        x=n.cross(V((0,1,0))).normalized();y=n.cross(x)
        for j in range(sides+1):
            a=tau*j/sides
            v.append(p+(x*cos(a)+y*sin(a))*radii[i]);uv.append((j/sides,i*.67))
            t=len(v)-1
            if i and j:f.append((t-2-sides,t-1-sides,t,t-1))
 def frond(a,b,width):
    v,f,uv=branches
    i=len(v)
    v.extend([a-width,a+width,b+width,b-width])
    f.append((i,i+1,i+2,i+3))
    uv.extend([(.305,.216),(.647,.216),(.647,.602),(.305,.602)])
 def center(t):return V((.23*sin(t*4),.08*sin(t*11),13*t))
 tube([center(i/12) for i in range(13)],[.012+.236*(1-i/12)**1.15 for i in range(13)],6 if low else 10)
 for j in range(49 if low else 72):
    t=.168+.82*j/(49 if low else 72)
    h=j*2.399+rand(-.4,.4)
    d=V((sin(h),cos(h),0));w=V((-d.y,d.x,0));up=V((0,0,1))
    length=rand(2.62,4.0)*(1.02-t)**.56
    def stem(f):return center(t)+length*(d*f+up*((.51*t-.36)*f+.27*f*f*f)+w*(.08*sin(f*4)))
    if not low:tube([stem(f) for f in (0,.33,.75,1)],[.051*(1-t),.032*(1-t),.018*(1-t),.003],4)
    for k in range(3 if low else 8):
        p=stem(.14+.8*k/(3 if low else 8))
        scale=(.66+.38*sin(k*5)+rand(.08,.44))*(.63+.37*(1-t))*(1.75 if low else 1)
        side=1 if k%2 else -1
        vec=(d*.64+w*.54*side+up*rand(.04,.53)).normalized()
        axis=vec.cross(up).normalized()
        frond(p,p+vec*scale,axis*scale*.48)
        frond(p,p+vec*scale,(axis*.34+up*.84)*scale*.43)
 trunk=mesh(name+'Trunk',*bark)
 crown=mesh(name+'Crown',*branches)
 export(name,[trunk,crown])

def smooth(a,b,t):
 v=max(0,min(1,(t-a)/(b-a))); return v*v*(3-2*v)
def n(x,y,k):return N.noise((x/k,y/k,4.7),noise_basis='PERLIN_NEW')
def river(y):return 5*sin(y*.068)+8*sin(y*.031)+13*smooth(28,65,y)*sin(y*.052)
def bank(x,y):return abs(x-river(y))-(6.3+1.04*sin(y*.14)+1.9*n(x,y,6)+.45*n(x,y,1.15))
def ground(x,y):
 d=bank(x,y)
 plain=.21*d-.38+ .2*n(x,y,2)+.085*n(x,y,.6)+smooth(1,8,d)*(.68*n(x,y,6)+1.15*n(x,y,14))
 rise=max(0,d-10)
 plain+=rise*(.38+.27*n(x,y,15)+.22*n(x,y,7))
 return max(-2.3,plain)
def height(x,y):
 r=max(abs(x),abs(y))
 base=ground(x,y)
 if r<38:return base
 X=x+48*n(x,y,134)+9*n(x,y,24)
 Y=y+57*n(y,x,168)
 mountain=0
 # Overlapping ranges. A saddle remains visible along the stream axis.
 for px,py,h,w in [(-103,167,73,78),(93,125,64,80),(19,301,93,104),(-198,344,178,170),(236,428,164,193),(-51,569,233,188),(57,-217,104,139),(-142,-103,94,101),(186,-44,93,108),(-312,74,147,128)]:
    q=((X-px)/w)**2+((Y-py)/(.78*w))**2
    mountain=max(mountain,h*exp(-1.18*q))
 ridges=N.ridged_multi_fractal((X*.021,y*.012,2.91),.94,2.08,5,1.03,1.65,noise_basis='PERLIN_NEW')
 rough=(ridges-.94)*(.28*mountain+4)+4*n(x,y,13)+1.5*n(x,y,3)
 return base*(1-smooth(38,89,r))+(mountain+rough+5)*smooth(38,89,r)
def landscape():
 def axis(end):
    a=[0]
    while a[-1]<end:
        t=a[-1]
        a.append(t+(.38 if t<27 else .87 if t<62 else 2.35 if t<186 else 5.5))
    return a
 xx=axis(490);yy=axis(770)
 xx=[-t for t in xx[:0:-1]]+xx
 yy=[-t for t in axis(380)[:0:-1]]+yy
 v=[(x,y,height(x,y)) for y in yy for x in xx];l=len(xx)
 f=[(i,i+1,i+l+1,i+l) for i in range(len(v)-l) if (i+1)%l]
 ob=mesh('Qingxi',v,f)
 tree=BVHTree.FromPolygons(v,f)
 export('qingxi',[ob])
 print('VALLEY',len(v),len(f))
 groups={}
 def place(kind,x,y,size):
    pt,normal,idx,dist=tree.ray_cast(V((x,y,400)),V((0,0,-1)))
    if not pt:return
    if kind!='Stone0' and (pt.z<.08 or normal.z<.59):return
    groups.setdefault(kind,[]).append([round(x,3),round(pt.z,3),round(-y,3),round(size,3),round(rand(-pi,pi),3)])
 for i in range(890):
    x,y=rand(-66,66),rand(-45,115)
    d=bank(x,y)
    if d<3 or (d<10 and n(x,y,12)<.06):continue
    place('Pine' if x*x+y*y<33**2 else 'Ridge',x,y,rand(.43,1.19)*(1 if d>6 else .58))
 for i in range(5100):
    x,y=rand(-174,174),rand(-84,280)
    if max(abs(x),abs(y))<58 or height(x,y)>62 or n(x,y,39)<-.17:continue
    place('Ridge',x,y,rand(.31,.94))
 for i in range(1490):
    x,y=rand(-32,32),rand(-32,79)
    d=bank(x,y)
    if d<-3:continue
    s=rand(.12,.7) if d<4 else rand(.46,3.3)
    place('Stone0',x,y,s)
 for j in range(43):
    y=rand(-27,49);x=river(y)+rng.choice([-1,1])*rand(4,10)
    for i in range(7):place('Stone0',x+rand(-2,2),y+rand(-2,2),rand(.55,2.67))
 for i in range(1350):
    x,y=rand(-28,28),rand(-26,53)
    d=bank(x,y)
    if d<.3 or n(x,y,4)<-.06:continue
    if i%2==0:place(rng.choice(['Fern0','Fern3']),x,y,rand(.26,.8))
 for i in range(1130):
    x,y=rand(-26,26),rand(-23,41)
    if bank(x,y)<.75 or n(x,y,5)<-.24:continue
    size=rand(.13,.55)
    for j in range(9):
        xx=x+rand(-1,1);yy=y+rand(-1,1)
        place(rng.choice(['Grass2','Grass2','Grass4','Grass7']),xx,yy,size*rand(.68,1.24))
 print({k:len(v) for k,v in groups.items()})
 Path('valley/grove.json').write_text(json.dumps(groups,separators=(',',':')))
species()
fir('Pine')
fir('Ridge',True)
landscape()
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath("Qingxi.blend"),compress=True)
