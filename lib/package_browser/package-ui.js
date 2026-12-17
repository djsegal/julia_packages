'use strict'
const enc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const num=n=>Number.isFinite(n)?n.toLocaleString('en-US'):'—'
const small=n=>n>=1000000?(n/1000000).toFixed(1)+'m':n>=1000?(n/1000).toFixed(1)+'k':num(n)
const symbols={
 save:'<path d="M5 5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16l-7-5-7 5z"/>',
 star:'<path d="m12 2 3 6.4 7 1-5 5 1.2 7L12 18l-6.2 3.4L7 14.4l-5-5 7-1z"/>',
 copy:'<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M15.5 5V4a2 2 0 0 0-2-2H5a3 3 0 0 0-3 3v9a2 2 0 0 0 2 2h1"/>',
 compare:'<rect x="3" y="4" width="7" height="16" rx="1.5"/><rect x="14" y="4" width="7" height="16" rx="1.5"/>',
 arrow:'<path d="m9 6 6 6-6 6"/>',back:'<path d="M20 12H4m7-7-7 7 7 7"/>',
 external:'<path d="M14 4h6v6M20 4l-9 9M9 5H5a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4"/>',
 check:'<path d="m4 12 5 5 11-11"/>',
 box:'<path d="m12 2 9 5v10l-9 5-9-5V7zM3 7l9 5 9-5M12 12v10"/>'
}
const icon=name=>`<svg viewBox="0 0 24 24" aria-hidden="true">${symbols[name]}</svg>`
const stateKey='jp-browser-1:'
function rememberSource(to){
  try{
    sessionStorage.setItem(stateKey+'back',JSON.stringify({from:location.pathname+location.search+location.hash,to}))
  }catch{}
}
let localAvailable=true
function load(key,fallback){
  try{return JSON.parse(localStorage.getItem(stateKey+key)??'null')??fallback}catch{localAvailable=false;return fallback}
}
function save(key,value){
  try{localStorage.setItem(stateKey+key,JSON.stringify(value));return true}
  catch{localAvailable=false;return false}
}
const letters=/^[a-zA-Z0-9_-]{1,39}$/
const identifier=/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/
function readList(key,limit=60000){
  const list=load(key,[])
  return new Set(Array.isArray(list)?list.filter(id=>typeof id==='string'&&identifier.test(id)).slice(0,limit):[])
}
const saved=readList('saved'),compared=readList('compare',3)
const photoPath=login=>letters.test(login)?'/app/photos/'+encodeURIComponent(login):''
function avatar(name,size=''){
  const full=String(name||''), pair=(full.split('/').pop()||'').slice(0,2).toUpperCase()
  const src=photoSource(full)
  return `<span class="avatar ${size}" data-photo="${enc(full)}" aria-hidden="true">${pair?enc(pair):icon('box')}${src?`<img src="${enc(src)}" alt="" loading="lazy" decoding="async" referrerpolicy="no-referrer">`:''}</span>`
}
function photoFallback(container){
  container.addEventListener('load',e=>{
    if(e.target instanceof HTMLImageElement && e.target.closest('.avatar') && e.target.naturalWidth) e.target.classList.add('loaded')
  },true)
  container.addEventListener('error',e=>{if(e.target instanceof HTMLImageElement&&e.target.closest('.avatar'))e.target.remove()},true)
}
async function copyText(text,notice){
  if(!text)return
  try{
    if(navigator.clipboard&&navigator.clipboard.writeText)await navigator.clipboard.writeText(text)
    else throw new Error('use selection')
  }catch{
    const field=document.createElement('textarea')
    field.value=text;field.setAttribute('readonly','');field.style.cssText='position:fixed;left:2px;bottom:2px;opacity:.001'
    document.body.append(field);field.select()
    const done=document.execCommand('copy')
    field.remove()
    if(!done){window.prompt('Copy this text',text);return}
  }
  message(notice)
}
function saveButton(p){
  const has=saved.has(p.id)
  return `<button type="button" class="icon" data-save="${p.id}" data-name="${enc(p.name)}" aria-pressed="${has}" title="${has?'Remove from saved':'Save package'}" aria-label="${has?'Unsave':'Save'} ${enc(p.name)}">${icon('save')}</button>`
}
function packageRow(p){
  return `<article class="entry ${p.id===active?.id?'chosen':''}" data-row="${p.id}">${avatar(p.by)}
  <a class="choose" href="${enc(rowLink(p))}" ${p===active?'aria-current="true"':''}>
  <span class="line"><strong class="entry-title">${enc(p.name)}</strong>${p.version?`<span class="tag">v${enc(p.version)}</span>`:''}${p.archived?'<span class="tag">Archived</span>':''}</span>
  <span class="trunc">${enc(p.about||p.topic||p.category||p.reg||'No description available')}</span>
  <span class="tags">${p.by?`<span class="by">${enc(p.by)}</span>`:''}${Number.isFinite(p.stars)?`<span title="${num(p.stars)} repository stars">${icon('star')} ${small(p.stars)}</span>`:''}${p.topic?`<span>${enc(p.topic)}</span>`:''}</span></a>
  ${saveButton(p)}</article>`
}
function instruction(p){
  if(p.extra?.check||!p.install||!p.general||p.archived||p.conflict||!/^[a-zA-Z][a-zA-Z0-9_]*$/.test(p.name)||!identifier.test(p.id))return ''
  return `import Pkg\nPkg.add(Pkg.PackageSpec(name="${p.name}", uuid="${p.id}"))`
}
function syncLists(){
  if(!localAvailable)return
  for(const [key,set,limit] of [['saved',saved,60000],['compare',compared,3]]){
    const newest=readList(key,limit)
    if(!localAvailable)return
    set.clear()
    newest.forEach(id=>set.add(id))
  }
}
function toggleID(key,id){
  if(!identifier.test(id))return
  syncLists()
  const list=key==='saved'?saved:compared
  const was=list.has(id)
  if(!was&&key==='saved'&&list.size>=60000){message('Your list already has 60,000 IDs. Remove one before saving another.');return}
  if(!was&&key==='compare'&&list.size>=3){message('Remove one package before comparing another.');return}
  if(was)list.delete(id);else list.add(id)
  const wrote=save(key,[...list])
  if(!wrote)message(key==='saved'?'Changes are available for this session only.':'Comparison is available for this session only.')
  else message(key==='saved'?(was?'Removed from saved':'Saved on this device'):(was?'Removed from comparison':'Added to comparison'))
  return true
}
function refreshButtons(root){
  for(const b of root.querySelectorAll('button[data-save]')){
    const yes=saved.has(b.dataset.save)
    b.setAttribute('aria-pressed',String(yes))
    if(b.classList.contains('icon')){
      b.title=yes?'Remove from saved':'Save package'
      b.setAttribute('aria-label',(yes?'Unsave ':'Save ')+b.dataset.name)
    }
  }
  for(const b of root.querySelectorAll('button.compare-toggle[data-compare]')){
    const on=compared.has(b.dataset.compare)
    b.setAttribute('aria-pressed',String(on))
    b.innerHTML=compareText(on)
  }
}
function cardAction(button){
  const d=button.dataset
  if(d.save||d.savePackage)return toggleID('saved',d.save||d.savePackage)?'saved':'none'
  if(d.compare)return toggleID('compare',d.compare)?'compare':'none'
  if(d.copy){
    const p=byID.get(d.copy)
    if(p)copyText(instruction(p),'Julia command copied')
    return 'copy'
  }
}
const prettyDate=d=>d?new Date(d+'T00:00:00Z').toLocaleDateString('en-US',{year:'numeric',month:'short',day:'numeric',timeZone:'UTC'}):''
const compareText=on=>icon(on?'check':'compare')+(on?'In comparison':'Compare')
function compareButton(p){
  const on=compared.has(p.id)
  return `<button type="button" class="link compare-toggle" data-compare="${p.id}" aria-pressed="${on}">${compareText(on)}</button>`
}
function publisher(p){
  return p.by?`<a class="link detail-owner" href="${enc(ownerLink(p))}">${enc(p.by)} ${icon('arrow')}</a>`:''
}
function identity(p,heading){
  return `<div class="dhead"><div class="cluster">${avatar(p.by,'big')}<div><${heading}>${enc(p.name)}</${heading}>${publisher(p)}</div></div>${saveButton(p)}</div>`
}
function caution(p){
  const notes=[]
  if(p.archived)notes.push('This repository is archived.')
  if(p.conflict)notes.push('Registry versions disagree. Check the source before installing.')
  else if(p.extra?.check)notes.push('Check the source before installing. The catalog could not confirm the package identity.')
  return notes.length?`<p class="warning">${notes.join(' ')}</p>`:''
}
function metrics(p){
  return `<div class="metrics">${[['Latest version',p.version||'—'],['Stars',num(p.stars)],['30-day requests',num(p.requests)]].map(([label,n])=>`<div><small>${label}</small><strong>${enc(n)}</strong></div>`).join('')}</div>`
}
function facts(items){
  return `<dl>${items.filter(a=>a[1]).map(([label,value])=>`<dt>${enc(label)}</dt><dd>${enc(value)}</dd>`).join('')}</dl>`
}
const registry=p=>p.reg||(p.stdlib?'Standard library':'Unregistered')
const shortSummary=p=>enc(p.about||p.topic||'No description available.')
function quickCard(p){
  const install=instruction(p)
  return `<button class="link mobile-only" data-up="1">${icon('back')} Back to results</button>
    ${identity(p,'h2')}
    <p>${shortSummary(p)}</p>
    ${metrics(p)}
    ${caution(p)}
    <div class="actions quick">
      <a class="primary" data-open-detail="${p.id}" href="${enc(detailLink(p))}">View details ${icon('arrow')}</a>
      ${install?`<button class="secondary" data-copy="${p.id}" aria-label="Copy install command">${icon('copy')} Copy command</button>`:''}
    </div>
    ${facts([['Registry',registry(p)],['Julia compatibility',p.compat],['Last push',prettyDate(p.pushed)],['Folder',p.folder]])}
    <div class="actions minor">${compareButton(p)}${manualLink(p,true)}</div>`
}
function manualLink(p,compact=false){
  const url=p.extra?.guide?.[0]
  if(!url||!/^https:\/\/[a-z0-9.-]+\.[a-z]{2,}\/[A-Za-z0-9._~+%/-]*$/i.test(url))return ''
  const cls=compact?'link guide-link':'secondary'
  const alternate=alternateGuide(p,url,cls)
  if(alternate)return alternate
  return `<a class="${cls}" href="${enc(url)}" target="_blank" rel="noopener noreferrer">Official guide ${icon('external')}</a>`
}
const guideCaveat='The official guide may cover another version.'
