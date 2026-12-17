// Use native fragments on the site and preserve the package route in the offline app.
function bindPackageSections(){
  const nav=document.querySelector('[data-package-sections]')
  if(!nav||nav.jpController)return
  const actions=[...nav.querySelectorAll('[data-jump]')]
  const pairs=actions.map(a=>[a,document.getElementById(a.dataset.jump)]).filter(([,target])=>target)
  let frame=0,selected
  const controller=nav.jpController=new AbortController()
  controller.signal.addEventListener('abort',()=>{delete nav.jpController},{once:true})
  const options={signal:controller.signal,passive:true}
  function sync(){
    frame=0
    if(!nav.isConnected||!nav.getClientRects().length){controller.abort();return}
    const sticky=getComputedStyle(nav).position==='sticky'
    const inset=sticky?nav.offsetHeight+18:16
    const box=nav.parentElement
    if(box.style.getPropertyValue('--jp-offset')!==inset+'px')box.style.setProperty('--jp-offset',inset+'px')
    const visible=pairs.map(([a,t])=>[a,(t.closest('section')||t).getBoundingClientRect()])
      .filter(([,r])=>r.top<=inset+55&&r.bottom>0).sort((a,b)=>b[1].top-a[1].top)
    const reachedBottom=scrollY+innerHeight>=document.documentElement.scrollHeight-4
    const chosenAtEnd=reachedBottom&&pairs.some(([a,t])=>a===selected&&t.getBoundingClientRect().bottom>=inset)
    const current=chosenAtEnd?selected:visible.find(([a])=>a===selected)?.[0]||visible[0]?.[0]
    for(const a of actions){
      if(a===current)a.setAttribute('aria-current','location')
      else a.removeAttribute('aria-current')
    }
  }
  function schedule(){if(!frame)frame=requestAnimationFrame(sync)}
  nav.addEventListener('click',e=>{
    const jump=e.target.closest('[data-jump]')
    if(!jump||e.button>0||e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return
    const target=document.getElementById(jump.dataset.jump)
    if(!target)return
    e.preventDefault()
    selected=jump
    sync()
    if(jump.tagName==='A'){
      try{history.replaceState(history.state,'',jump.hash)}catch{}
    }
    target.tabIndex=-1
    target.focus({preventScroll:true})
    if(jump.dataset.jump==='overview')window.scrollTo(0,0)
    else target.scrollIntoView({block:'start'})
    schedule()
  },{signal:controller.signal})
  window.addEventListener('scroll',schedule,options)
  window.addEventListener('resize',schedule,options)
  document.addEventListener('turbolinks:before-cache',()=>{controller.abort();delete nav.jpController},{once:true,signal:controller.signal})
  if(typeof ResizeObserver==='function'){
    const observer=new ResizeObserver(schedule)
    observer.observe(nav)
    controller.signal.addEventListener('abort',()=>observer.disconnect(),{once:true})
  }
  sync()
}
