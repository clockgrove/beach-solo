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
@group(0) @binding(7) var foamMap: texture_2d<f32>;
@group(0) @binding(8) var dampMap: texture_2d<f32>;
@group(0) @binding(9) var brokenSky: texture_2d<f32>;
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
 // Clouds attenuate direct light, while the upper hemisphere retains blue skylight.
 let broken=textureSampleLevel(brokenSky,repeatSampler,vec2f(u+.007+.000035*v.screen.z,clamp(h-.023,.002,.998)),0.).rgb;
 let cloudAmount=smoothstep(.46,.94,v.air.z);
 let cloudLuma=dot(over,vec3f(.24,.58,.18));
 let cloudContrast=clamp((cloudLuma-.48)*1.52+.48,.025,1.);
 var col=mix(mix(fair,broken,smoothstep(.015,.44,v.air.z)),over*(cloudContrast/max(.02,cloudLuma)),cloudAmount);
 let dusk=1.-smoothstep(.0,.57,v.air.y);
 let gray=vec3f(dot(over,vec3f(.24,.58,.18))*.68+.22);
 let solarHaze=exp(-length(rd-sun)*2.4);
 let warm=vec3f(1.12,.91,.69);
 let cool=vec3f(.82,.94,1.06);
 let skyTint=mix(cool,warm,clamp(.24+solarHaze*.9-el*.18,0.,1.));
 col=mix(col*skyTint,gray*vec3f(.94,.98,1.),smoothstep(.63,1.,v.air.z));
 col=mix(col,col*vec3f(.66,.57,.74),dusk);
 let sep=length(rd-sun);
 let direct=(1.-smoothstep(.38,.94,v.air.z))*smoothstep(-.04,.01,sun.y);
 return col+direct*(vec3f(.24,.105,.018)*exp(-sep*17.)+vec3f(.58,.54,.39)*(1.-smoothstep(.004,.0065,sep)));
}
fn shore(x:f32)->f32{return .68*sin(x*.13)+1.2*sin(x*.048)+.28*sin(x*.60);}
fn bed(p:vec2f,z:f32)->f32{
 return -.073*z+.018*sin(p.x*1.2+z*.73)+smoothstep(6.,32.,-z)*(.7+.42*sin(p.x*.23-z*.24));
}
fn ground(p:vec2f)->f32{return bed(p,p.y-shore(p.x));}
fn speed()->f32{return .82+.21*v.air.w;}
fn phase(p:vec2f,t:f32)->f32{
 let coastZ=shore(p.x);
 let z=p.y-coastZ;
 let offshore=smoothstep(1.,13.,z);
 // Refraction turns the crest toward the shoreline. Short alongshore
 // undulations subside before they can become metre-wide swash spikes.
 let broad=sin(.27*p.x+.085*p.y+t*.085);
 let shortWave=sin(.71*p.x-.11*p.y);
 return p.y*.81+p.x*.115+t*speed()-(1.-offshore)*.45*coastZ
      +mix(.24,.76,offshore)*broad+mix(.085,.36,offshore)*shortWave;
}
// The breaker reaches the bed first. Its bore runs on up the slope, peaks a
// little later, then spreads and returns more slowly under gravity.
fn washPhase(x:f32,coastZ:f32,t:f32)->f32{
 return phase(vec2f(x,coastZ),t-1.5);
}
fn runup(x:f32,coastZ:f32,t:f32)->f32{
 let a=washPhase(x,coastZ,t);
 let group=.86+.14*sin(.43*a-.09*x);
 let pulse=sin(a)-.16*sin(2.*a);
 let fingers=.24*sin(x*2.3+t*.42)+.11*sin(x*5.7-t*.4)+.045*sin(13.4*x+t*.91)+.024*sin(x*25.3-t*.87);
 return coastZ-.68-(2.38+v.air.w)*group*pulse-fingers;
}
fn front(x:f32,t:f32)->f32{return runup(x,shore(x),t);}
fn ocean(p:vec2f,z:f32,t:f32)->f32{
 let a=phase(p,t);
 let shoal=smoothstep(1.,5.,z)*(1.-smoothstep(14.,38.,z));
 let steepPhase=a-(.19+.51*shoal)*(1.-sin(a));
 let s=.5+.5*sin(steepPhase);
 let swell=(s*s*s-.27)*(.55+.78*v.air.w)*(.77+.23*sin(.35*a-.15*p.x))*clamp(.28+.064*z,.26,1.);
 let crossSea=.11*sin(.72*p.y-.48*p.x+t*.88+.53*sin(.18*p.x));
 let chop=(.068*sin(p.y*2.5-p.x*.92+t*1.7)+.053*sin(p.x*1.43+p.y*.75+t*1.12))*(.52+v.air.w);
 return (swell+chop+crossSea)*smoothstep(-1.,6.,z);
}
fn surface(p:vec2f,t:f32)->f32{
 let coastZ=shore(p.x);let z=p.y-coastZ;
 if(z>9.){return ocean(p,z,t);}
 let floorHeight=bed(p,z);
 if(z< -4.6){return floorHeight;}
 let run=p.y-runup(p.x,coastZ,t);
 if(run<=0.){return floorHeight;}
 let sheet=.008+.040*smoothstep(0.,3.8,run);
 let crestDepth=ocean(p,z,t)-floorHeight;
 let join=max(0.,.10-abs(crestDepth-sheet));
 let depth=max(sheet,crestDepth)+2.5*join*join;
 return floorHeight+depth*smoothstep(0.,.92,run);
}
fn cameraRay(pixel:vec2f)->vec3f{
 let uv=(vec2f(pixel.x,v.screen.y-pixel.y)*2.-v.screen.xy)/v.screen.y;
 let yaw=v.eye.w; let pitch=v.air.x;
 let f=vec3f(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
 let r=vec3f(cos(yaw),0.,-sin(yaw));
 return normalize(f+(uv.x*r+uv.y*cross(f,r))*.62);
}
fn projectWorld(world:vec3f)->vec4f{
 let dp=world-v.eye.xyz;
 let yaw=v.eye.w;let pitch=v.air.x;
 let f=vec3f(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
 let right=vec3f(cos(yaw),0.,-sin(yaw));
 let w=dot(dp,f);
 return vec4f(dot(dp,right)*v.screen.y/v.screen.x/.62,dot(dp,cross(f,right))/.62,w-.02,w);
}
fn rockSeed(cell:f32,j:f32)->vec4f{
 let id=vec2f(cell,j);
 let group=hash(vec2f(cell,21.));
 let size=(.24+.9*hash(id+14.))*select(.52,1.,j<1.)*(.65+.52*group);
 return vec4f(cell*10.+2.7+(hash(id+18.)-.5)*4.6,1.7+7.8*group+(hash(id+7.)-.5)*4.8,size,hash(id+8.)*6.);
}
fn pebbleSeed(cell:vec2f)->vec4f{
 let xy=(cell+vec2f(hash(cell),hash(cell+5.)))*2.;
 return vec4f(xy.x,xy.y+shore(xy.x),.026+.081*pow(hash(cell+16.),3.),hash(cell+9.)*6.);
}
fn grainShadow(p:vec2f)->f32{
 var occlusion=0.;
 let cell=floor(vec2f(p.x,p.y-shore(p.x))*.5);
 // Project the small rounded stones onto the strand along the incident ray.
 for(var j=-1;j<=1;j++){for(var k=-1;k<=1;k++){
  let r=pebbleSeed(cell+vec2f(f32(k),f32(j)));
  let delta=p-r.xy;
  let along=dot(delta,-sunDir().xz);
  let side=abs(delta.x*sunDir().z-delta.y*sunDir().x);
  let penumbra=1.-smoothstep(.54,1.5,side/r.z);
  let tail=1.-smoothstep(.30,clamp(.43/max(.065,sunDir().y),2.,6.),along/r.z);
  occlusion=max(occlusion,penumbra*tail*smoothstep(-1.,0.,along/r.z));
 }}
 return occlusion;
}
// The last two channels map foam and refracted light around the rock.
fn rockEffects(p:vec2f)->vec4f{
 var shadow=0.;var wake=0.;var flow=vec2f(0.);
 let cell=floor(p.x/10.);
 for(var c=-1;c<=1;c++){for(var j=0;j<3;j++){
  let r=rockSeed(cell+f32(c),f32(j));
  let delta=p-r.xy;let sun=sunDir().xz;
  let along=dot(delta,-sun);let side=abs(delta.x*sun.y-delta.y*sun.x);
  shadow=max(shadow,(1.-smoothstep(.25,1.2,side/r.z))*(1.-smoothstep(.25,5.,along/r.z))*smoothstep(-1.1,0.,along/r.z));
  let radial=delta*vec2f(.85,1.05);
  let r2=max(dot(radial,radial),r.z*r.z);
  let bend=r.z*r.z/r2*(1.-smoothstep(2.,5.,length(radial)/r.z));
  flow+=vec2f(-delta.x,delta.y)*bend;
  wake=max(wake,exp(-abs(length(delta*vec2f(.83,1.15))-r.z)*4.)*smoothstep(-2.,1.,-delta.y/r.z));
 }}
 return vec4f(shadow,wake,flow);
}
// Planar foam coverage from a rectified coastal photograph. Two scales shear
// independently as the uprush reverses, opening holes between connected rafts.
struct Footprint { dx:vec2f, dy:vec2f };
fn projectedPixel(rd:vec3f, normal:vec3f, d:f32)->Footprint{
 let yaw=v.eye.w;
 let right=vec3f(cos(yaw),0.,-sin(yaw));
 let f=vec3f(sin(yaw)*cos(v.air.x),sin(v.air.x),cos(yaw)*cos(v.air.x));
 let up=cross(f,right);
 let scale=1.24*d*max(.45,dot(rd,f))/v.screen.y;
 let incidence=min(-.055,dot(rd,normal));
 return Footprint(scale*(right-rd*dot(normal,right)/incidence).xz,
                  scale*(up-rd*dot(normal,up)/incidence).xz);
}
fn foamSample(uv:vec2f,dx:vec2f,dy:vec2f,warp:vec2f)->vec2f{
 let raft=textureSampleGrad(foamMap,repeatSampler,uv*1.06,dx*1.06,dy*1.06).r;
 let fine=textureSampleGrad(foamMap,repeatSampler,vec2f(-uv.y,uv.x)*2.32+warp,
                            vec2f(-dx.y,dx.x)*2.32,vec2f(-dy.y,dy.x)*2.32).r;
 return vec2f(.65*raft+.35*fine,fine);
}
fn foamCoverage(p:vec2f,t:f32,lod:f32,pixel:Footprint)->vec2f{
 let coastZ=shore(p.x);
 let z=p.y-coastZ;
 let drift=.93*sin(washPhase(p.x,coastZ,t));
 let coarse=detail(p*.094+vec2f(.008*t,0.),lod*.6).g-.5;
 let bend=.20*sin(.83*p.x+.94*p.y)+.12*sin(2.1*p.y-.78*p.x);
 let uv=vec2f(.64*p.x+.10*p.y,1.08*p.y)+vec2f(coarse*.39,bend);
 let dx=vec2f(.64*pixel.dx.x+.10*pixel.dx.y,1.08*pixel.dx.y);
 let dy=vec2f(.64*pixel.dy.x+.10*pixel.dy.y,1.08*pixel.dy.y);
 let warp=vec2f(coarse,-drift*.12);
 // The swash sheet stretches and reverses. Foam on the breaker travels
 // continuously shoreward. Mixing coverage prevents cumulative UV stretch.
 if(z<=2.5){return foamSample(uv+vec2f(0.,drift),dx,dy,warp);}
 let moving=foamSample(uv+vec2f(.055*t,.74*t),dx,dy,warp);
 if(z>=7.){return moving;}
 return mix(foamSample(uv+vec2f(0.,drift),dx,dy,warp),moving,smoothstep(2.5,7.,z));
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
@fragment fn atmosphere(@builtin(position) frag:vec4f)->Output{
 let rd=cameraRay(frag.xy);
 return Output(vec4f(headland(rd,sky(rd)),1.),1.);
}
struct SurfaceVertex { @builtin(position) clip:vec4f, @location(0) world:vec3f };
// Concentric rings spend triangles in the wash and progressively filter
// geometric displacement beyond the surf zone. Detail normals remain in
// world coordinates. The duplicated final meridian closes the mesh.
@vertex fn beachSurface(@builtin(vertex_index) index:u32)->SurfaceVertex{
 let angle=f32(index%257u)*2.*PI/256.;
 let ring=f32(index/257u);
 let radius=.050*ring+.00095*ring*ring+.0048*pow(ring*.01,12.)+.004*pow(max(0.,ring-224.),4.4);
 let p=v.eye.xz+radius*vec2f(sin(angle),cos(angle));
 let mean=max(0.,ground(p));
 let height=mix(surface(p,v.screen.z),mean,smoothstep(43.,170.,radius));
 let world=vec3f(p.x,height,p.y);
 return SurfaceVertex(projectWorld(world),world);
}
@fragment fn landscape(input:SurfaceVertex)->Output{
 let pos=input.world;let d=distance(v.eye.xyz,pos);
 let rd=(pos-v.eye.xyz)/max(.001,d);let t=v.screen.z;
 let p=pos.xz;let z=p.y-shore(p.x);
 let footprint=d*1.24/(v.screen.y*max(.055,abs(rd.y)));
 let lod=max(0.,log2(max(.001,footprint)*65.));
 let n=detail(p*.079,lod*.65);let grit=detail(p*.63,lod+.5);
 let a=phase(p,t);let run=p.y-front(p.x,t);
 // Sample recent run-up in world space. Exposed grains drain after the last inundation.
 let coastZ=shore(p.x);
 var wet=1.;var filmAge=0.;var highLine=run;
 if(run<0.){
  wet=0.;filmAge=14.;
  if(z> -5.9){
   var previousGap=run;
   for(var lag=1;lag<=14;lag++){
    let age=f32(lag)*.57;
    let pastGap=p.y-runup(p.x,coastZ,t-age);
    highLine=max(highLine,pastGap);
    if(pastGap>=0. && previousGap<0.){
     filmAge=min(filmAge,age-.57*pastGap/max(.0001,pastGap-previousGap));
    }
    wet=max(wet,exp(-age*.085)*smoothstep(-.18,.26,pastGap));
    previousGap=pastGap;
   }
   wet=max(wet,.53*smoothstep(-5.85,-2.55,z+.62*n.g));
  }
 }
 var effects=vec4f(0.);
 if(p.y> -6. && p.y<18. && d<160.){effects=rockEffects(p);}
 let sun=sunDir();
 let cover=1.-smoothstep(.50,.90,v.air.z);
 let daylight=mix(.55+.45*v.air.y,1.04,smoothstep(.63,1.,v.air.z));
 var shadow=1.-effects.x*.50*cover;
 if(d<27. && z<8.){shadow*=1.-.57*grainShadow(p)*cover;}
 let scan=textureSampleLevel(sandMap,repeatSampler,p*.37+vec2f(.13*n.g,.09*n.g),lod).rgb;
 let ripple=sin(p.y*42.+p.x*9.+10.*n.g+2.2*sin(p.x*2.6+p.y*.86));
 let damp=textureSampleLevel(dampMap,repeatSampler,p*.31+vec2f(.11*n.g,.08*n.g),lod).rgb;
 var sand=scan*vec3f(1.08,.87,.72)*(.82+.21*n.g+.075*ripple*exp(-lod));
 let neutral=smoothstep(.48,.95,v.air.z);
 sand=mix(sand,vec3f(1.02,.95,.89)*(.17+.89*dot(scan,vec3f(.24,.60,.16))),neutral);
 let soaked=mix(vec3f(.71,.59,.53),vec3f(.95,.91,.87),neutral)*(damp.b*.92+.15*neutral+.065*grit.g+.015*ripple*exp(-lod));
 sand=mix(sand,soaked,smoothstep(.06,.73,wet))*shadow*daylight;
 let e=clamp(d*.0018,.018,1.1);
 var norm=normalize(vec3f(surface(p-vec2f(e,0.),t)-surface(p+vec2f(e,0.),t),2.*e,surface(p-vec2f(0.,e),t)-surface(p+vec2f(0.,e),t)));
 let drift=vec2f(t*.016,-t*.031);
 let surf1=detail(p*vec2f(.40,.83)+drift,lod);
 let surf2=detail(p*vec2f(.78,1.7)-drift*.76,lod+.1);
 let rough=(.19+.27*v.air.w)*mix(.20,1.,smoothstep(0.,6.,z));
 norm=normalize(norm+vec3f((surf1.g-.5)*rough,0.,(surf2.g-.5)*rough*1.8));
 let capillary=vec2f(.90,.43)*cos(16.*p.x+7.6*p.y+3.1*t+8.*surf1.g)
               +vec2f(-.28,.96)*cos(-5.8*p.x+20.2*p.y+3.9*t+6.*surf2.g);
 norm=normalize(norm+vec3f(capillary.x,0.,capillary.y)*.032*(.3+v.air.w)*exp(-.52*lod));
 let refl=reflect(rd,norm);
 let skyRefl=sky(normalize(vec3f(refl.x,max(.009,refl.y),refl.z)));
 // A downward reflection hits the back of another wave instead of the bright sky.
 let reflected=mix(vec3f(.105,.158,.173)*daylight,skyRefl,smoothstep(-.055,.12,refl.y));
 let facing=sat(dot(-rd,norm));let fres=.055+.87*pow(1.-facing,4.);
 let solarVisibility=smoothstep(-.035,.02,sun.y)*cover*shadow;
 // The half-vector distribution integrates capillary facets smaller than a
 // pixel. Its azimuthal width contracts naturally toward the horizon.
 let halfDir=normalize(sun-rd);
 let microSlope=1.-sat(dot(norm,halfDir));
 let variance=.016+.021*v.air.w+.003*min(lod,5.);
 let facetAlignment=exp(-microSlope/variance);
 let rippleBreak=mix(.36,1.,smoothstep(.27,.70,surf2.g+.15*capillary.y));
 let sunFacets=facetAlignment*solarVisibility*mix(rippleBreak,1.,smoothstep(2.,5.,lod));
 let glitter=sunFacets*(.72+.94*pow(1.-facing,3.))*(.65+.48*surf1.g);
 let cloudShade=mix(1.,.69+.48*detail(p*.014+drift*.35,1.).g,v.air.z);
 var col=sand;
 if(run>0.){
  let depth=max(.0,pos.y-ground(p));
  let trans=exp(-depth*1.42);
  let crest=smoothstep(.65,.99,.5+.5*sin(a));
  let backLight=sat(dot(rd.xz,sun.xz));
  let body=mix(vec3f(.047,.105,.130),vec3f(.115,.278,.242),crest*cover*(.40+.60*backLight));
  let duskSea=1.-smoothstep(.06,.43,v.air.y);
  let caustic=pow(1.-surf1.r,8.)*smoothstep(.01,.24,depth)*exp(-depth*1.4)*shadow*cover;
  let water=mix(mix(body,vec3f(dot(body,vec3f(.22,.60,.18))),duskSea*.8)*daylight,sand+caustic*vec3f(.24,.22,.14),trans);
  col=mix(water,reflected,fres*.87+.08)+glitter*vec3f(1.18,.78,.33);
  let bubbles=foamCoverage(p+effects.zw,t,lod,projectedPixel(rd,norm,d));
  let uprush=.5+.5*cos(washPhase(p.x,coastZ,t));
  let swashWidth=1.48+.72*uprush+1.08*(n.g-.5);
  let wash=exp(-run/swashWidth)*(.80+.19*uprush);
  let breakZone=smoothstep(2.,6.,z)*(1.-smoothstep(12.,29.,z));
  // The curling lip collapses into a broader carpet on its shoreward face.
  let tongue=sin(a+.76)+.82*(n.g-.5)+.49*(surf2.g-.5);
  let breaker=breakZone*smoothstep(.37,.96,tongue)*(.72+.31*v.air.w);
  let setStrength=.71+.29*sin(p.x*.32-.16*a+1.32*n.g);
  let coverage=max(max(wash,breaker*setStrength),effects.y*.83);
  let lace=smoothstep(.40,.72,bubbles.x-(1.-coverage)*.51);
  let rim=(1.-smoothstep(.018,.070,run))*(.70+.26*bubbles.y);
  let density=max(rim,lace*smoothstep(.025,.28,coverage));
  // Thick foam scatters skylight, with small pockets of shade between
  // bubbles. Fine structure fades into its area average with distance.
  let pore=detail(p*4.85+vec2f(.016*t,.031*t),lod+1.3);
  let pits=smoothstep(.18,.59,pore.r)*smoothstep(.54,.75,pore.g);
  let bubbly=.93-.24*pits+.072*(pore.b-.5)+.17*(bubbles.y-.5);
  let frothLight=mix(vec3f(.76,.77,.76),vec3f(1.02,.995,.95),coverage*.64+.29*bubbles.y);
  let white=frothLight*bubbly*mix(.79,1.,shadow)*mix(daylight,1.,.37);
  col=mix(col,white,density*.96*exp(-d*.0015));
 }else{
  let film=smoothstep(.18,.86,wet)*(.44+.56*exp(-filmAge*.38));
  let sandNormal=normalize(vec3f((damp.r-.5)*.22+.003*ripple,1.,.036+(damp.g-.5)*.22));
  let mirror=reflect(rd,sandNormal);
  let viewGrazing=1.-sat(dot(-rd,sandNormal));
  let sheen=film*(.36+.55*pow(viewGrazing,2.2))*(.91+.12*n.g);
  col=mix(sand,sky(mirror),sheen*shadow);
  col+=film*solarVisibility*pow(sat(dot(mirror,sun)),740.)*vec3f(.79,.52,.26);
  // Stranded patches stay fixed on the bed as the water moves away.
  let residue=foamCoverage(p,0.,lod,projectedPixel(rd,sandNormal,d));
  let highWaterDistance=highLine+.13*(n.g-.5);
  let leftOnSand=exp(-abs(highWaterDistance)*3.8)+.56*exp(-filmAge*.49)*exp(-abs(run)*1.75);
  let stranding=min(1.,leftOnSand)*smoothstep(.36,.69,n.g+.35*(residue.y-.5));
  col=mix(col,vec3f(.80,.79,.72)*daylight,stranding*smoothstep(.54,.85,residue.x)*.80);
 }
 // Once a pixel covers multiple facets, integrate the far glitter column.
 // This fades subpixel crest flicker without blurring resolving foreground waves.
 if(z>18.){
  let azimuth=dot(normalize(rd.xz),normalize(sun.xz));
  let solarBand=exp(-(1.-azimuth)*530.)*solarVisibility;
  // Long oblique swell remains visible after individual capillary facets
  // cease to resolve. Fade even these bands into the horizon footprint.
  let bands=cos(.38*p.y+.064*p.x+.55*t+sin(.25*p.x-.13*t));
  let grouped=bands*exp(-footprint*.15);
  let farSea=mix(vec3f(.10,.15,.165)*daylight,sky(normalize(vec3f(rd.x,.025,rd.z)))*.64,.17);
  let distant=farSea*(1.+.16*grouped)+vec3f(.47,.31,.14)*solarBand*(1.+.56*grouped);
  col=mix(col,distant,smoothstep(.36,3.,footprint)*smoothstep(18.,48.,z));
 }
 col*=cloudShade;
 let haze=1.-exp(-d*.0032);col=mix(col,sky(vec3f(rd.x,.008,rd.z))*.86,haze*mix(.29,.83,smoothstep(0.,4.,-z)));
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
  r=pebbleSeed(cell);
  shell=select(0.,1.,hash(cell+27.)>.76);
 }
 let cs=cos(r.w);let sn=sin(r.w);
 let rough=1.+.095*sin(dot(unit,vec3f(7.,4.,6.))+r.w)+.052*cos(unit.x*11.+unit.z*7.-r.w);
 let block=sign(unit)*pow(abs(unit),vec3f(.77))*rough;
 var shape=vec3f(block.x*1.33+block.y*.19,block.y*(.56+.19*cs),block.z*.85);
 if(shell>.5){
  let ribs=.5+.5*cos(atan2(unit.x,unit.z+1.14)*45.);
  shape=vec3f(unit.x*(.85+.31*unit.z),unit.y*.28+.062*ribs,unit.z*1.22);
 }
 let local=shape*r.z;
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
 let t=v.screen.z;
 let inundation=surface(p.xz,t)-p.y;
 let previous=max(surface(p.xz,t-.62)-.045,surface(p.xz,t-1.36)-.12)-p.y;
 let tideBand=smoothstep(-.27,.055,inundation+.06*(dirt.g-.5));
 let wet=max(.70*smoothstep(-.33,.02,previous),tideBand);
 let direct=sat(dot(normal,sunDir()));
 let lit=mix(vec3f(.61,.65,.68),vec3f(1.08,.96,.78),direct);
 var color=tex*lit*mix(1.15,.48,wet);
 let weed=wet*smoothstep(.49,.73,dirt.g)*(1.-direct*.44);
 color=mix(color,color*vec3f(.59,.80,.48),weed);
 let habitat=smoothstep(.36,.74,dirt.g)*smoothstep(-.39,-.16,inundation)*(1.-smoothstep(-.08,.02,inundation));
 let shells=detail(p.xz*3.9+loc.y*vec2f(.21,.44),0.);
 color+=habitat*smoothstep(.12,.39,shells.r)*vec3f(.28,.26,.22);
 let sheen=pow(1.-sat(dot(-rd,normal)),3.)*wet;
 color=mix(color,sky(reflect(rd,normal)),sheen*.49);
 // Water from the last crest descends in channels, leaving a narrower dark stain.
 let runoff=smoothstep(-.10,.015,previous)*smoothstep(-.025,.095,-inundation);
 let flow=detail(vec2f((p.x+.68*p.z)*.91,p.y*.24+t*.058),.6);
 let sheet=runoff*smoothstep(.31,.58,flow.g);
 let filmNormal=normalize(normal+vec3f(flow.r-.35,0.,flow.g-.5)*.16);
 let specular=pow(sat(dot(reflect(rd,filmNormal),sunDir())),65.);
 color=mix(color,sky(reflect(rd,filmNormal)),sheet*(.20+.47*sheen));
 color+=specular*(.20*wet+.55*sheet)*vec3f(.97,.72,.43);
 if(input.info.z>.5){
  let fan=atan2(loc.x,loc.z+1.35);
  color=mix(vec3f(.51,.41,.36),vec3f(.90,.83,.73),.62+.25*cos(fan*45.))*(.72+.34*direct);
 }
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
 let t=v.screen.z;let wind=v.air.w;let rate=speed();
 let age=fract(t*(.74+.28*seed)+seed);
 let x=(cell+seed)/.9;let t0=t-age/(.74+.28*seed);
 let crestPhase=1.57+2.*PI*(floor((t0*rate+4.)/(2.*PI))+lane);
 var z=(crestPhase-x*.115-t0*rate)/.81;
 for(var k=0;k<3;k++){z+=(crestPhase-phase(vec2f(x,z),t0))/.81;}
 let p=vec2f(x,z);
 let r=(.16+.24*wind)*(.4+.9*age);
 let center=vec3f(x+age*wind*.85,surface(p,t0)+.06+age*(1.2+wind)-age*age*1.95,z-age*.55);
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

// Coastal terraces follow the strand in world space. A broad bay alternates
// with promontories, so the far coast overlaps the sea when viewed lengthwise.
fn bluffToe(x:f32)->f32{
 let bay=sin(x*.0088-.50+.20*sin(x*.024));
 return -53.+83.*smoothstep(.60,1.,bay)+5.8*sin(x*.046)+1.7*sin(x*.132);
}
fn bluffHeight(p:vec2f)->f32{
 let inland=max(0.,bluffToe(p.x)-p.y);
 let shelf=smoothstep(0.,23.,inland);
 let ravine=sin(p.x*.043+p.y*.024+1.25*sin(p.x*.013-p.y*.035));
 let ridge=.56+.26*sin(p.x*.014+p.y*.023)+.18*sin(p.x*.039-.015*p.y);
 let gullies=pow(abs(ravine),.72);
 return ground(p)-.45+shelf*(3.2+2.1*gullies)+inland*(.072+.32*ridge)*(.69+.31*gullies);
}
struct CoastVertex{
 @builtin(position) clip:vec4f,
 @location(0) world:vec3f,
 @location(1) normal:vec3f,
 @location(2) fade:f32,
};
@vertex fn coast(@builtin(vertex_index) index:u32)->CoastVertex{
 let grid=vec2f(f32(index%241u),f32(index/241u));
 let x=(grid.x-120.+floor(v.eye.x/7.))*7.;
 let inland=grid.y*(1.05+grid.y*.074);
 let p=vec2f(x,bluffToe(x)-inland);
 let height=bluffHeight(p);
 let world=vec3f(p.x,height,p.y);
 let e=1.6;
 let normal=normalize(vec3f(bluffHeight(p-vec2f(e,0.))-bluffHeight(p+vec2f(e,0.)),2.*e,
                              bluffHeight(p-vec2f(0.,e))-bluffHeight(p+vec2f(0.,e))));
 let endFade=smoothstep(0.,12.,min(grid.x,240.-grid.x))*smoothstep(0.,9.,64.-grid.y);
 return CoastVertex(projectWorld(world),world,normal,endFade);
}
@fragment fn chaparral(input:CoastVertex)->Output{
 let p=input.world;
 let d=distance(p,v.eye.xyz);let rd=normalize(p-v.eye.xyz);
 let lod=max(0.,log2(d*.013));
 let shrubs=detail(p.xz*.082+input.normal.xz*.06,lod);
 let gully=detail(p.xz*vec2f(.014,.009)+input.normal.xz*.02,lod*.35).g;
 let facing=sat(dot(normalize(input.normal),sunDir()));
 let exposure=smoothstep(.35,.70,gully-.23*input.normal.z+.31*(shrubs.g-.5));
 let soil=mix(vec3f(.25,.22,.18),vec3f(.57,.435,.31),exposure);
 let foliage=vec3f(.25,.265,.19)*(.80+.39*shrubs.g);
 let shrubCover=smoothstep(.30,.70,shrubs.g-.29*exposure+.16*gully);
 let shade=(.53+.65*facing)*(.65+.35*v.air.y);
 let hill=mix(soil,foliage,shrubCover)*shade;
 let air=mix(vec3f(.62,.51,.46),vec3f(.55,.60,.64),v.air.z);
 let haze=1.-exp(-d*.0018);
 let col=mix(hill,air,haze*.83);
 let farColor=headland(rd,sky(rd));
 return Output(vec4f(mix(farColor,col,input.fade),1.),d/(1.+d));
}
