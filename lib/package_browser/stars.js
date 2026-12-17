// Compare public labels only. The package ID stays authoritative.
const repositoryKey=p=>p.repo?.startsWith('https://github.com/')?p.repo.toLowerCase():(p.repo||'')
const publisherKey=p=>p.by?.toLowerCase()||''
const stemKey=p=>p.name.toLowerCase().replace(/(?:\.jl|_jll)$/,'').replace(/[-._ ]/g,'')
function starBuckets(packages){
  const groups=new Map()
  for(const p of packages){
    const value=Number.isSafeInteger(p.stars)&&p.stars>=0?p.stars:null
    if(!groups.has(value))groups.set(value,[])
    groups.get(value).push(p)
  }
  return groups
}
function analyzeStars(items){
  const mark=new Map(),count={repository:0,publisher:0,name:0,similar:0}
  const index=(key,kind)=>{
    const seen=new Map()
    for(const p of items){
      const k=key(p)
      if(!k)continue
      if(!seen.has(k))seen.set(k,[])
      seen.get(k).push(p)
    }
    for(const peers of seen.values())if(peers.length>1){
      for(const p of peers)mark.get(p.id).add(kind)
      count[kind]++
    }
    return seen
  }
  for(const p of items)mark.set(p.id,new Set())
  const repos=index(repositoryKey,'repository'),owners=index(publisherKey,'publisher')
  const names=index(p=>p.name.toLowerCase(),'name')
  // An edit index covers long names without a quadratic scan of the zero-star group.
  const stems=new Map(),changes=new Map(),family=new Set()
  for(const [name,peers] of names){
    const key=stemKey(peers[0])
    if(!key)continue
    if(!stems.has(key))stems.set(key,[])
    stems.get(key).push(name)
  }
  const link=(a,b)=>{family.add(a);family.add(b)}
  for(const [stem,full] of stems){
    if(full.length>1)family.add(stem)
    if(stem.length<5)continue
    for(let i=0;i<stem.length;i++){
      const shorter=stem.slice(0,i)+stem.slice(i+1)
      if(shorter.length>=5&&stems.has(shorter))link(stem,shorter)
      const mask=i+'|'+shorter
      const previous=changes.get(mask)
      if(previous&&previous!==stem)link(previous,stem)
      else changes.set(mask,stem)
    }
  }
  for(const stem of family)for(const name of stems.get(stem))for(const p of names.get(name))mark.get(p.id).add('similar')
  count.similar=family.size
  const all=(map,key)=>map.size===1&&items.every(key)
  return {mark,count,repos:repos.size,owners:owners.size,names:names.size,
    oneRepo:all(repos,repositoryKey),oneOwner:all(owners,publisherKey),oneName:names.size===1}
}
