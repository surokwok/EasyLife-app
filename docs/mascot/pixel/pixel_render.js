window.PXU=1.5;
// превращает векторного геккона в квадратики размером c
function PX(svg,c,outline){
const buf=new Map();const key=(x,y)=>(y+4000)*10000+(x+4000);
const set=(x,y,col)=>buf.set(key(x,y),col);
const mul=(m,n)=>[m[0]*n[0]+m[2]*n[1],m[1]*n[0]+m[3]*n[1],m[0]*n[2]+m[2]*n[3],m[1]*n[2]+m[3]*n[3],m[0]*n[4]+m[2]*n[5]+m[4],m[1]*n[4]+m[3]*n[5]+m[5]];
const ap=(m,x,y)=>[m[0]*x+m[2]*y+m[4],m[1]*x+m[3]*y+m[5]];
function fill(pts,col){let y0=1e9,y1=-1e9;pts.forEach(p=>{y0=Math.min(y0,p[1]);y1=Math.max(y1,p[1]);});
 for(let j=Math.floor(y0/c);j<=Math.floor(y1/c);j++){const Y=(j+.5)*c,xs=[];for(let i=0;i<pts.length;i++){const a=pts[i],b=pts[(i+1)%pts.length];if((a[1]<=Y)!==(b[1]<=Y))xs.push(a[0]+(Y-a[1])/(b[1]-a[1])*(b[0]-a[0]));}
 xs.sort((a,b)=>a-b);for(let k=0;k+1<xs.length;k+=2)for(let i=Math.ceil(xs[k]/c-.5);i<=Math.floor(xs[k+1]/c-.5);i++)set(i,j,col);}}
function seg(a,b,w,col){const R=Math.max(w/2,c*.52),dx=b[0]-a[0],dy=b[1]-a[1],L=dx*dx+dy*dy||1e-9;
 for(let j=Math.floor((Math.min(a[1],b[1])-R)/c);j<=Math.floor((Math.max(a[1],b[1])+R)/c);j++)for(let i=Math.floor((Math.min(a[0],b[0])-R)/c);i<=Math.floor((Math.max(a[0],b[0])+R)/c);i++){
 const X=(i+.5)*c,Y=(j+.5)*c;let t=((X-a[0])*dx+(Y-a[1])*dy)/L;t=Math.max(0,Math.min(1,t));if(Math.hypot(X-a[0]-t*dx,Y-a[1]-t*dy)<=R)set(i,j,col);}}
function ell(cx,cy,rx,ry,ang,col){if(Math.min(rx,ry)>=3){cx=(Math.floor(cx/c)+.5)*c;cy=(Math.floor(cy/c)+.5)*c;}
 rx=Math.max(rx,c*.72);ry=Math.max(ry,c*.72);const R=Math.max(rx,ry),co=Math.cos(ang),si=Math.sin(ang);
 for(let j=Math.floor((cy-R)/c);j<=Math.floor((cy+R)/c);j++)for(let i=Math.floor((cx-R)/c);i<=Math.floor((cx+R)/c);i++){const X=(i+.5)*c-cx,Y=(j+.5)*c-cy,u=X*co+Y*si,v=-X*si+Y*co;if(u*u/(rx*rx)+v*v/(ry*ry)<=1.04)set(i,j,col);}}
function path(d,m){const tk=d.match(/[MLQZmlqz]|-?\d*\.?\d+(?:e-?\d+)?/g)||[];const subs=[];let cur=null,x=0,y=0,cmd='',i=0,closed=false;const n=()=>+tk[i++];
 while(i<tk.length){if(/[a-z]/i.test(tk[i]))cmd=tk[i++];if(cmd==='Z'||cmd==='z'){closed=true;continue;}const rel=cmd>='a',bx=rel?x:0,by=rel?y:0,C=cmd.toUpperCase();
 if(C==='M'){x=bx+n();y=by+n();cur=[ap(m,x,y)];subs.push(cur);cmd=rel?'l':'L';}else if(C==='L'){x=bx+n();y=by+n();cur.push(ap(m,x,y));}
 else{const qx=bx+n(),qy=by+n(),ex=bx+n(),ey=by+n();for(let k=1;k<=6;k++){const t=k/6,u=1-t;cur.push(ap(m,u*u*x+2*u*t*qx+t*t*ex,u*u*y+2*u*t*qy+t*t*ey));}x=ex;y=ey;}}
 return {subs,closed};}
const stack=[[1,0,0,1,0,0]];const re=/<(\/?)(g|circle|ellipse|line|path)\b([^>]*?)(\/?)>/g;let t;
while((t=re.exec(svg))){const [,end,tag,at]=t;if(end){if(tag==='g')stack.pop();continue;}
 const A={};at.replace(/([\w-]+)="([^"]*)"/g,(_,k,v)=>{A[k]=v;});let m=stack[stack.length-1];
 if(tag==='g'){(A.transform||'').replace(/(\w+)\(([^)]*)\)/g,(_,f,a)=>{const v=a.trim().split(/[ ,]+/).map(Number);let n;
   if(f==='translate')n=[1,0,0,1,v[0],v[1]||0];else if(f==='scale')n=[v[0],0,0,v.length>1?v[1]:v[0],0,0];else{const q=v[0]*Math.PI/180;n=[Math.cos(q),Math.sin(q),-Math.sin(q),Math.cos(q),0,0];}m=mul(m,n);});stack.push(m);continue;}
 const k=Math.hypot(m[0],m[1]),ang=Math.atan2(m[1],m[0]),F=A.fill===undefined?'#000':A.fill,S=A.stroke,w=+(A['stroke-width']||1)*k;
 if(tag==='circle'||tag==='ellipse'){const p=ap(m,+(A.cx||0),+(A.cy||0)),rx=+(A.r||A.rx)*k,ry=+(A.r||A.ry)*k;if(S&&F!=='none')ell(p[0],p[1],rx+w/2,ry+w/2,ang,S);if(F!=='none')ell(p[0],p[1],rx,ry,ang,F);}
 else if(tag==='line')seg(ap(m,+A.x1,+A.y1),ap(m,+A.x2,+A.y2),w,S);
 else{const P=path(A.d,m);if(F!=='none')P.subs.forEach(s=>fill(s,F));if(S&&S!==F)P.subs.forEach(s=>{for(let i=0;i+1<s.length;i++)seg(s[i],s[i+1],w,S);});}}
