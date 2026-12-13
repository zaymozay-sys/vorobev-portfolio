(()=>{const header=document.querySelector('.portfolio-header'),menu=header?.querySelector('.shell-menu'),nav=header?.querySelector('.shell-nav'),top=document.querySelector('.portfolio-top'),lang=header?.querySelector('.shell-lang'),isHome=!!document.querySelector('main#top'),mobile=window.matchMedia('(max-width: 1279px)'),reduced=window.matchMedia('(prefers-reduced-motion: reduce)');let frame=0,activeId='',langBase=lang?.getAttribute('href')||'';const links=isHome&&nav?[...nav.querySelectorAll('a[href^="#"]')].map(a=>({a,section:document.getElementById(a.hash.slice(1))})).filter(x=>x.section):[];const compact=()=>mobile.matches||!!header?.classList.contains('shell-compact');function fitHeader(){if(!header||!nav)return;const was=header.classList.contains('shell-compact');header.classList.remove('shell-compact');if(!mobile.matches){const items=[...nav.children],gap=parseFloat(getComputedStyle(nav).columnGap)||0,needed=items.reduce((sum,a)=>sum+a.getBoundingClientRect().width,0)+Math.max(0,items.length-1)*gap+12;header.classList.toggle('shell-compact',needed>nav.clientWidth)}if(was!==header.classList.contains('shell-compact'))set(false);updateOffset()}function updateOffset(){if(!header)return;const open=menu?.getAttribute('aria-expanded')==='true'&&compact();const h=open?header.querySelector('.shell-top')?.offsetHeight||64:header.offsetHeight;document.documentElement.style.setProperty('--portfolio-header-offset',h+'px')}function set(open){if(!menu||!nav)return;nav.classList.toggle('is-open',open);menu.setAttribute('aria-expanded',String(open));updateOffset()}function updateLanguage(){if(!lang||!langBase)return;const raw=location.hash.slice(1),id=isHome?activeId:raw;const safe=id&&id!=='page-top'&&id!=='top'&&id!=='page-content'&&document.getElementById(id);lang.setAttribute('href',langBase+(safe?'#'+encodeURIComponent(id):''))}function update(){frame=0;if(top)top.hidden=window.scrollY<320;if(isHome){let picked='';const edge=(compact()?(header?.querySelector('.shell-top')?.offsetHeight||64):(header?.offsetHeight||66))+100;for(const x of links){if(x.section.getBoundingClientRect().top<=edge)picked=x.section.id}if(window.scrollY<180)picked='';if(picked!==activeId){activeId=picked;for(const x of links){if(x.section.id===activeId)x.a.setAttribute('aria-current','location');else x.a.removeAttribute('aria-current')}updateLanguage()}}}function schedule(){if(!frame)frame=requestAnimationFrame(update)}if(menu&&nav){header.dataset.ready='';set(false);fitHeader();menu.addEventListener('click',()=>set(!nav.classList.contains('is-open')));nav.addEventListener('click',e=>{if(e.target.closest('a'))set(false)});document.addEventListener('click',e=>{if(nav.classList.contains('is-open')&&!header.contains(e.target))set(false)});header.addEventListener('keydown',e=>{if(e.key==='Escape'&&nav.classList.contains('is-open')){set(false);menu.focus()}});const onMedia=()=>{set(false);fitHeader();schedule()};if(mobile.addEventListener)mobile.addEventListener('change',onMedia);else mobile.addListener(onMedia);if('ResizeObserver'in window)new ResizeObserver(()=>{updateOffset();schedule()}).observe(header)}if(top){top.title=top.getAttribute('aria-label')||top.textContent.trim();top.innerHTML='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false"><path d="M12 20V4m-7 7 7-7 7 7"/></svg>';document.querySelectorAll('a[href="#page-top"]').forEach(link=>link.addEventListener('click',e=>{if(e.ctrlKey||e.metaKey||e.shiftKey||e.altKey)return;e.preventDefault();set(false);const target=document.getElementById('page-top');if(target){if(!target.hasAttribute('tabindex'))target.setAttribute('tabindex','-1');target.focus({preventScroll:true})}window.scrollTo({top:0,behavior:reduced.matches?'auto':'smooth'})}))}window.addEventListener('scroll',schedule,{passive:true});window.addEventListener('resize',()=>{fitHeader();schedule()},{passive:true});window.addEventListener('hashchange',()=>{updateLanguage();schedule()});window.addEventListener('pageshow',()=>{fitHeader();updateLanguage();schedule()});if(document.fonts?.ready)document.fonts.ready.then(()=>{fitHeader();schedule()});updateOffset();updateLanguage();update()})();

