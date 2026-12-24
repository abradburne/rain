// Draw the drop once. Each scanline is a cross-section of a liquid surface.
(() => {
const canvas=document.querySelector('canvas'),ctx=canvas.getContext('2d')
if(!ctx)return
const motion=document.querySelector('#motion'),reduce=matchMedia('(prefers-reduced-motion: reduce)')
let paused=reduce.matches,clock=0,last=0,frame=0,tilt=0,target=0
const drop=document.createElement('canvas'),ink=drop.getContext('2d')
const w=drop.width=640,h=drop.height=976,glass=ink.createImageData(w,h)
const bell=(v,width)=>Math.exp(-v*v/(width*width))
const radius=t=>Math.sqrt(Math.max(0,1-t))*Math.pow(t,1.35)*(1.42+2.23*t)
for(let j=0;j<h;j++){
  const t=(j+.5)/h,r=radius(t),slope=(radius(t+.0001)-radius(t-.0001))/.0002*w/h*.47
  for(let i=0;i<w;i++){
    const x=(i-w*.5)/(w*.47*r)
    if(Math.abs(x)>1)continue
    const k=(j*w+i)*4,n=1/Math.sqrt(1+slope*slope),z=Math.sqrt(1-x*x)*n,y=-slope*n,a=x*n
    const rim=Math.pow(1-z,3),f=2*z*y+.12*Math.sin(9*a*z+3*y)
    const fire=bell(f-.45,.21)*bell(y-.51,.55)+.45*bell(f+.7,.22)+.18*(1-z)
    const glint=bell(a+.63,.064)*bell(y+.38,.26)+.57*bell(a-.76,.032)*bell(y+.24,.35)
    const flare=bell(f-.76,.045)*bell(y-.4,.21)+.66*bell(f+.8,.028)*bell(y+.59,.22)
    const contour=bell(z-.16,.05)+.48*bell(z-.28,.018)+.22*bell(z-.38,.011)
    const shine=glint+flare*.57+.49*contour*(.6-.5*a)+.81*rim
    const light=Math.max(0,fire)+2.8*rim+.35*bell(x,.44)*bell(t-.89,.15)+.08*bell(x-.42,.49)
    glass.data[k]=12+226*light+420*shine
    glass.data[k+1]=2+10*light+211*shine
    glass.data[k+2]=4+4*light+170*shine
    glass.data[k+3]=255
  }
}
ink.putImageData(glass,0,0)
const streaks=Array.from({length:250},()=>[Math.random(),Math.random(),Math.random()])
function render(){
  const W=canvas.width,H=canvas.height,S=Math.min(W/1.3,H),x=W*.49+tilt*S*.025,y=H*.73
  ctx.clearRect(0,0,W,H)
  ctx.save()
  ctx.translate(x,y)
  ctx.scale(S,S)
  ctx.globalCompositeOperation='lighter'
  function glow(y,rad,ratio,color){
    ctx.save();ctx.translate(0,y);ctx.scale(1,ratio)
    const g=ctx.createRadialGradient(0,0,0,0,0,rad)
    g.addColorStop(0,color);g.addColorStop(1,'transparent')
    ctx.fillStyle=g;ctx.fillRect(-rad,-rad,rad*2,rad*2);ctx.restore()
  }
  glow(-.14,.39,1,'#a20c0099')
  for(const [u,v,q] of streaks){
    const dx=(u-.5)*1.42,dy=(v+clock*(.33+q*.6))%1.2-.85
    if(dy>0)continue
    ctx.lineWidth=.00045+.00088*q
    ctx.strokeStyle='rgba(255,68,41,'+((1-Math.abs(dx))*(.08+.37*q))+')'
    ctx.beginPath();ctx.moveTo(dx,dy);ctx.lineTo(dx+.003+q*.002,dy-.009-q*q*.078);ctx.stroke()
  }
  // An expanding wave front. Trace both the bright and the dark sides of each crest.
  glow(.003,.63,.24,'#f9240b73')
  for(let j=0;j<54;j++){
    const p=(j+clock*2.1)%54/54
    const r=.023+p**1.23*.95
    const alpha=Math.exp(-p*2.6)*(.5+.5*Math.cos(j*.88))
    ctx.lineWidth=.0009+alpha*.002
    ctx.strokeStyle='rgba(255,36,10,'+alpha+')'
    ctx.beginPath()
    for(let m=0;m<=320;m++){
      const b=m/320*Math.PI*2
      const noise=.003*Math.sin(13*b+5*r-clock)*Math.sin(21*b+19*r+clock)+.006*Math.sin(9*b+11*r)
      ctx.lineTo(r*Math.cos(b),r*(.186*Math.sin(b)+noise))
    }
    ctx.stroke()
  }
  for(let j=0;j<5;j++){
    const p=(j+clock*.37)%5/5,r=.04+.69*p
    ctx.lineWidth=.002+.002*(1-p)
    ctx.strokeStyle='rgba(255,72,39,'+(1-p)**2+')'
    ctx.beginPath();ctx.ellipse(0,0,r,r*.19,0,0,Math.PI*2);ctx.stroke()
  }
  glow(0,.21,.11,'#ff462e')
  glow(.004,.09,.06,'#ffe4b6')
  ctx.globalCompositeOperation='source-over'
  const bob=.009*Math.sin(clock*1.21)
  ctx.drawImage(drop,-.164,-.56+bob,.328,.5)
  for(const [a,b,r] of [[-.24,-.214,.009],[.202,-.084,.013],[.247,-.288,.006],[-.19,-.102,.004],[-.124,-.456,.005],[.152,-.39,.004]]){
    ctx.drawImage(drop,a,b+.013*Math.sin(clock*1.5+b*44),r*2,r*2.65)
  }
  ctx.restore()
}
function resize(){
  const scale=Math.min(2,devicePixelRatio||1)
  canvas.width=canvas.offsetWidth*scale;canvas.height=canvas.offsetHeight*scale
  render()
}
function step(t){
  if(t-last>33){
    clock+=Math.min(t-last,66)/1000;last=t
    tilt+=(target-tilt)*.1;render()
  }
  frame=requestAnimationFrame(step)
}
let visible=false
function update(){
  cancelAnimationFrame(frame)
  if(!paused&&visible)frame=requestAnimationFrame(step)
  motion.textContent=paused?'▶':'Ⅱ'
  motion.setAttribute('aria-label',motion.title=paused?'Play animation':'Pause animation')
}
motion.hidden=false
motion.onclick=()=>{paused=!paused;update()}
reduce.onchange=()=>{paused=reduce.matches;update()}
canvas.onpointermove=e=>{target=2*e.offsetX/canvas.offsetWidth-1}
canvas.onpointerleave=()=>{target=0}
new IntersectionObserver(entries=>{visible=entries[0].isIntersecting;update()}).observe(canvas)
new ResizeObserver(resize).observe(canvas)
resize()
})()
