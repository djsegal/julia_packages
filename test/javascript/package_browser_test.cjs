'use strict'
// Run with npm run test:browser or node --test test/javascript/package_browser_test.cjs.
const test=require('node:test')
const assert=require('node:assert/strict')
const vm=require('node:vm')
const fs=require('node:fs')
const path=require('node:path')
const source=path.resolve(__dirname,'../../lib/package_browser')
const build=require(source+'/build.cjs')
const counts=require(source+'/discovery.cjs')
const {indexSearch,searchKey,searchTerms,matchesText}=require(source+'/search.js')
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0')
const item=(name,n,fields={})=>({name,id:id(n),by:'Example',...fields})

test('the site builds deterministically from the common controls and a scoped stylesheet',()=>{
  const js=build()
  assert.equal(js,build())
  for(const name of ['package-ui.js','search.js']){
    const sourceText=fs.readFileSync(path.join(source,name),'utf8')
    assert.equal(js.split(sourceText).length,2)
  }
  assert(!js.includes('__STYLE__'))
  assert.match(js,/@container \(width > 799px\)/)
  assert.match(js,/@container \(max-width:799px\)/)
  assert.match(js,/\.browser\.viewing #results/)
  new vm.Script(js)
})

test('each package counts once, including duplicate names, owner, topic and description hits',()=>{
  const rows=[
    item('Alfa',1),item('ALFA',2),item('AlfaIO',3,{topic:'alfa Alfa'}),
    item('More',4,{by:'Alfa'}),item('Other',5,{about:'ALFA and alfa',topic:'Alfa'}),
    item('Kit',6,{about:'unrelated'})
  ]
  assert.deepEqual(counts(rows),[[2,3],[2,3],null,null,null,null])
  assert.equal(searchKey('  Alfá.JL '),'alfa')
})

test('indexed results match a full scan for short, accented, repeated and multiword names',()=>{
  const rows=['A','Ab','Alpha','Alphá','One Two','Two','Two  One','abab','ABABX','unrelated']
    .map((name,i)=>item(name,i,{about:i%2?'A ONE two ABAB':'AB'}))
  rows.forEach(indexSearch)
  const expected=rows.map(p=>{
    const terms=searchTerms(searchKey(p.name))
    const exact=rows.filter(q=>q.key===p.key).length
    const broader=rows.filter(q=>q.key!==p.key&&matchesText(q,terms)).length
    return broader?[exact,broader]:null
  })
  assert.deepEqual(counts(rows),expected)
})

function browser({from='/packages?s=Alfa',cards=[],initial=[]}={}){
  const events={},store=new Map([['jp-browser-1:saved',JSON.stringify(initial)]])
  const location=new URL('https://example.test/p/alfa')
  const link={hidden:true,style:{}}
  const toast={}
  const table={children:cards.map(packageCard=>({dataset:{packageCard}})),dataset:{},closest:()=>null}
  const document={
    referrer:'https://example.test/packages?s=Alfa',
    querySelector:s=>s==='[data-browser-back]'?link:s==='[data-jp-toast]'?toast:null,
    querySelectorAll:()=>[],
    getElementById:s=>s==='packages_table'?table:null,
    addEventListener:(name,fn)=>{events[name]=fn}
  }
  const clipboard=[]
  const context={
    document,location,URL,URLSearchParams,history:{length:2,back(){link.used=true}},
    localStorage:{getItem:key=>store.get(key),setItem:(key,value)=>store.set(key,value)},
    sessionStorage:{getItem:()=>JSON.stringify({from,to:location.pathname})},
    window:{addEventListener(){}},MutationObserver:class {},
    clearTimeout(){},setTimeout(){},navigator:{clipboard:{writeText:async text=>clipboard.push(text)}}
  }
  vm.runInNewContext(build(),context)
  return {link,table,events,context,clipboard,saved:()=>JSON.parse(store.get('jp-browser-1:saved'))}
}

test('absent, incomplete, duplicate, malformed or unsafe cards preserve regular results',()=>{
  const card=JSON.stringify(item('Alfa',1,{path:'/p/alfa',ownerPath:'/u/example'}))
  for(const cards of [[],[undefined],['{'],['null'],[card,card],[card,undefined],
    [card.replace('/u/example','//example.test')],[card.replace('/p/alfa','//example.test')]]){
    assert.equal(browser({cards}).table.hidden,false)
  }
})

test('Back requires the original results page and never leaves the site',()=>{
  const {link}=browser()
  assert.equal(link.href,'https://example.test/packages?s=Alfa')
  assert.equal(link.hidden,false)
  link.onclick({button:0,preventDefault(){}})
  assert(link.used)
  for(const from of ['//example.org/packages','/p/other','/elsewhere']){
    assert(browser({from}).link.hidden)
  }
})

test('a detail page saves and removes the selected UUID even without a preview',()=>{
  const {events,saved}=browser({initial:[id(1)]})
  const click=value=>events.click({target:{closest:()=>({dataset:{savePackage:value}})}})
  click(id(2))
  assert.deepEqual(saved(),[id(1),id(2)])
  click(id(1))
  click('invalid')
  assert.deepEqual(saved(),[id(2)])
})

test('the quick card escapes text and copies only a verified identity',async()=>{
  const {context,clipboard}=browser()
  const common=fs.readFileSync(path.join(source,'package-ui.js'),'utf8')
  const api=vm.runInNewContext("(()=>{\n"+common+
    "\nconst photoSource=photoPath,alternateGuide=()=>'',ownerLink=()=>'/u/test',detailLink=()=>'/p/test',message=()=>{}\n"+
    "return {quickCard,instruction,copyText}})()",context)
  const row=item('Alfa',1,{general:true,install:true,about:'<example>'})
  const command='import Pkg\nPkg.add(Pkg.PackageSpec(name="Alfa", uuid="'+id(1)+'"))'
  assert.equal(api.instruction(row),command)
  await api.copyText(api.instruction(row),'Copied')
  assert.deepEqual(clipboard,[command])
  assert.match(api.quickCard(row),/&lt;example&gt;/)
  for(const fields of [{general:false},{conflict:true},{archived:true},{extra:{check:true}},{name:'bad name'}]){
    const blocked={...row,...fields}
    assert.equal(api.instruction(blocked),'')
    assert(!api.quickCard(blocked).includes('data-copy='))
  }
})