/* Use rendered word rectangles, not an estimated character count. */
(()=>{
  const rootSelector='main,.portfolio-header,.portfolio-footer,dialog';
  const changed=new Map();
  let pending=0;
  function words(node){
    const out=[];
    for(const m of node.data.matchAll(/\S+/gu)){
      const w=m[0].match(/^[^\p{L}\p{N}]*([\p{L}]{2,})[^\p{L}\p{N}]*$/u);
      if(!w)continue;
      const start=m.index+w[0].indexOf(w[1]);
      out.push([start,start+w[1].length]);
    }
    return out;
  }
  function split(node,spans){
    if(!node.isConnected)return false;
    const r=document.createRange();
    for(const [a,b] of spans){
      r.setStart(node,a);r.setEnd(node,b);
      const rects=[...r.getClientRects()].filter(x=>x.width>.1&&x.height>.1);
      if(rects.some(x=>Math.abs(x.top-rects[0].top)>2))return true;
    }
    return false;
  }
  function fit(){
    pending=0;
    for(const [el,old] of changed){
      if(el.isConnected){if(old.value)el.style.setProperty('font-size',old.value,old.priority);else el.style.removeProperty('font-size')}
    }
    changed.clear();
    const groups=new Map();
    const walker=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);
    while(walker.nextNode()){
      const node=walker.currentNode,el=node.parentElement;
      if(!el||!el.closest(rootSelector)||el.closest('script,style,svg,textarea,select,template,code,pre,[hidden]')||!el.getClientRects().length)continue;
      const s=getComputedStyle(el);
      if(s.visibility!=='visible'||s.whiteSpace==='nowrap'||s.whiteSpace==='pre')continue;
      const spans=words(node);if(!spans.length)continue;
      if(split(node,spans)){if(!groups.has(el))groups.set(el,[]);groups.get(el).push([node,spans])}
    }
    for(const [el,nodes] of groups){
      if(!nodes.some(([n,w])=>split(n,w)))continue;
      const start=parseFloat(getComputedStyle(el).fontSize);
      if(!Number.isFinite(start)||start<=12)continue;
      const old={value:el.style.getPropertyValue('font-size'),priority:el.style.getPropertyPriority('font-size')};
      const min=Math.min(start,Math.max(12,start*.70));
      let size=start;
      while(size>min&&nodes.some(([n,w])=>split(n,w))){
        size=Math.max(min,size-.5);el.style.setProperty('font-size',size+'px','important');
      }
      changed.set(el,old);
    }
  }
  function schedule(){if(!pending)pending=requestAnimationFrame(fit)}
  window.addEventListener('resize',schedule,{passive:true});
  window.addEventListener('pageshow',schedule);
  document.addEventListener('click',schedule);
  document.addEventListener('toggle',schedule,true);
  if(document.fonts?.ready)document.fonts.ready.then(schedule);
  if(document.body&&'MutationObserver'in window)new MutationObserver(schedule).observe(document.body,{childList:true,subtree:true,attributes:true,attributeFilter:['hidden','open']});
  schedule();
})();

/* Preserve mobile disclosure choice while desktop always shows the list. */
(()=>{
 const block=document.querySelector('#work .interests'),button=block?.querySelector('.interests-toggle'),list=block?.querySelector('#professional-interests-list'),sign=button?.querySelector('.interests-sign');
 if(!block||!button||!list||!sign)return;
 const mobile=window.matchMedia('(max-width: 767px)');
 let expanded=false;
 function sync(){
   const open=!mobile.matches||expanded;
   list.hidden=!open;
   button.setAttribute('aria-expanded',String(open));
   sign.textContent=open?'−':'+';
 }
 block.dataset.disclosureReady='';
 button.addEventListener('click',()=>{if(mobile.matches){expanded=!expanded;sync()}});
 if(mobile.addEventListener)mobile.addEventListener('change',sync);else mobile.addListener(sync);
 sync();
})();

/* Non-blocking, one-time section entrance. Content remains visible without JS. */
(()=>{if(!('IntersectionObserver'in window)||window.matchMedia('(prefers-reduced-motion: reduce)').matches)return;const observer=new IntersectionObserver(entries=>{for(const entry of entries){if(entry.isIntersecting){entry.target.classList.add('portfolio-enter');observer.unobserve(entry.target)}}},{threshold:.15});document.querySelectorAll('main#top>section .section-head').forEach(el=>observer.observe(el))})();