const L='#C8F53C';
if(outline&&buf.size){const has=(x,y)=>buf.has(key(x,y));const cells=[...buf.keys()].map(v=>[v%10000-4000,Math.floor(v/10000)-4000]);
 const add=[];cells.forEach(([x,y])=>{if(buf.get(key(x,y))===L){
   if((!has(x+1,y)||!has(x,y+1))&&has(x-1,y)&&has(x,y-1))add.push([x,y,'#9FCB1E']);
   else if(!has(x-2,y-2)&&has(x-1,y-1)&&has(x+1,y+1)&&has(x,y+1)&&has(x+1,y)&&has(x-1,y)&&has(x,y-1))add.push([x,y,'#E2FF8C']);}});
 const edge=[];cells.forEach(([x,y])=>{[[1,0],[-1,0],[0,1],[0,-1]].forEach(([a,b])=>{if(!has(x+a,y+b))edge.push([x+a,y+b]);});});
 add.forEach(([x,y,col])=>set(x,y,col));edge.forEach(([x,y])=>set(x,y,'#16220A'));}
const rows=new Map();[...buf.keys()].sort((a,b)=>a-b).forEach(v=>{const col=buf.get(v);let r=rows.get(col);if(!r)rows.set(col,r=[]);const l=r[r.length-1];if(l&&l[0]+l[1]===v)l[1]++;else r.push([v,1]);});
let out='';const f=v=>+v.toFixed(2);rows.forEach((runs,col)=>{let d='';runs.forEach(([v,n])=>{d+=`M${f((v%10000-4000)*c)} ${f((Math.floor(v/10000)-4000)*c)}h${f(n*c)}v${f(c)}h${f(-n*c)}z`;});out+=`<path fill="${col}" d="${d}" shape-rendering="crispEdges"/>`;});
return out;}
