from pathlib import Path
Path("valley/assets").mkdir(exist_ok=True,parents=True)
exec(Path('wild.py').read_text().split('def species():')[0])
# A hundred blades splay out of a tussock with curved tips.
v=[];f=[];uv=[]
for i in range(83):
 a=i*2.399
 t=(i/83)**.64
 d=V((cos(a),sin(a),0))
 w=V((-d.y,d.x,rand(-.4,.4)))
 origin=d*.245*t
 h=rand(.53,1.13)*(1-.46*t)
 width=rand(.006,.017)
 for k in range(4):
    p=k/3
    c=origin+V((0,0,h*p-.21*t*p**3-.07))+d*(.07+.35*t)*p**1.68
    r=w*width*(1-.995*p*p)
    n=len(v)
    v.extend([c-r,c+r]); uv.extend([(.3,p),(.7,p)])
    if k:f.append((n-2,n-1,n+1,n))
ob=mesh("Tussock",v,f,uv)
export('sedge',[ob])
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath('sedge.blend'),compress=True)
