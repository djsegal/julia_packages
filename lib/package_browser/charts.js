// Public, dated observations. A repository with two reported counts contributes a range.
const observed=point=>new Date(point.time).toLocaleString('en-US',{timeZone:'UTC',month:'short',day:'numeric',hour:'2-digit',minute:'2-digit',hour12:false})+' UTC'
const rangeText=p=>num(p.low)+(p.high===p.low?'':'–'+num(p.high))
function chartState(){
  return {index:Number($('day')?.value),stars:$('bucket')?.value,term:$('tie-search')?.value,limit:Number($('tie-results')?.dataset.limit)||12,search:$('package-search')?.value}
}
function plot(key,title,points,ink,read){
  const values=points.map(p=>p[key])
  const low=Math.min(...values),high=Math.max(...values)
  const first=Date.parse(points[0].time),last=Date.parse(points.at(-1).time)
  const x=i=>18+490*(Date.parse(points[i].time)-first)/(last-first||1)
  const y=v=>132-105*(v-low)/(high-low||1)
  const stroke=values.map((v,i)=>[x(i),y(v)].join(',')).join(' ')
  const painted=points.map((p,i)=>`<circle cx="${x(i)}" cy="${y(p[key])}" r="4.3" data-point="${i}"><title>${observed(p)} · ${read(p)}</title></circle>`).join('')
  return `<section class="pane trend" style="--series:${ink}">
   <h2>${title}</h2><strong id="metric-${key}"></strong><p id="note-${key}" class="caption"></p>
   <svg viewBox="0 0 530 155" role="img" aria-label="${title} from ${read(points[0])} to ${read(points.at(-1))}. Observed values in the table below." data-plot>
    <defs><linearGradient id="t-${key}" x1="0" x2="0" y1="0" y2="1"><stop stop-color="currentColor" stop-opacity=".18"/><stop offset="100%" stop-color="currentColor" stop-opacity="0"/></linearGradient></defs>
    <path d="M18 27H508 M18 79H508 M18 132H508" class="grid"/>
    <polygon points="18,149 ${stroke} 508,149" fill="url(#t-${key})" stroke="none"/>
    <polyline points="${stroke}" stroke-width="3.2" fill="none"/>${painted}</svg>
   <div class="axis"><span>Dec 13</span><span>Dec 17</span><span>Dec 21</span></div>
   <p class="caption">Scale ${num(low)}–${num(high)}${key==='low'?' · Lower estimates plotted':''}</p>
   </section>`
}
function creations(p){
  let sum=0
  const peak=Math.max(...p.created.map(a=>a[1]))
  return `<section class="pane created">
    <h2>When these repositories started</h2>
    <p class="caption">Creation year of repositories in the ${enc(data.date)} catalog. This includes only repositories still represented in that snapshot.</p>
    <div class="histogram">${p.created.map(([year,n])=>{
      sum+=n
      return `<button type="button" data-year="${year}" data-n="${n}" data-sum="${sum}" aria-label="${year}, ${num(n)} created" style="--height:${100*n/peak}%"><span></span></button>`
    }).join('')}</div>
    <div class="axis"><span>${p.created[0][0]}</span><span>${p.created.at(-1)[0]}</span></div>
    <p id="year-note" role="status"></p><p class="caption">${num(sum)} known dates · ${num(p.repos-sum)} unavailable · 2026 is partial.</p>
  </section>`
}
function showTies(prior){
  const buckets=starBuckets(rows)
  const select=$('bucket'),search=$('package-search'),filter=$('tie-search'),area=$('tie-results'),more=$('tie-more')
  const entries=[...buckets.keys()].sort((a,b)=>(b??-1)-(a??-1))
  const ties=entries.filter(n=>n!==null&&buckets.get(n).length>1)
  const counts=entries.filter(n=>n!==null)
  const high=ties.filter(n=>n>=1000)
  const one=high.filter(n=>new Set(buckets.get(n).map(repositoryKey)).size===1)
  $('tie-summary').textContent=num(rows.length)+' packages · '+num(counts.length)+' counts · '+num(ties.length)+' ties · '+num(buckets.get(null)?.length||0)+' missing counts'
  $('tie-reading').textContent=high.length?one.length+' of '+high.length+' ties at 1,000 stars or more are packages sharing a repository.':'Packages can share a repository or tie by coincidence.'
  const label=k=>k===null?'No count':num(k)+(k===1?' star':' stars')
  function options(keys,selected){
    select.innerHTML=keys.map(n=>`<option value="${n}">${label(n)} · ${num(buckets.get(n).length)} ${buckets.get(n).length===1?'package':'packages'}</option>`).join('')
    select.disabled=keys.length===0
    if(keys.map(String).includes(String(selected)))select.value=String(selected)
  }
  let members=[],audit=null
  function redraw(limit=12){
    const term=normalized(filter.value.trim())
    const matches=term?members.filter(p=>p.key.includes(term)||p.ownerKey.includes(term)||p.id.includes(term)):members
    area.dataset.limit=limit
    const signals={repository:'Same repository',publisher:'Same publisher',name:'Same name',similar:'Similar name'}
    area.innerHTML=matches.slice(0,limit).map(p=>{
      const flags=audit?[...audit.mark.get(p.id)].filter(k=>k!=='publisher'||!audit.mark.get(p.id).has('repository')):[]
      const repo=(p.repo||'').replace(/^https:\/\/(?:github\.com\/)?/,'')
      return `<a class="peer" data-open-detail="${p.id}" href="${detailLink(p)}">
        ${avatar(p.by)}<span><strong>${enc(p.name)}</strong><small>${enc(repo||p.by||'Repository unavailable')}${p.folder?' · '+enc(p.folder):''}</small>
        ${p.reg?`<small>${enc(p.reg)}${p.version?' · v'+enc(p.version):''}</small>`:''}</span>
        <span class="peer-tags">${flags.map(k=>`<span class="tag">${signals[k]}</span>`).join('')}</span>${icon('arrow')}</a>`
    }).join('')||'<p class="caption">No packages match this filter.</p>'
    more.hidden=matches.length<=limit
    more.textContent='Show '+num(Math.min(36,Math.max(0,matches.length-limit)))+' more'
    more.onclick=()=>{redraw(limit+36);area.children[limit]?.focus()}
  }
  function change(limit){
    const k=select.value==='null'?null:Number(select.value)
    members=select.disabled?[]:[...buckets.get(k)].sort((a,b)=>repositoryKey(a).localeCompare(repositoryKey(b))||a.key.localeCompare(b.key))
    audit=members.length&&k!==null?analyzeStars(members):null
    const n=members.length
    $('bucket-count').textContent=n?label(k)+' · '+num(n)+(n===1?' package':' packages')+(audit?' · '+num(audit.repos)+(audit.repos===1?' repository':' repositories')+' · '+num(audit.owners)+(audit.owners===1?' publisher':' publishers'):''):'No matching star counts'
    $('bucket-note').textContent=!n?'Try a different name, publisher, or exact count.':k===null?'Missing counts stay separate from zero.':n===1?'This count occurs once in this catalog.':
     (audit.oneRepo?'These packages share one repository. Its stars count once.':audit.oneOwner?'These packages have a common publisher across repositories.':'Different repositories can have the same number of stars.')+
      (audit.oneName?' Every package has the same name.':audit.count.name?' Some names repeat.':'')
    filter.hidden=n<5
    redraw(limit)
  }
  function findCounts(selected){
    const term=normalized(search.value.trim())
    const numeric=/^\d+$/.test(term.replaceAll(',',''))
    const hits=!term?entries:entries.filter(k=>numeric?k===Number(term.replaceAll(',','')):buckets.get(k).some(p=>p.key.includes(term)||p.ownerKey.includes(term)))
    options(hits,selected)
  }
  search.value=prior?.search||''
  filter.value=prior?.term||''
  findCounts(prior?.stars??(buckets.has(1443)?1443:ties[0]))
  change(prior?.limit)
  select.onchange=()=>{filter.value='';change()}
  search.oninput=()=>{filter.value='';findCounts();change()}
  filter.oninput=()=>redraw()
  for(const button of $('buckets').querySelectorAll('[data-count]')){
    const number=Number(button.dataset.count)
    button.hidden=!buckets.has(number)
    button.onclick=()=>{search.value='';filter.value='';options(entries,number);change()}
  }
}
function displayCharts(prior){
  const points=timeline.observations,activePoint=points.find(p=>p.pin===data.snapshot)
  const header='Catalog charts'
  $('reader').innerHTML=`<div class="guide-head">${readerBack()}<a class="link" href="#buckets" data-ties>Explore star counts ${icon('arrow')}</a></div>
  ${points.length?`<div class="charts">
  <header class="chart-title"><h1>${header}</h1><p>December 13–21, 2026 · ${points.length} catalog snapshots · One count per repository</p></header>
  <div class="pane date-control"><label for="day">Snapshot <output id="asof"></output></label><input id="day" type="range" min="0" max="${points.length-1}" value="${prior?.index??(activePoint?points.indexOf(activePoint):points.length-1)}"></div>
  <div class="series">${plot('repos','Repositories',points,'var(--brand)',p=>num(p.repos))}${plot('low','Total stars',points,'var(--teal)',rangeText)}</div>
  <div class="series">
  ${activePoint?.created?creations(activePoint):''}
  <section class="pane methodology"><h2>Reading the totals</h2>
    <p id="same-repos"></p>
    <p>Catalog coverage changes as repositories enter and leave. Observations can lag behind changes on the hosting site.</p>
    <p id="range-note"></p>
    <details><summary>All observations</summary>
     <div class="data-table"><table><thead><tr><th>Dec · UTC</th><th>Repos</th><th>With counts</th><th>Stars</th></tr></thead><tbody>
      ${points.map(v=>`<tr><td>${observed(v).replace('Dec ','').replace(' UTC','')}</td><td>${num(v.repos)}</td><td>${num(v.covered)}</td><td>${rangeText(v)}</td></tr>`).join('')}
     </tbody></table></div></details>
  </section></div>`:'<div class="charts"><div class="chart-title"><h1>Catalog charts</h1><p>Historical counts are unavailable for this catalog.</p></div>'}
  <section id="buckets" class="pending pane" tabindex="-1">
   <h2>Explore star counts</h2>
   <p class="caption">Catalog from ${enc(data.date)} · <span id="tie-summary"></span></p>
   <p id="tie-reading"></p>
   <div class="tie-tools"><label>Find a count<input id="package-search" type="search" placeholder="Name, owner, or stars"></label>
   <label>Exact count<select id="bucket"></select></label></div>
   <div class="actions tie-examples"><button class="link" data-count="1443">CUDA packages</button><button class="link" data-count="739">Different publishers</button><button class="link" data-count="34">Repeated names</button><button class="link" data-count="0">Zero stars</button></div>
   <h3 id="bucket-count" role="status"></h3><p class="caption" id="bucket-note"></p>
   <input id="tie-search" type="search" placeholder="Filter this group" aria-label="Filter this group">
   <div id="tie-results"></div><button id="tie-more" class="more" hidden></button>
   <details><summary>What the labels mean</summary><p>Labels compare entries within a single count. Similar names share a normalized spelling, or differ by one character in names of at least five letters. Suffixes like _jll are ignored in that comparison. Equal stars, similar names and publisher labels do not establish an identity or organization membership. Each package keeps its own UUID.</p></details>
  </section></div>`
  function at(index){
    const p=points[index]
    $('day').value=index
    $('asof').textContent=observed(p)
    $('day').setAttribute('aria-valuetext',observed(p))
    $('metric-repos').textContent=num(p.repos)
    $('note-repos').textContent=num(p.packages)+' packages · '+num(p.missingRepo)+' without a repository link'
    $('metric-low').textContent=rangeText(p)
    $('note-low').textContent=num(p.covered)+' repositories with counts · '+num(p.unrated)+' missing'
    $('same-repos').textContent='The same '+num(timeline.constantRepositories)+' repositories have a single known count in all ten snapshots. They account for '+num(p.matched)+' stars at the selected time.'
    $('range-note').textContent='The range uses the smallest and largest observations for '+num(p.multi)+' repositories with conflicting counts. Missing counts are excluded.'
    for(const dot of $('reader').querySelectorAll('[data-point]'))dot.classList.toggle('picked',Number(dot.dataset.point)===index)
  }
  if(points.length){
    at(Number($('day').value))
    $('day').oninput=e=>at(Number(e.target.value))
  }
  for(const dot of $('reader').querySelectorAll('[data-point]'))dot.onclick=()=>at(Number(dot.dataset.point))
  const yrs=$('reader').querySelectorAll('[data-year]')
  for(const b of yrs){
    b.onfocus=b.onmouseenter=b.onclick=()=>{
      for(const q of yrs)q.setAttribute('aria-pressed',String(q===b))
      $('year-note').textContent=b.dataset.year+' · '+num(Number(b.dataset.n))+' created · '+num(Number(b.dataset.sum))+' through that year'
    }
  }
  yrs[yrs.length-1]?.onclick()
  $('reader').querySelector('[data-ties]').onclick=e=>{e.preventDefault();$('buckets').focus();$('buckets').scrollIntoView()}
  showTies(prior)
}
