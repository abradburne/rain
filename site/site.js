const one=(s,parent=document)=>parent.querySelector(s)
const all=(s,parent=document)=>[...parent.querySelectorAll(s)]
for(const b of all('.switch button')){
  b.onclick=()=>{
    for(const tab of all('.switch button')){
      tab.setAttribute('aria-pressed',String(tab===b))
      one('#'+tab.dataset.target).hidden=tab!==b
    }
  }
}
for(const block of all('.panel, article pre')){
  const copy=document.createElement('button')
  copy.className='copy'
  copy.textContent='Copy'
  copy.onclick=async()=>{
    const code=one('pre:not([hidden]) code',block)||one('code',block)
    try{await navigator.clipboard.writeText(code.textContent);copy.textContent='Copied'}
    catch{const range=document.createRange();range.selectNodeContents(code);getSelection().removeAllRanges();getSelection().addRange(range);copy.textContent='Selected'}
    setTimeout(()=>copy.textContent='Copy',1700)
  }
  block.append(copy)
}
const topics=one('#topics')
if(topics){
  const chapters=all('aside a')
  function toggle(open){
    one('aside').classList.toggle('open',open)
    topics.setAttribute('aria-expanded',String(open))
  }
  function sync(){
    const id=location.hash||'#start'
    for(const a of chapters)a.classList.toggle('active',a.hash===id)
    const active=one('article:target')||one('article')
    document.title=one('h1',active).textContent+' — Rain 0.2'
    toggle(false)
    window.scrollTo(0,0)
  }
  chapters.forEach((link,i)=>{
    const next=chapters[i+1]
    if(!next)return
    const a=next.cloneNode(true)
    a.className='next'
    a.textContent='Next → '+a.textContent
    one(link.hash).append(a)
    link.onclick=()=>toggle(false)
  })
  topics.onclick=()=>toggle(!one('aside').classList.contains('open'))
  addEventListener('hashchange',sync)
  sync()
}
const palette=document.createElement('dialog')
palette.setAttribute('aria-label','Search documentation')
palette.innerHTML='<form method="dialog"><input type="search" autofocus placeholder="Search guides and commands…" aria-label="Search guides and commands"><button type="button">Esc</button></form><div></div>'
document.body.append(palette)
const input=one('input',palette),results=one('div',palette)
let selected=0
function choose(n){
  const links=all('a',results)
  if(!links.length)return
  selected=(n+links.length)%links.length
  links.forEach((a,i)=>a.classList.toggle('chosen',i===selected))
  links[selected].scrollIntoView({block:'nearest'})
}
function search(){
  results.replaceChildren()
  const words=input.value.trim().toLowerCase().split(/\s+/)
  const matches=guides.filter(g=>words.every(w=>g.join(' ').toLowerCase().includes(w)))
  matches.sort((a,b)=>Number(b[1].toLowerCase().includes(words[0]))-Number(a[1].toLowerCase().includes(words[0])))
  for(const [id,title,description] of matches){
    const a=document.createElement('a')
    a.href='docs.html#'+id
    a.textContent=title
    const summary=document.createElement('span')
    summary.textContent=description
    a.append(summary)
    a.onclick=()=>palette.close()
    results.append(a)
  }
  if(!matches.length)results.innerHTML='<p>No matches. Try “routes”, “jobs” or “migrate”.</p>'
  choose(0)
}
function openSearch(){input.value='';palette.showModal();search();input.focus()}
one('.search').onclick=openSearch
one('button',palette).onclick=()=>palette.close()
palette.onclick=e=>{if(e.target===palette)palette.close()}
input.oninput=search
input.onkeydown=e=>{
  if(['ArrowUp','ArrowDown'].includes(e.key)){
    e.preventDefault();choose(selected+(e.key==='ArrowUp'?-1:1))
  }
}
one('form',palette).onsubmit=e=>{e.preventDefault();one('.chosen',results)?.click()}
document.addEventListener('keydown',e=>{
  if(!palette.open&&(e.key==='/'||((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='k'))){
    e.preventDefault();openSearch()
  }
})
const guides=[
  [
    "start",
    "Get started",
    "Build a local web app with accounts, HTML views, a typed browser client and a SQLite database.",
    "CLI quickstart install macOS Linux git clone build dev register server"
  ],
  [
    "agents",
    "Agent workflow",
    "An agent can discover the app, preview a change and verify the result through the same CLI you use.",
    "help inspect routes AGENTS.md skill dry-run JSON plan generated"
  ],
  [
    "api",
    "Your first API",
    "Build a local project tracker in a separate directory.",
    "tracker CRUD relationships curl JSON routes tasks serve OpenAPI"
  ],
  [
    "models",
    "Models & migrations",
    "A model declaration generates bound queries, HTTP handlers, tests and a forward migration.",
    "plan status migrate ORM query preload foreign keys validate Draft pagination"
  ],
  [
    "views",
    "Views & clients",
    "Serve a whole HTML page, update a fragment or generate a TypeScript module for React, Svelte or Vue.",
    "HTML component layouts forms SPA Vue Svelte React fragment client typed routes"
  ],
  [
    "auth",
    "Sessions & policies",
    "Web apps deny generated model routes by default.",
    "login permissions password accounts authorization csrf X-CSRF-Token cookie encrypted authentication"
  ],
  [
    "live",
    "WebSockets",
    "Use a short change signal to tell clients when to fetch fresh, authorized state.",
    "live/me Live.publish notify subscribe topic unread events WebSocket"
  ],
  [
    "jobs",
    "Background jobs",
    "Commit a database change and its follow-up job together.",
    "worker schedules retry queue tick attempts lease enqueue"
  ],
  [
    "files",
    "Storage & search",
    "Files can live in your application database or a private S3-compatible bucket.",
    "storage explain file images multipart direct S3 attachments thumbnail search FTS5 GIN"
  ],
  [
    "test",
    "Testing",
    "Rain’s generated HTTP tests exercise the router using isolated in-memory SQLite.",
    "WebTests logout as_user HTTP policy tests lint checks"
  ],
  [
    "debug",
    "Debugging",
    "Start with the failing request.",
    "ready metrics health logs request ID inspect storage explain debug server job retry"
  ],
  [
    "release",
    "Deployment",
    "Rehearse a release on a restricted host.",
    "deploy release Linux systemd SQLite Postgres PostgreSQL TLS origin production backups worker"
  ]
]
if(topics)for(const guide of guides)guide.push(document.getElementById(guide[0]).textContent)
