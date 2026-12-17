// Rails owns search, pagination, and canonical URLs. Reuse the app's package controls.
const photoSource=login=>letters.test(login)?'/publisher-photos/'+encodeURIComponent(login):'',alternateGuide=()=>''
const rowLink=p=>p.path,detailLink=p=>p.path,ownerLink=p=>p.ownerPath
let active,byID=new Map(),toastTimer
function message(text){
  let toast=document.querySelector('[data-jp-toast]')
  if(!toast){
    toast=document.createElement('div')
    toast.dataset.jpToast='';toast.setAttribute('role','status')
    toast.style.cssText='position:fixed;bottom:20px;left:50%;transform:translateX(-50%);background:#282542;color:white;padding:12px 20px;max-width:90vw;width:max-content;border-radius:12px;z-index:80;font:14px system-ui'
    document.body.append(toast)
  }
  clearTimeout(toastTimer)
  toast.hidden=false;toast.textContent=text
  toastTimer=setTimeout(()=>toast.hidden=true,2300)
}
function reflect(){
  for(const field of document.querySelectorAll('[data-compare-count]'))field.textContent=compared.size?'\u00a0('+compared.size+')':''
  for(const field of document.querySelectorAll('[data-saved-count]'))field.textContent=saved.size?'\u00a0('+saved.size+')':''
  for(const b of document.querySelectorAll('button[data-save-package]')){
    if(!identifier.test(b.dataset.savePackage))continue
    const kept=saved.has(b.dataset.savePackage)
    b.textContent=kept?'Saved ✓':'Save'
    b.setAttribute('aria-pressed',String(kept))
    b.title=kept?'Remove from saved packages':'Save in this browser'
    b.parentElement.hidden=false
    const link=b.parentElement.parentElement.querySelector('[data-view-saved]')
    if(link)link.hidden=!kept
  }
  for(const button of document.querySelectorAll('button[data-compare-package]')){
    const id=button.dataset.comparePackage
    if(!identifier.test(id))continue
    const chosen=compared.has(id)
    button.parentElement.hidden=false
    button.setAttribute('aria-pressed',String(chosen))
    button.textContent=chosen?'Added ✓':'Compare'
    button.title=chosen?'Remove from comparison':'Add to comparison'
    const link=button.parentElement.parentElement.querySelector('[data-view-comparison]')
    if(link)link.hidden=!chosen
  }
  const scope=document.querySelector('[data-browser-host]')?.shadowRoot
  if(scope)refreshButtons(scope)
  for(const a of document.querySelectorAll('[data-list-compare]')){
    a.hidden=!compared.size
    a.textContent='Review comparison ('+compared.size+')'
  }
}
function backLink(){
  const link=document.querySelector('[data-browser-back]')
  if(!link)return
  try{
    const record=history.state?.jpOrigin||JSON.parse(sessionStorage.getItem(stateKey+'back'))
    if(!record||record.to!==location.pathname)return
    const source=new URL(record.from,location.origin)
    if(source.origin!==location.origin||!/^\/(?:packages|[pu]\/[a-zA-Z0-9._-]+|app\/|saved|charts|compare\/selection)$/.test(source.pathname))return
    const previous=new URL(document.referrer)
    if(previous.origin!==source.origin||previous.pathname!==source.pathname)return
    try{history.replaceState({...history.state,jpOrigin:record},'')}catch{}
    link.href=source.href
    link.textContent=({'/packages':'Back to results','/app/':'Back to app','/charts':'Back to charts','/saved':'Back to saved','/compare/selection':'Back to comparison'})[source.pathname]||(source.pathname.startsWith('/u/')?'Back to publisher':'Back to package')
    link.hidden=false
    link.style.cssText='display:inline-flex;min-height:44px;align-items:center;gap:6px'
    link.onclick=e=>{if(plain(e)&&history.length>1){e.preventDefault();history.back()}}
  }catch{}
}
function plain(e){return !e.metaKey&&!e.ctrlKey&&!e.shiftKey&&!e.altKey&&e.button===0}
function enhance(){
  const table=document.getElementById('packages_table')
  if(!table||table.dataset.enhanced)return
  const scroller=table.closest('[data-search-results]')||document.scrollingElement
  let host,scope,list,detail,pane,peek=false,startY=0
  function select(p,focus=false){
    active=p
    for(const entry of list.children){
      const on=entry.dataset.row===p.id
      entry.classList.toggle('chosen',on)
      const a=entry.querySelector('.choose')
      if(on)a.setAttribute('aria-current','true')
      else a.removeAttribute('aria-current')
    }
    detail.innerHTML=quickCard(p)
    detail.scrollTop=0
    pane.classList.toggle('viewing',peek)
    host.toggleAttribute('data-peek',peek)
    if(focus){
      const target=detail.querySelector(peek?'[data-up]':'[data-open-detail]')
      target.focus({preventScroll:true})
      if(peek)host.scrollIntoView({block:'start'})
    }
  }
  function restore(){
    let state=history.state?.jpBrowse
    // Turbolinks can replace the entry during a full document load.
    const visit=performance.getEntriesByType('navigation')[0]?.type
    if(!state&&['reload','back_forward'].includes(visit)){
      try{state=JSON.parse(sessionStorage.getItem(stateKey+'results'))}catch{}
    }
    if(!state||state.url!==location.href||!byID.has(state.id))return
    peek=state.peek&&host.clientWidth<800;startY=state.startY
    select(byID.get(state.id))
    requestAnimationFrame(()=>{
      if(state.focus)detail.querySelector('[data-open-detail]')?.focus({preventScroll:true})
      scroller.scrollTop=state.y
    })
  }
  function record(focus=false){
    const jpBrowse={url:location.href,id:active.id,peek,y:scroller.scrollTop,startY,focus}
    try{history.replaceState({...history.state,jpBrowse},'')}catch{}
    try{sessionStorage.setItem(stateKey+'results',JSON.stringify(jpBrowse))}catch{}
  }
  function up(){
    peek=false;pane.classList.remove('viewing');host.removeAttribute('data-peek')
    list.querySelector('.chosen .choose')?.focus({preventScroll:true})
    scroller.scrollTop=startY;record()
  }
  function wire(){
    host=document.createElement('div')
    host.dataset.browserHost=''
    host.dataset.turbolinks='false'
    host.style.cssText='display:block;min-width:0;scroll-margin-top:78px'
    const panel=table.closest('[data-package-list-panel]')
    table.before(host)
    scope=host.attachShadow({mode:'open'})
    const style=document.createElement('style');style.textContent=webStyles
    scope.append(style)
    pane=document.createElement('div')
    pane.className='browser'
    pane.innerHTML='<div id="workspace"><div id="results"><div id="list"></div><button id="more" hidden type="button"></button></div><aside id="detail" aria-label="Package preview"></aside></div>'
    scope.append(pane)
    list=scope.getElementById('list')
    detail=scope.getElementById('detail')
    photoFallback(scope)
    panel.style.overflow='visible'
    panel.dataset.preview='true'
    scope.addEventListener('keydown',e=>{
      if(e.key==='Escape'&&peek){e.preventDefault();up();return}
      const a=e.target.closest('a.choose')
      if(!a||!['ArrowDown','ArrowUp'].includes(e.key))return
      e.preventDefault()
      const row=a.closest('.entry')
      const next=e.key==='ArrowDown'?row.nextElementSibling:row.previousElementSibling
      next?.querySelector('a.choose')?.focus()
    })
    scope.addEventListener('click',e=>{
      const button=e.target.closest('a,button')
      if(!button)return
      if(button.hasAttribute('data-up')){up();return}
      if(button.matches('a.choose')&&plain(e)){
        e.preventDefault()
        startY=scroller.scrollTop
        peek=host.clientWidth<800
        select(byID.get(button.closest('.entry').dataset.row),e.detail===0||peek)
        record()
        return
      }
      if(button.hasAttribute('data-open-detail')&&plain(e)){
        record(true)
        rememberSource(button.pathname)
      }
      const changed=cardAction(button)
      if(changed)reflect()
    })
    const resized=new ResizeObserver(()=>{
      if(host.clientWidth>=800&&peek){peek=false;pane.classList.remove('viewing');host.removeAttribute('data-peek')}
    })
    resized.observe(host)
    document.addEventListener('turbolinks:before-cache',()=>{
      resized.disconnect()
      observer.disconnect()
      host.remove()
      table.hidden=false
      delete table.dataset.enhanced
      delete table.dataset.restored
      panel.style.overflow=''
      delete panel.dataset.preview
    },{once:true})
  }
  function render(){
    function fallback(){
      if(host)host.hidden=true
      table.hidden=false
      byID.clear()
      active=undefined
    }
    const records=[]
    const ids=new Set()
    for(const node of table.children){
      if(!node.dataset.packageCard)return fallback()
      let p
      try{p=JSON.parse(node.dataset.packageCard)}catch{return fallback()}
      if(!p||!identifier.test(p.id)||ids.has(p.id)||typeof p.name!=='string'||
         !/^\/p\/[a-zA-Z0-9._-]+$/.test(p.path)||!/^\/[^/\\]/.test(p.ownerPath))return fallback()
      records.push(p)
      ids.add(p.id)
    }
    if(!records.length)return fallback()
    byID=new Map(records.map(p=>[p.id,p]))
    if(!host)wire()
    host.hidden=false
    active=byID.get(active?.id)||records[0]
    list.innerHTML=records.map(packageRow).join('')
    select(active)
    table.hidden=true
    table.dataset.enhanced='true'
    if(!table.dataset.restored){restore();table.dataset.restored='true'}
  }
  const observer=new MutationObserver(render)
  render()
  if(host)observer.observe(table,{childList:true})
}
document.addEventListener('click',e=>{
  const button=e.target.closest('button[data-save-package]')
  if(button){cardAction(button);reflect();return}
  const choice=e.target.closest('button[data-compare-package]')
  if(choice){toggleID('compare',choice.dataset.comparePackage);reflect();return}
  const link=e.target.closest('a[href^="/p/"],a[href^="/u/"]')
  if(link&&plain(e)&&link.pathname!==location.pathname)rememberSource(link.pathname)
})
function activateBrowser(){
  syncLists()
  for(const note of document.querySelectorAll('[data-guide-caveat]')){
    note.textContent=guideCaveat
    note.hidden=false
  }
  backLink()
  bindPackageSections()
  enableLibrary()
  enhance()
  reflect()
}
document.addEventListener('turbolinks:load',activateBrowser)
function refreshWebLists(){
  syncLists()
  reflect()
  document.querySelector('[data-package-tool]')?.dispatchEvent(new Event('jp:refresh'))
}
window.addEventListener('pageshow',refreshWebLists)
window.addEventListener('storage',e=>{if(!e.key||[stateKey+'saved',stateKey+'compare'].includes(e.key))refreshWebLists()})
activateBrowser()
