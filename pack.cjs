// Run with Node.js. The standalone page embeds all local assets.
const fs=require('node:fs');
const path=require('node:path');
const src=path.join(__dirname,'docs');
const read=f=>fs.readFileSync(path.join(src,f),'utf8');
const name=fs.existsSync(path.join(src,'pose.js'))?'QuickBreak':'Line-by-Line';
const license=name==='QuickBreak'?'license.txt':'ECDICT-LICENSE.txt';
const html=read('index.html')
  .replace(/<link rel="manifest".*?>/,'')
  .replace(/<link rel="stylesheet".*?>/,()=>'<style>'+read('app.css')+'</style>')
  .replace(/<script src="([\w-]+\.js)"><\/script>/g,(_,f)=>'<script>'+read(f)+'</script>')
  .replaceAll('icon-192.png','data:image/png;base64,'+fs.readFileSync(path.join(src,'icon-192.png')).toString('base64'))
  .replace('href="'+license+'"','href="#license"')
  .replace('</body>',()=>'<details id="license"><summary>License</summary><pre style="white-space:pre-wrap">'+
    read(license).replaceAll('&','&amp;').replaceAll('<','&lt;')+'</pre></details></body>');
fs.mkdirSync(path.join(__dirname,'dist'),{recursive:true});
fs.writeFileSync(path.join(__dirname,'dist',name+'.html'),html);
