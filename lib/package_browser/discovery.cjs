'use strict'
const {indexSearch,searchKey,searchTerms,matchesText,prioritizePackage,scorePackage,relevance}=require('./search.js')

// Use the browser ranking for the website. Each row contributes at most once per search.
function indexNames(rows,picks=[]){
  const order=new Map(picks.map((name,i)=>[name,i]))
  const names=new Map()
  for(const p of rows){
    indexSearch(p)
    prioritizePackage(p,order)
    if(searchKey(p.name)!==p.key)continue
    if(!names.has(p.key))names.set(p.key,{terms:searchTerms(p.key),exact:0,hits:[]})
    names.get(p.key).exact++
  }
  // A three-character prefix prunes impossible hits. matchesText makes the final decision.
  const starts=new Map(),short=[]
  for(const [key,entry] of names){
    const prefix=entry.terms[0]?.slice(0,3)||''
    if(prefix.length<3){short.push(key);continue}
    if(!starts.has(prefix))starts.set(prefix,[])
    starts.get(prefix).push(key)
  }
  for(const p of rows){
    const found=new Set()
    function count(key){
      const entry=names.get(key)
      if(matchesText(p,entry.terms))entry.hits.push(p)
    }
    for(const key of short)count(key)
    for(let i=0;i+3<=p.search.length;i++){
      const prefix=p.search.slice(i,i+3)
      const keys=starts.get(prefix)
      if(keys&&!found.has(prefix)){
        found.add(prefix)
        for(const key of keys)count(key)
      }
    }
  }
  return names
}
function rankedMatches(rows,picks){
  const found=[]
  for(const [key,{terms,hits,exact}] of indexNames(rows,picks)){
    if(hits.length<=exact)continue
    for(const p of hits)p.score=scorePackage(p,key,terms)
    hits.sort(relevance)
    found.push([key,exact,hits.map(p=>p.id)])
  }
  return found
}
function discoveryCounts(rows){
  const names=indexNames(rows)
  return rows.map(p=>{
    const n=names.get(p.key)
    return n&&n.hits.length>n.exact?[n.exact,n.hits.length-n.exact]:null
  })
}

module.exports=discoveryCounts
module.exports.rankedMatches=rankedMatches
if(require.main===module){
  const rows=JSON.parse(require('node:fs').readFileSync(0,'utf8'))
  process.stdout.write(JSON.stringify(Array.isArray(rows)?discoveryCounts(rows):rankedMatches(rows.rows,rows.picks)))
}
