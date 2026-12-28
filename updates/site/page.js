const rows = [...document.querySelectorAll('details')];
const tabs = [...document.querySelectorAll('[data-major]')];
const field = document.querySelector('#query');
let major = '';
function filter() {
  const q = field.value.trim().toLowerCase().replaceAll('ё', 'е');
  let n = 0;
  for (const row of rows) {
    row.hidden = !row.dataset.version.startsWith(major) || !row.textContent.toLowerCase().replaceAll('ё','е').includes(q);
    row.open = !row.hidden && (!!q || n === 0);
    if (!row.hidden) n++;
  }
  document.querySelector('#count').textContent = n;
  document.querySelector('#empty').hidden = n !== 0;
  tabs.forEach(b => b.setAttribute('aria-pressed', b.dataset.major === major));
}
tabs.forEach(b => b.onclick = () => { major = b.dataset.major; filter(); });
field.oninput = filter;
document.querySelector('.filters').hidden = false;
function reveal() {
  const row = document.getElementById(location.hash.slice(1));
  if (row?.tagName !== 'DETAILS') return;
  if (row.hidden) { field.value=''; major=''; filter(); }
  row.open = true;
  row.scrollIntoView();
}
window.addEventListener('hashchange', reveal);
document.querySelector('.badge').onclick = () => {rows[0].open = true; if(rows[0].hidden){major='';field.value='';filter();}};
reveal();
