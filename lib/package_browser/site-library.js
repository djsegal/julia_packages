// The site uses canonical package links. Local selections never go in the request.
async function enableLibrary(){
  const host=document.querySelector('[data-package-tool]')
  if(!host||host.shadowRoot||host.dataset.loading)return
  const section=host.dataset.packageTool
  if(!['saved','compare','charts'].includes(section))return
  const locationForData=host.dataset.fields
  if(!/^\/catalog\/fields\/(?:charts|library)(?:\.json)?$/.test(locationForData))return
  host.dataset.loading='true'
  try{
    const response=await fetch(locationForData,{mode:'same-origin',credentials:'omit',referrerPolicy:'no-referrer'})
    if(!response.ok)throw Error('Missing catalog')
    const data=await response.json()
    if(!host.isConnected)return
    const rows=data.rows,byID=new Map(),timeline=data.timeline||{observations:[]}
    for(const row of rows){
      if(!identifier.test(row.id)||typeof row.name!=='string'||!/^\/p\/[a-zA-Z0-9._-]+$/.test(row.path)||byID.has(row.id))throw Error('Invalid package')
      if(section==='charts'||saved.has(row.id))indexSearch(row)
      byID.set(row.id,row)
    }
    const root=host.attachShadow({mode:'open'}),$=id=>root.getElementById(id)
    host.dataset.turbolinks='false'
    const cacheKey=stateKey+'return:'+section
    let restored=history.state?.jpLibrary
    if(!restored&&['back_forward','reload'].includes(performance.getEntriesByType('navigation')[0]?.type)){
      try{restored=JSON.parse(sessionStorage.getItem(cacheKey))}catch{}
    }
    const browsePath='/packages'
    const readerBack=()=>'<a class="link" href="/packages">'+icon('back')+' Browse packages</a>'
    const updateCounts=reflect
    let limit=24
    function forgetSelection(){
      if(!restored)return
      restored=null
      try{sessionStorage.removeItem(cacheKey)}catch{}
      try{history.replaceState({...history.state,jpLibrary:null},'')}catch{}
    }
    const resetListView=()=>{forgetSelection();$('query').value='';limit=24;paint()}
    function drawResults(){
      const terms=searchTerms(searchKey($('query').value))
      const results=[]
      for(const id of saved){
        const p=byID.get(id)
        if(!p)continue
        if(!p.search)indexSearch(p)
        if(matchesText(p,terms))results.push(p)
      }
      const sort=$('order').value
      if(sort==='recent')results.reverse()
      else if(sort==='name')results.sort((a,b)=>a.name.localeCompare(b.name,'en'))
      else results.sort((a,b)=>(b[sort]??-1)-(a[sort]??-1))
      $('list').innerHTML=results.slice(0,limit).map(packageRow).join('')||
        (terms.length?'<p class="no-match">No matching saved packages.</p>':empty('save','Your saved list is empty','Select the bookmark on a package or import a list below.'))
      $('total').textContent=num(results.length)+(results.length===1?' package':' packages')
      $('more').hidden=results.length<=limit
      $('more').textContent='Show '+num(Math.min(24,results.length-limit))+' more'
    }
    function paint(){
      reflect()
      if(section==='compare')$('tools').innerHTML=compareTable()
      if(section==='saved'){drawResults();savedTools()}
    }
    __LIBRARY__
    const style=document.createElement('style');style.textContent=webStyles
    const view=document.createElement('div')
    view.className='browser library'
    root.append(style,view)
    photoFallback(root)
    if(section==='charts'){
      view.innerHTML='<div id="reader"></div>'
      displayCharts(restored?.chart)
    }else{
      const title=section==='saved'?'Saved packages':'Compare packages'
      view.innerHTML='<h1>'+title+'</h1><p class="caption">Stored in this browser.</p>'+
        (section==='saved'?'<div class="library-filter"><input type="search" id="query" placeholder="Filter saved" aria-label="Search saved packages"><select id="order" aria-label="Sort saved packages"><option value="recent">Newest first</option><option value="name">Name</option><option value="stars">Stars</option><option value="requests">Requests</option></select></div><div id="total" class="caption" role="status"></div><div id="unavailable" class="notice" hidden></div><div id="results"><div id="list"></div><button id="more" class="more" hidden></button></div>'+__TRANSFER__:'')+
        '<div id="tools"></div>'
      if(section==='saved'){
        bindTransfer()
        $('query').oninput=$('order').onchange=()=>{forgetSelection();limit=24;drawResults()}
        $('more').onclick=()=>{const n=limit;limit+=24;drawResults();$('list').children[n]?.querySelector('a')?.focus()}
      }
      const prior=restored?.saved
      if(section==='saved'&&prior){$('query').value=prior.term;$('order').value=prior.order;limit=prior.limit}
      paint()
      host.addEventListener('jp:refresh',paint)
    }
    root.addEventListener('click',e=>{
      const button=e.target.closest('button,a')
      if(!button)return
      if(button.matches('a[href^="/p/"]')&&plain(e)){
        rememberSource(button.pathname)
        const state={focus:button.pathname,y:scrollY}
        if(section==='charts')state.chart=chartState()
        if(section==='saved')state.saved={term:$('query').value,order:$('order').value,limit}
        try{history.replaceState({...history.state,jpLibrary:state},'')}catch{}
        try{sessionStorage.setItem(cacheKey,JSON.stringify(state))}catch{}
      }
      if(button.dataset.save||button.dataset.compare){
        const row=button.closest('.entry')
        const next=row?.nextElementSibling?.dataset.row||row?.previousElementSibling?.dataset.row
        if(cardAction(button))paint()
        if(next)root.querySelector('[data-save="'+next+'"]')?.focus({preventScroll:true})
        else if(section==='saved')$('query').focus({preventScroll:true})
        return
      }
      listAction(button)
    })
    const last=restored
    if(last)requestAnimationFrame(()=>{
      ;[...root.querySelectorAll('a')].find(a=>a.pathname===last.focus)?.focus({preventScroll:true})
      window.scrollTo(0,last.y)
    })
    host.dataset.ready='true'
  }catch(error){
    const box=document.createElement('div'),retry=document.createElement('button')
    box.textContent='Package data could not be loaded. Your saved list is unchanged. '
    retry.textContent='Try again'
    retry.className='underline'
    retry.onclick=()=>location.reload()
    box.append(retry)
    ;(host.shadowRoot||host).replaceChildren(box)
    host.dataset.ready='error'
    console.error(error)
  }
}
