// World metres. +z points offshore, +x follows the strand.
struct View {
  screen: vec4f, // width, height, seconds, pixel scale
  eye: vec4f,    // xyz, yaw
  air: vec4f,    // pitch, sun, cloud, wind
};
@group(0) @binding(0) var<uniform> v: View;
@group(0) @binding(1) var repeatSampler: sampler;
@group(0) @binding(2) var clearSky: texture_2d<f32>;
@group(0) @binding(3) var cloudSky: texture_2d<f32>;
@group(0) @binding(4) var sandMap: texture_2d<f32>;
@group(0) @binding(5) var stoneMap: texture_2d<f32>;
@group(0) @binding(6) var detailMap: texture_2d<f32>;
const PI=3.14159265;
fn sat(x:f32)->f32{return clamp(x,0.,1.);}
fn hash(p:vec2f)->f32 {
 let a=fract(vec3f(p.xyx)*vec3f(.1031,.1030,.0973));
 let b=a+dot(a,a.yzx+33.33);
 return fract((b.x+b.y)*b.z);
}
fn detail(p:vec2f,l:f32)->vec3f{return textureSampleLevel(detailMap,repeatSampler,p,l).rgb;}
fn sunDir()->vec3f{
 let el=mix(-.06,.17,v.air.y);
 return vec3f(.33*cos(el),sin(el),.944*cos(el));
}
fn sky(rd:vec3f)->vec3f{
 let sun=sunDir();
 let az=atan2(rd.x,rd.z)-atan2(sun.x,sun.z);
 let el=asin(clamp(rd.y,-1.,1.));
 let u=az/(2.*PI)+.600;
 let h=clamp(1.-(el-asin(sun.y)+.105)*2./PI,.002,.998);
 let fair=textureSampleLevel(clearSky,repeatSampler,vec2f(u,h),0.).rgb;
 let over=textureSampleLevel(cloudSky,repeatSampler,vec2f(u+.00012*v.screen.z,clamp(h-.021,.002,.998)),0.).rgb;
 var col=mix(fair,over,smoothstep(.04,.76,v.air.z));
 let dusk=1.-smoothstep(.0,.57,v.air.y);
 let gray=vec3f(dot(over,vec3f(.24,.58,.18))*.68+.22);
 col=mix(col*vec3f(1.10,.95,.80),gray*vec3f(.94,.98,1.),smoothstep(.63,1.,v.air.z));
 col=mix(col,col*vec3f(.66,.57,.74),dusk);
 let sep=length(rd-sun);
 let direct=(1.-smoothstep(.38,.94,v.air.z))*smoothstep(-.04,.01,sun.y);
 return col+direct*(vec3f(.26,.135,.035)*exp(-sep*10.)+vec3f(.58,.54,.39)*(1.-smoothstep(.004,.0065,sep)));
}
fn shore(x:f32)->f32{return .68*sin(x*.13)+1.2*sin(x*.048)+.28*sin(x*.60);}
fn ground(p:vec2f)->f32{
 let z=p.y-shore(p.x);
 return -.073*z+.018*sin(p.x*1.2+z*.73)+smoothstep(6.,32.,-z)*(.7+.42*sin(p.x*.23-z*.24));
}
fn front(x:f32,t:f32)->f32 {
 return shore(x)-.6-(2.3+v.air.w)*sin(t*.64+.32*sin(x*.31)+x*.037)-.30*sin(x*2.3+t*.42)-.12*sin(x*5.7-t*.4)-.045*sin(13.4*x+t*.91)-.024*sin(x*25.3-t*.87);
}
fn phase(p:vec2f,t:f32)->f32{
 return p.y*.81+p.x*.115+t*(1.05+.3*v.air.w)+.76*sin(.27*p.x+.085*p.y+t*.085)+.36*sin(.71*p.x-.11*p.y);
}
fn sea(p:vec2f,t:f32)->f32 {
 let z=p.y-shore(p.x);
 let a=phase(p,t);
 let s=.5+.5*sin(a);
 let swell=(s*s*s-.27)*(.55+.78*v.air.w)*(.82+.18*sin(.35*a-.15*p.x));
 let chop=.088*sin(p.y*2.5-p.x*.92+t*1.7)+.065*sin(p.x*1.43+p.y*.75+t*1.12);
 let offshore=(swell+chop)*smoothstep(-1.,6.,z);
 let depth=.016+.035*smoothstep(0.,4.,p.y-front(p.x,t));
 return max(offshore,ground(p)+depth);
}
fn surface(p:vec2f,t:f32)->f32{
 return select(ground(p),sea(p,t),p.y>front(p.x,t));
}
fn cameraRay(pixel:vec2f)->vec3f{
 let uv=(vec2f(pixel.x,v.screen.y-pixel.y)*2.-v.screen.xy)/v.screen.y;
 let yaw=v.eye.w; let pitch=v.air.x;
 let f=vec3f(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
 let r=vec3f(cos(yaw),0.,-sin(yaw));
 return normalize(f+(uv.x*r+uv.y*cross(f,r))*.62);
}
fn trace(ro:vec3f,rd:vec3f,t:f32)->f32 {
 var d=.025; var prev=d;
 for(var i=0;i<78;i++){
  let p=ro+rd*d;
  let gap=p.y-surface(p.xz,t);
  if(gap<=.001+d*.00013){
   var lo=prev;var hi=d;
   for(var j=0;j<4;j++){let m=(lo+hi)*.5;let q=ro+rd*m;if(q.y>surface(q.xz,t)){lo=m;}else{hi=m;}}
   return .5*(hi+lo);
  }
  prev=d;
  let slope=mix(.39,.13,smoothstep(38.,130.,d));
  d+=max(.026+d*.0006,gap/max(.055,-rd.y+slope));
  if(d>230. || (rd.y>.12 && p.y>3. && rd.z>0.)){break;}
 }
 // At grazing angles continue to the distant ocean or the inland beach plane.
 let ocean=-ro.y/min(-.00001,rd.y);
 let denom=rd.y+.073*rd.z;
 let land=-(ro.y+.073*ro.z)/min(-.00001,denom);
 if(denom<0. && ro.z+rd.z*land<0. && land>0.){return land;}
 if(rd.y<0. && ro.z+rd.z*ocean>0.){return ocean;}
 return 1e6;
}
fn rockSeed(cell:f32,j:f32)->vec4f{
 let id=vec2f(cell,j);
 let group=hash(vec2f(cell,21.));
 let size=(.24+.9*hash(id+14.))*select(.52,1.,j<1.)*(.65+.52*group);
 return vec4f(cell*10.+2.7+(hash(id+18.)-.5)*4.6,1.7+7.8*group+(hash(id+7.)-.5)*4.8,size,hash(id+8.)*6.);
}
fn rockEffects(p:vec2f)->vec2f{
 var shadow=0.;var wake=0.;
 let cell=floor(p.x/10.);
 for(var c=-1;c<=1;c++){for(var j=0;j<3;j++){
  let r=rockSeed(cell+f32(c),f32(j));
  let delta=p-r.xy;let sun=sunDir().xz;
  let along=dot(delta,-sun);let side=abs(delta.x*sun.y-delta.y*sun.x);
  shadow=max(shadow,(1.-smoothstep(.25,1.2,side/r.z))*(1.-smoothstep(.25,5.,along/r.z))*smoothstep(-1.1,0.,along/r.z));
  wake=max(wake,exp(-abs(length(delta*vec2f(.83,1.15))-r.z)*4.)*smoothstep(-2.,1.,-delta.y/r.z));
 }}
 return vec2f(shadow,wake);
}
fn headland(rd:vec3f,col:vec3f)->vec3f {
 let a=atan2(rd.x,rd.z);let inland=.5-.5*cos(a);
 let hills=detail(vec2f(a*.68,.37),2.).g;
 let silhouette=pow(inland,1.95)*(.13+.055*sin(a*7.)+.042*sin(a*16.)+.076*hills)
   +pow(inland,1.4)*(.004*sin(a*98.)+.002*sin(a*209.));
 let h=rd.y;
 let ridge=vec3f(.49,.46,.45)+.085*(detail(vec2f(a*2.7,h*7.3),2.).g-.5);
 return mix(col,ridge*mix(.70,1.,v.air.y),smoothstep(-.0007,.0013,silhouette-h)*smoothstep(.05,.29,inland));
}
struct Output{ @location(0) color:vec4f, @builtin(frag_depth) depth:f32 };
@vertex fn fullscreen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f{
 let xy=vec2f(f32((i<<1u)&2u),f32(i&2u));return vec4f(xy*2.-1.,0.,1.);
}
@fragment fn landscape(@builtin(position) frag:vec4f)->Output{
 let rd=cameraRay(frag.xy);let t=v.screen.z;
 let d=trace(v.eye.xyz,rd,t);
 if(d>=1e5){return Output(vec4f(headland(rd,sky(rd)),1.),1.);}
 let pos=v.eye.xyz+rd*d;let p=pos.xz;let z=p.y-shore(p.x);
 let lod=max(0.,log2(max(.001,d*d*.00040/v.eye.y+d*.001)*52.));
 let n=detail(p*.079,lod*.65);let grit=detail(p*.63,lod+.5);
 let a=phase(p,t);let run=p.y-front(p.x,t);
 // Sample recent run-up in world space. Exposed grains drain after the last inundation.
 var wet=0.;
 for(var lag=0;lag<9;lag++){
  let age=f32(lag)*.8;
  wet=max(wet,exp(-age*.14)*smoothstep(-.30,.35,p.y-front(p.x,t-age)));
 }
 wet=max(wet,.42*smoothstep(-4.2,-1.8,z+.4*n.g));
 let effects=rockEffects(p);let sun=sunDir();
 let cover=1.-smoothstep(.54,1.,v.air.z);
 let daylight=.55+.45*v.air.y;
 let shadow=1.-effects.x*.50*cover;
 let scan=textureSampleLevel(sandMap,repeatSampler,p*.37+vec2f(.13*n.g,.09*n.g),lod).rgb;
 let ripple=sin(p.y*47.+p.x*13.+7.*n.g+3.*sin(p.x*2.6+p.y*.86));
 var sand=scan*vec3f(1.08,.87,.72)*(.82+.21*n.g+.075*ripple*exp(-lod));
 sand=mix(sand,sand*vec3f(.45,.42,.42),wet)*shadow*daylight;
 let e=clamp(d*.0018,.018,1.1);
 var norm=normalize(vec3f(surface(p-vec2f(e,0.),t)-surface(p+vec2f(e,0.),t),2.*e,surface(p-vec2f(0.,e),t)-surface(p+vec2f(0.,e),t)));
 let drift=vec2f(t*.047,-t*.062);
 let surf1=detail(p*vec2f(.40,.83)+drift,lod);
 let surf2=detail(p*vec2f(.78,1.7)-drift*.76,lod+.1);
 let rough=(.19+.27*v.air.w)*mix(.20,1.,smoothstep(0.,6.,z));
 norm=normalize(norm+vec3f((surf1.g-.5)*rough,0.,(surf2.g-.5)*rough*1.8));
 let refl=reflect(rd,norm);let reflected=sky(normalize(vec3f(refl.x,max(.008,refl.y),refl.z)));
 let facing=sat(dot(-rd,norm));let fres=.055+.87*pow(1.-facing,4.);
 let glitter=pow(sat(dot(sun,refl)),mix(1950.,490.,v.air.w))*(.6+surf1.g)*cover*shadow;
 let cloudShade=mix(1.,.69+.48*detail(p*.014+drift*.35,1.).g,v.air.z);
 var col=sand;
 if(run>0.){
  let depth=max(.0,pos.y-ground(p));
  let trans=exp(-depth*1.42);
  let crest=smoothstep(.65,.99,.5+.5*sin(a));
  let body=mix(vec3f(.082,.184,.205),vec3f(.13,.32,.29),crest*cover);
  let caustic=pow(1.-surf1.r,8.)*smoothstep(.01,.24,depth)*exp(-depth*1.4)*shadow*cover;
  let water=mix(body*daylight,sand+caustic*vec3f(.24,.22,.14),trans);
  col=mix(water,reflected,fres*.87+.08)+glitter*vec3f(1.08,.76,.41);
  let shoreFoam=exp(-run*.47)*(.52+.45*smoothstep(-1.,1.,sin(t*.64)));
  let broken=smoothstep(3.,7.,z)*(1.-smoothstep(13.,32.,z));
  let breaker=broken*smoothstep(.16,.98,sin(a+.64)+.55*(surf1.g-.5))*(.64+.32*v.air.w);
  let wake=effects.y*.74;
  let holes=detail(p*.155+vec2f(surf2.g*.094,t*.018)+.025*sin(a),lod*.77);
  let foamField=max(max(shoreFoam,breaker),wake);
  let thickness=foamField*(.6+.95*holes.g)-.38-.95*holes.r-.42*surf2.r;
  let threads=(1.-smoothstep(.025,.24,holes.r))*(1.-smoothstep(.53,.78,surf2.g));
  let lace=smoothstep(-.06,.07,thickness)*(.48+.42*threads)+threads*.23*smoothstep(.24,.65,foamField);
  let rim=(1.-smoothstep(.015,.15,run))*(.34+.39*grit.g);
  let white=vec3f(.91,.875,.80)*(.68+.3*holes.g+.08*grit.g)*mix(.82,1.,shadow)*daylight;
  col=mix(col,white,max(rim,lace)*exp(-d*.0015));
 }else{
  let sheen=wet*(.34+.57*pow(1.-sat(-rd.y),3.))*(.61+.52*n.g);
  col=mix(sand,sky(reflect(rd,normalize(vec3f(.007*ripple,1.,.055)))),sheen*shadow);
  let stranded=exp(-abs(z+3.05+.47*sin(p.x*2.)+n.g)*4.)*(1.-smoothstep(.08,.27,grit.r))*smoothstep(.48,.70,n.g);
  col=mix(col,vec3f(.71,.66,.55),stranded*.8);
 }
 col*=cloudShade;
 let haze=1.-exp(-d*.0032);col=mix(col,sky(vec3f(rd.x,.008,rd.z))*.86,haze*.87);
 return Output(vec4f(clamp(col,vec3f(0.),vec3f(1.)),1.),d/(1.+d));
}
struct RockVertex {
 @builtin(position) clip:vec4f,
 @location(0) world:vec3f,
 @location(1) local:vec3f,
 @location(2) info:vec3f,
};
@vertex fn scatter(@location(0) unit:vec3f,@builtin(instance_index) id:u32)->RockVertex{
 let group=f32(id/3u)+floor(v.eye.x/10.)-11.;
 var r=rockSeed(group,f32(id%3u));
 let small=id>=69u;
 var shell=0.;
 if(small){
  let i=id-69u;
  let cell=vec2f(floor(v.eye.x/2.)+f32(i%27u)-13.,f32(i/27u)-5.);
  r=vec4f((cell+vec2f(hash(cell),hash(cell+5.)))*2.,.026+.081*pow(hash(cell+16.),3.),hash(cell+9.)*6.);
  r.y+=shore(r.x);
  shell=select(0.,1.,hash(cell+27.)>.76);
 }
 let cs=cos(r.w);let sn=sin(r.w);
 let rough=1.+.095*sin(dot(unit,vec3f(7.,4.,6.))+r.w)+.052*cos(unit.x*11.+unit.z*7.-r.w);
 let block=sign(unit)*pow(abs(unit),vec3f(.77))*rough;
 let local=vec3f(block.x*1.33+block.y*.19,block.y*(.56+.19*cs),block.z*.85)*r.z;
 let pos=vec3f(r.x+cs*local.x-sn*local.z,ground(r.xy)+local.y+.12*r.z,r.y+sn*local.x+cs*local.z);
 let dp=pos-v.eye.xyz;let yaw=v.eye.w;let pitch=v.air.x;
 let f=vec3f(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
 let right=vec3f(cos(yaw),0.,-sin(yaw));let w=dot(dp,f);
 return RockVertex(vec4f(dot(dp,right)*v.screen.y/v.screen.x/.62,dot(dp,cross(f,right))/.62,w-.02,w),pos,local/r.z,vec3f(r.w,r.z,shell));
}
@fragment fn rock(input:RockVertex)->Output{
 let p=input.world;let loc=input.local;
 let face=normalize(cross(dpdy(p),dpdx(p)));let rd=normalize(p-v.eye.xyz);
 let normal=select(face,-face,dot(face,rd)>0.);
 let tex=textureSample(stoneMap,repeatSampler,loc.xz*.52+loc.y*vec2f(.18,.61)+input.info.x).rgb;
 let dirt=detail(p.xz*.42+loc.y*.2,0.);
 let wind=v.air.w;let inundation=sea(p.xz,v.screen.z)-p.y;
 // The depth buffer handles submersion. Damp stone extends above each crest.
 let wet=smoothstep(-.45,.06,inundation+.13*(dirt.g-.5));
 let direct=sat(dot(normal,sunDir()));
 var color=tex*vec3f(.89,.79,.66)*(.69+.55*direct)*mix(1.,.38,wet);
 let weed=wet*smoothstep(.46,.72,dirt.g)*(1.-direct*.44);
 color=mix(color,color*vec3f(.65,.85,.47),weed);
 let barnacles=wet*(1.-smoothstep(.02,.14,dirt.r))*smoothstep(.55,.64,dirt.g);
 color+=barnacles*vec3f(.16,.14,.12);
 color+=wet*pow(sat(dot(reflect(rd,normal),sunDir())),30.)*vec3f(.65,.52,.34);
 let sheen=pow(1.-sat(dot(-rd,normal)),3.)*wet;
 color=mix(color,sky(reflect(rd,normal)),sheen*.46);
 if(input.info.z>.5){color=vec3f(.76,.66,.54)*(.8+.12*cos(atan2(loc.x,loc.z)*23.))*(.72+.3*direct);}
 let d=distance(p,v.eye.xyz);
 return Output(vec4f(mix(color*(.68+.32*v.air.y),sky(rd)*.8,1.-exp(-d*.003)),1.),d/(1.+d));
}

// Each emitter follows a shoaling wave. Short-lived spray moves downwind from
// its crest and falls back under gravity before the next emission.
struct SprayVertex {
 @builtin(position) clip:vec4f,
 @location(0) uv:vec2f,
 @location(1) mist:vec3f,
 @location(2) world:vec3f,
};
@vertex fn spindrift(@builtin(vertex_index) vertex:u32,@builtin(instance_index) id:u32)->SprayVertex{
 let corner=array<vec2f,6>(vec2f(-1.,-1.),vec2f(1.,-1.),vec2f(-1.,1.),vec2f(-1.,1.),vec2f(1.,-1.),vec2f(1.,1.))[vertex];
 let cell=floor(v.eye.x*.9)+f32(id%96u)-48.;
 let lane=f32(id/96u);let seed=hash(vec2f(cell,lane));
 let t=v.screen.z;let wind=v.air.w;let speed=1.05+.3*wind;
 let age=fract(t*(.74+.28*seed)+seed);
 let x=(cell+seed)/.9;let t0=t-age/(.74+.28*seed);
 let crestPhase=1.57+2.*PI*(floor((t0*speed+4.)/(2.*PI))+lane);
 var z=(crestPhase-x*.115-t0*speed)/.81;
 for(var k=0;k<3;k++){z+=(crestPhase-phase(vec2f(x,z),t0))/.81;}
 let p=vec2f(x,z);
 let r=(.16+.24*wind)*(.4+.9*age);
 let center=vec3f(x+age*wind*.85,sea(p,t0)+.06+age*(1.2+wind)-age*age*1.95,z-age*.55);
 let yaw=v.eye.w;let pitch=v.air.x;
 let f=vec3f(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
 let right=vec3f(cos(yaw),0.,-sin(yaw));let up=cross(f,right);
 let world=center+r*(right*corner.x+up*corner.y*.65);
 let dp=world-v.eye.xyz;let w=dot(dp,f);
 let opacity=sin(PI*age)*smoothstep(3.,8.,z)*(1.-smoothstep(16.,29.,z))*(.14+.63*wind*wind);
 return SprayVertex(vec4f(dot(dp,right)*v.screen.y/v.screen.x/.62,dot(dp,up)/.62,w-.02,w),corner,vec3f(seed,age,opacity),world);
}
@fragment fn droplets(input:SprayVertex)->Output{
 let grain=detail(input.uv*.25+input.mist.xy,1.);
 let feather=sat(1.-dot(input.uv,input.uv));
 let opacity=input.mist.z*feather*feather*smoothstep(.20,.71,grain.g);
 let d=distance(input.world,v.eye.xyz);
 return Output(vec4f(vec3f(.91,.87,.77)*(.66+.34*v.air.y),opacity),d/(1.+d));
}
