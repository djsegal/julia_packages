// The site uses the same search terms and text as the offline catalog.
const normalized=text=>String(text||'').normalize('NFKD').replace(/[\u0300-\u036f]/g,'').toLowerCase()
const searchKey=text=>normalized(text.trim()).replace(/\.jl$/,'')
const searchTerms=key=>key.split(/\s+/).filter(Boolean).slice(0,10)
function indexSearch(p){
  p.key=normalized(p.name)
  p.ownerKey=normalized(p.by)
  p.search=[p.key,p.ownerKey,p.id,normalized(p.topic),normalized(p.category),normalized(p.about)].join(' ')
}
const matchesText=(p,terms)=>terms.every(t=>p.search.includes(t))
const prioritize=(a,b)=>b.priority-a.priority||a.name.localeCompare(b.name,'en')
function prioritizePackage(p,order){
  p.priority=(p.general?600:0)+(p.reg?180:0)+(p.stdlib?450:0)+(p.archived?-1000:0)+
    25*Math.log10((p.stars||0)+1)+14*Math.log10((p.requests||0)+1)+(p.key.endsWith('_jll')?-110:0)
  if(order.has(p.name)&&p.general)p.priority+=10000-order.get(p.name)*50
}
function scorePackage(p,query,tokens){
  return (p.key===query||p.id===query?10000:p.key.startsWith(query)?2200:p.key.includes(query)?1700:p.ownerKey===query?1350:p.ownerKey.startsWith(query)?1000:0)+
      (p.general?270:0)+(p.archived?-250:0)+Math.log10(1+(p.stars||0))*24+Math.log10(1+(p.requests||0))*15+tokens.filter(t=>p.key.includes(t)).length*45
}
const relevance=(a,b)=>b.score-a.score||prioritize(a,b)
function matchLabels(exact,broader){
  return [num(exact)+(exact===1?' exact name':' exact names'),
    num(broader)+(broader===1?' broader match':' broader matches')]
}

// The offline indexer uses these same predicates in Node.
if(typeof module==='object'&&module.exports)module.exports={normalized,searchKey,searchTerms,indexSearch,matchesText,prioritizePackage,scorePackage,relevance}
