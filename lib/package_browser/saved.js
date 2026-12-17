symbols.download='<path d="M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4"/>'
/* A saved list travels as plain package UUIDs. No profile or account fields. */
function makeBackup(){
  return JSON.stringify({format:'JuliaPackages.saved',version:1,uuids:[...saved].sort()},null,2)+'\n'
}
function restoreList(text){
  if(text.length>4*1024*1024||new TextEncoder().encode(text).length>4*1024*1024)throw Error('Choose a smaller saved list.')
  let payload
  try{payload=JSON.parse(text)}catch{throw Error('This file is not a JuliaPackages saved list.')}
  if(!payload||payload.format!=='JuliaPackages.saved'||payload.version!==1||!Array.isArray(payload.uuids)||payload.uuids.length>60000||
     !payload.uuids.every(id=>typeof id==='string'&&identifier.test(id)))throw Error('The saved list could not be verified. No changes were made.')
  // Keep valid IDs that an older catalog cannot resolve. Names can collide.
  const ids=new Set(payload.uuids),merged=new Set([...saved,...ids])
  const added=merged.size-saved.size
  if(merged.size>60000)throw Error('The combined list would exceed 60,000 IDs. Your list is unchanged.')
  if(added&&!save('saved',[...merged]))throw Error('Device storage is full or unavailable. Your original list is unchanged.')
  for(const id of merged)saved.add(id)
  const missing=[...ids].filter(id=>!byID.has(id)).length
  return `Added ${num(added)}. Already saved ${num(ids.size-added)}.`+(missing?` Kept ${num(missing)} unavailable ${missing===1?'ID':'IDs'} in your list.`:'')
}
function downloadList(){
  const url=URL.createObjectURL(new Blob([makeBackup()],{type:'application/json'}))
  const link=document.createElement('a')
  link.download='JuliaPackages-saved.json';link.href=url
  document.body.append(link);link.click();link.remove()
  setTimeout(()=>URL.revokeObjectURL(url),45000)
}
function savedTools(){
  const eligible=projectRows()
  const pending=[...saved].filter(id=>!byID.has(id))
  const notice=$('unavailable')
  notice.hidden=!pending.length
  notice.innerHTML=pending.length?`<details><summary>${num(pending.length)} saved ${pending.length===1?'ID is':'IDs are'} unavailable in this catalog</summary>
    <p>${pending.length===1?'This ID stays in your exports. Update the catalog to see the package.':'These IDs stay in your exports. Update the catalog to see matching packages.'}</p>
    ${pending.slice(0,20).map(id=>`<div><code>${id}</code><button class="link" data-save="${id}" aria-label="Remove saved ID ${id}">Remove</button></div>`).join('')}
    ${pending.length>20?'<p>Showing the first 20. Export the list to see all IDs.</p>':''}</details>`:''
  $('tools').innerHTML=`<section class="list-tools">
    <div><h3>Move your saved list</h3><p class="caption">Export a file for another device. Importing adds packages and keeps your current list.</p></div>
    <div class="actions">
     <button id="backup" class="secondary" ${saved.size?'':'disabled'}>${icon('download')} Export list</button>
     <button id="restore" class="secondary">Import list</button>
     <input type="file" id="list-file" accept="application/json,.json" hidden>
     <button id="list-text" class="link">Copy or paste</button>
    </div>
    ${saved.size?`<div class="actions project"><button id="project" class="secondary" ${eligible.length?'':'disabled'}>${icon('copy')} Copy Project.toml</button><span class="caption">Includes ${eligible.length} of ${saved.size} saved packages with unambiguous General registry entries.</span></div>`:''}
    <p id="list-message" role="status"></p></section>`
  $('backup').onclick=downloadList
  $('restore').onclick=()=>$('list-file').click()
  $('list-text').onclick=()=>{
    $('list-note').textContent=''
    $('list-input').value=saved.size?makeBackup():''
    $('transfer').showModal();$('list-input').focus();$('list-input').select()
  }
  $('list-file').onchange=async e=>{
    const input=e.currentTarget, f=input.files?.[0]
    if(!f)return
    try{
      if(f.size>4*1024*1024)throw Error('Choose a smaller saved list.')
      const bytes=await f.arrayBuffer()
      let text
      try{text=new TextDecoder('utf-8',{fatal:true}).decode(bytes)}
      catch{throw Error('This file is not valid UTF-8. No changes were made.')}
      const info=restoreList(text)
      if(section==='saved'){resetListView();$('list-message').textContent=info}
      else{updateCounts();message(info)}
    }catch(error){if($('list-message'))$('list-message').textContent=error.message}
    input.value=''
  }
}
function bindTransfer(){
$('transfer-close').onclick=()=>$('transfer').close()
$('transfer-copy').onclick=async()=>{
  if(!saved.size){$('list-note').textContent='Save a package first.';return}
  $('list-input').value=makeBackup()
  await copyText($('list-input').value,'List copied')
  $('list-input').select()
  $('list-note').textContent='This list contains only package IDs. You can paste it on another device.'
}
$('transfer-add').onclick=()=>{
  try{
    const info=restoreList($('list-input').value)
    $('transfer').close()
    resetListView()
    if($('list-message'))$('list-message').textContent=info
  }catch(error){$('list-note').textContent=error.message}
}
}
function projectRows(){
  const selected=[...saved].map(id=>byID.get(id)).filter(p=>p&&instruction(p))
  const names=new Map()
  for(const p of selected)names.set(p.name,(names.get(p.name)||0)+1)
  return selected.filter(p=>names.get(p.name)===1).sort((a,b)=>a.name.localeCompare(b.name))
}

function compareTable(){
  const chosen=[...compared].map(id=>byID.get(id)).filter(Boolean)
  if(!chosen.length)return empty('compare','Compare packages','Choose Compare on up to three packages to see versions, compatibility, license, and usage side by side.')
  return `<div class="compare columns-${chosen.length}"><table aria-label="Compare packages"><thead><tr><th scope="col">Package</th>${chosen.map(p=>`<th scope="col">${avatar(p.by)}<a class="entry-title" href="${detailLink(p)}" data-open-detail="${p.id}">${enc(p.name)}</a><br><button data-compare="${p.id}" class="link" aria-label="Remove ${enc(p.name)} from comparison">Remove</button></th>`).join('')}</tr></thead><tbody>
  ${[['Publisher','by'],['Latest version','version'],['Registry','reg'],['Julia compatibility','compat'],['License','license'],['Stars','stars'],['30-day requests','requests'],['Topic','topic'],['Description','about'],['UUID','id']].map(([name,key])=>`<tr><th scope="row">${name}</th>${chosen.map(p=>`<td>${typeof p[key]==='number'?num(p[key]):enc(p[key]||'—')}</td>`).join('')}</tr>`).join('')}</tbody></table></div>
  <div class="actions" id="compare-actions"><a class="secondary" href="${browsePath}">Browse packages</a><button class="link" data-reset-compare="1">Clear comparison</button></div>`
}
function empty(kind,title,text){
  return `<div class="empty">${icon(kind)}<h2>${enc(title)}</h2><p>${enc(text)}</p><a class="secondary" href="${browsePath}" data-reset="1">Browse packages</a></div>`
}

function listAction(button){
  if(button.id==='project')copyText('[deps]\n'+projectRows().map(p=>p.name+' = "'+p.id+'"').join('\n')+'\n','Project.toml copied')
  if(button.dataset.resetCompare){compared.clear();save('compare',[]);paint()}
}
