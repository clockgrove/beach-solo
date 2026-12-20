// Metres, seconds and optical depth. Both weather passes use this same cloud
// volume. One integrates toward the viewer, the other toward the sun.
struct View {
 screen: vec4f, eye: vec4f, air: vec4f,
 motion: vec4f, // wind travel in metres, wave phase offset, sky cache dimensions
};
@group(0) @binding(0) var<uniform> v: View;
@group(0) @binding(1) var repeatSampler: sampler;
@group(0) @binding(9) var noiseVolume: texture_3d<f32>;
const PI=3.14159265;
const EARTH=6371000.;
const BASE=430.;
const TOP=865.;
const SHADOW_SPAN=4608.;
fn sat(x:f32)->f32{return clamp(x,0.,1.);}
fn sunDir()->vec3f{
 let elev=mix(-.06,.17,v.air.y);
 return vec3f(normalize(vec2f(.33,.944))*cos(elev),sin(elev)).xzy;
}
// Optical air mass in a curved atmosphere. Blue light is extinguished first
// on a long path, so both the sky and the light incident on clouds change hue.
fn airMass(mu:f32)->f32{
 return 1./(max(0.,mu)+.027*exp(-10.*max(0.,mu)));
}
fn solarColor(mu:f32)->vec3f{
 return exp(-vec3f(.014,.046,.108)*airMass(mu));
}
fn dayLevel()->f32{return smoothstep(-.095,.095,sunDir().y);}
fn clearAir(rd:vec3f)->vec3f{
 let sun=sunDir();
 let h=max(0.,rd.y);
 let forward=sat(dot(rd,sun));
 let horizon=exp(-5.*h);
 let day=dayLevel();
 let skyPath=1.-exp(-vec3f(.095,.17,.32)*airMass(h));
 let scatter=(.65+.35*forward*forward)*skyPath;
 let upper=mix(vec3f(.055,.078,.15),vec3f(.16,.26,.40)+scatter*.75,day);
 let solar=solarColor(sun.y);
 let terminator=smoothstep(-.085,.035,sun.y+h*.038);
 let warmAir=(vec3f(.31,.30,.35)+solar*vec3f(.70,.65,.49))*(.51+.49*terminator);
 let forwardHaze=pow(forward,9.)*exp(-3.*h);
 let afterglow=vec3f(.40,.098,.040)*forwardHaze*(1.-smoothstep(.00,.11,sun.y))*smoothstep(-.105,-.012,sun.y);
 return mix(upper,warmAir,horizon*(.53+.38*forward*forward))
   +solar*pow(forward,42.)*.20*terminator+afterglow;
}
fn noise3(p:vec3f)->f32{
 let cell=floor(p);
 let f=fract(p);
 let weight=f*f*(3.-2.*f);
 return textureSampleLevel(noiseVolume,repeatSampler,(cell+weight+.5)/64.,0.).r;
}
fn density(world:vec3f,footprint:f32)->f32{
 let height=(world.y-BASE)/(TOP-BASE);
 let wind=vec2f(.88,-.47)*v.motion.x;
 // The starting beach sits under a break in the moving cloud deck.
 let p=world+vec3f(1680.-wind.x,0.,-900.-wind.y);
 // Rotate the octaves and bend the broad cloud streets before erosion.
 // A long ray segment integrates fine structure instead of aliasing each
 // altitude sample into a horizontal stripe near the sea horizon.
 let bend=noise3(p*.00083+vec3f(13.,5.,21.))-.5;
 let q=vec3f(.81*p.x+.59*p.z,p.y,-.59*p.x+.81*p.z);
 let broad=noise3(q*vec3f(.00155,.0018,.0022)+vec3f(8.4+bend,4.8,27.1-bend));
 let b=vec3f(.79*q.x-.61*q.z,q.y+.17*q.x,.61*q.x+.79*q.z);
 let billow=noise3(b*.0053+vec3f(broad*1.4,11.,19.+bend));
 let curl=noise3(p*.0138+vec3f(5.,billow,3.));
 let fringe=noise3(q*.039+vec3f(21.,8.,2.));
 let wave=footprint*vec4f(.0019,.0053,.0138,.039);
 let attenuation=1./(1.+wave*wave*.20);
 let mass=.5+dot((vec4f(broad,billow,curl,fringe)-.5)*attenuation,vec4f(.47,.30,.17,.06));
 let threshold=mix(.83,.22,v.air.z);
 let deck=smoothstep(.0,.14,height)*(1.-smoothstep(.53,1.,height));
 return max(0.,mass-threshold-.22*(1.-deck))*deck*2.5*smoothstep(0.,.08,v.air.z);
}
// Distance to an altitude shell, retaining curvature even at the sea horizon.
fn shellDistance(dh:f32,mu:f32)->f32{
 return 2.*dh/(sqrt(mu*mu+2.*dh/EARTH)+mu);
}
fn onRay(origin:vec3f,rd:vec3f,t:f32)->vec3f{
 let p=origin+rd*t;
 return vec3f(p.x,p.y+t*t/(2.*EARTH),p.z);
}
fn extinction(amount:f32,metres:f32)->f32{return exp(-.015*amount*metres);}
fn raySteps(span:f32)->i32{return clamp(i32(ceil(span/82.)),18,48);}
fn beam(origin:vec3f,rd:vec3f)->f32{
 if(v.air.z<.001 || origin.y>=TOP){return 1.;}
 let lo=shellDistance(max(0.,BASE-origin.y),rd.y);
 let hi=shellDistance(TOP-origin.y,rd.y);
 let count=raySteps(hi-lo);
 let step=(hi-lo)/f32(count);
 var depth=0.;
 for(var i=0;i<count;i++){depth+=density(onRay(origin,rd,lo+(f32(i)+.5)*step),step);}
 return extinction(depth,step);
}
fn cloudLight(p:vec3f,sun:vec3f)->f32{
 // Integrate the sunward side of each billow. Long steps catch neighbouring
 // towers that eclipse it even when its own edge is thin.
 var depth=0.;var start=0.;
 for(var i=0;i<5;i++){
  let width=38.*exp2(f32(i));
  let q=p+sun*(start+.5*width);
  depth+=density(q,width)*width;
  start+=width;
 }
 return extinction(depth,1.);
}
fn shadowCentre()->vec2f{return floor(v.eye.xz/32.)*32.;}
// Pin a sky texel to the sun ray. At a low elevation a fraction of a
// texel can otherwise put the visible disc on the other side of a cloud edge.
fn skyGridOffset()->vec2f{
 let sun=sunDir();
 let uv=vec2f(atan2(sun.x,sun.z)/(2.*PI)+.5,sqrt(max(0.,sun.y)));
 return (fract(uv*v.motion.zw)-.5)/v.motion.zw;
}
fn shadowWorld(uv:vec2f)->vec2f{
 let q=uv*2.-1.;
 return shadowCentre()+q*(.18+.82*abs(q))*(.5*SHADOW_SPAN);
}
fn shadowUV(p:vec2f)->vec2f{
 let x=(p-shadowCentre())/(.5*SHADOW_SPAN);
 let q=2.*x/(.18+sqrt(.18*.18+3.28*abs(x)));
 return clamp(.5+.5*q,vec2f(.005),vec2f(.995));
}
struct WeatherPixel{@builtin(position) pos:vec4f,@location(0) uv:vec2f};
@vertex fn weatherQuad(@builtin(vertex_index) i:u32)->WeatherPixel{
 let xy=vec2f(f32((i<<1u)&2u),f32(i&2u));
 return WeatherPixel(vec4f(xy*2.-1.,0.,1.),vec2f(xy.x,1.-xy.y));
}
@fragment fn shadowField(input:WeatherPixel)->@location(0) vec4f{
 let sun=sunDir();
 if(sun.y<=0.){return vec4f(0.);}
 let p=shadowWorld(input.uv);
 return vec4f(beam(vec3f(p.x,0.,p.y),sun));
}
@fragment fn skyField(input:WeatherPixel)->@location(0) vec4f{
 let uv=input.uv+skyGridOffset();
 let az=(uv.x-.5)*(2.*PI);
 let h=sat(uv.y*uv.y);
 let radial=sqrt(max(0.,1.-h*h));
 let rd=vec3f(sin(az)*radial,h,cos(az)*radial);
 let air=clearAir(rd);
 if(v.air.z<.001){return vec4f(air,1.);}
 let sun=sunDir();
 let lo=shellDistance(BASE-v.eye.y,h);
 let hi=shellDistance(TOP-v.eye.y,h);
 let count=raySteps(hi-lo);
 let stride=(hi-lo)/f32(count);
 let day=dayLevel();
 let light=solarColor(sun.y+.013);

 let halo=pow(sat(dot(rd,sun)),11.);
 var trans=1.;var color=vec3f(0.);
 for(var i=0;i<count;i++){
  let dist=lo+(f32(i)+.5)*stride;
  let p=onRay(v.eye.xyz,rd,dist);
  let d=density(p,stride);
  if(d>.0001){
   let height=sat((p.y-BASE)/(TOP-BASE));
   // Upper billows retain direct sun briefly after the base enters
   // Earth's shadow. Diffuse twilight remains after the last rim goes dark.
   let upperLight=smoothstep(-.0047,.0047,sun.y+sqrt(2.*p.y/EARTH));
   var lit=0.;
   if(upperLight>0.){lit=cloudLight(p,sun);}
   let ambient=mix(vec3f(.12,.13,.19),vec3f(.41,.46,.52),day)*(.72+.46*height);
   let bounce=vec3f(.12,.072,.041)*upperLight*(1.-v.air.z);
   let scatter=ambient+bounce+light*upperLight*(.43+.58*halo)*(.08+.92*lit);
   let aerial=exp(-dist*.000048);
   let opacity=1.-extinction(d,stride);
   color+=trans*opacity*mix(air,scatter,aerial);
   trans*=1.-opacity;
   if(trans<.006){break;}
  }
 }
 return vec4f(color+trans*air,trans);
}
