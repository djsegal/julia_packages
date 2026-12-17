'use strict'
// No Rails, package database, shell assets, or credentials are needed to build this file.
const fs=require('node:fs')
const path=require('node:path')
const read=name=>fs.readFileSync(path.join(__dirname,name),'utf8')

function build(){
  // In the shadow root, use the results panel width and keep page styles outside.
  const layout=read('controls.css')
    .replaceAll(':root','.browser')
    .replace(/\bbody(?=[.:{])/g,'.browser')
    .replace(/@media\s*(?=\((?:max-width:|width >))/g,'@container ')
  const styles=[layout,read('site.css'),read('library.css'),read('charts.css')].join('\n')
  const library=read('site-library.js')
    .replace('__LIBRARY__',()=>['stars.js','charts.js','saved.js'].map(read).join('\n'))
    .replace('__TRANSFER__',()=>JSON.stringify(read('transfer.html')))
  const parts=[read('search.js'),read('package-ui.js'),read('sections.js'),
    'const webStyles='+JSON.stringify(styles).replaceAll('<','\\u003c'),library,read('site.js')]
  return "(()=>{\n"+parts.join('\n')+"\n})()"
}

module.exports=build
if(require.main===module)process.stdout.write(build())
