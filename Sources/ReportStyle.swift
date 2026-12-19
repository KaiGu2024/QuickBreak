let reportCSS = #"""
:root{--bg:#fbfbfa;--fg:#1d1f21;--mut:#6b7178;--card:#fff;--line:#e4e4e1;--acc:#2f9e6e;--bar:#9ccbb5}
@media (prefers-color-scheme:dark){:root{--bg:#17191b;--fg:#e8e8e6;--mut:#9aa1a9;--card:#212427;--line:#34383c;--acc:#5cc99a;--bar:#2f6b52}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:15px/1.55 -apple-system,"PingFang SC","Helvetica Neue",sans-serif}
main{max-width:1160px;margin:0 auto;padding:28px 20px 60px}
h1{font-size:20px;margin:0 0 18px;font-weight:600}h2{font-size:15px;margin:0 0 10px;color:var(--mut);font-weight:600}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:16px 18px;margin-bottom:16px}
.hero{display:flex;gap:28px;align-items:center;flex-wrap:wrap}
.big{font-size:64px;font-weight:700;line-height:1;color:var(--acc);font-variant-numeric:tabular-nums}
.big small{font-size:20px;color:var(--mut);font-weight:500}
.kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(112px,1fr));gap:12px;flex:1}
.kpi .v{font-size:22px;font-weight:600;font-variant-numeric:tabular-nums}.kpi .k{font-size:12px;color:var(--mut)}
svg{width:100%;height:auto;display:block}.tlbg{fill:var(--line);opacity:.5}.tick{stroke:var(--bg);stroke-width:1}
.lbl{fill:var(--mut);font-size:11px}.grid{stroke:var(--line)}.bar{fill:var(--bar)}.line{stroke:var(--acc);stroke-width:2}.dot{fill:var(--acc)}
.legend{display:flex;gap:14px;flex-wrap:wrap;font-size:12px;color:var(--mut);margin-top:8px}
.sw{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:4px;vertical-align:-1px}
.hatch{background:repeating-linear-gradient(45deg,#f2b705 0 2px,transparent 2px 4px)}
table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}td,th{padding:5px 6px;border-bottom:1px solid var(--line);text-align:left}
th{font-size:12px;color:var(--mut);font-weight:500}td.n{text-align:right}
.tag{font-size:12px;padding:1px 7px;border-radius:9px;color:#fff}
.layout{display:grid;grid-template-columns:190px minmax(0,1fr);gap:20px;align-items:start}
.days{position:sticky;top:16px;max-height:calc(100vh - 32px);overflow-y:auto}
.days button{display:flex;width:100%;justify-content:space-between;gap:8px;align-items:baseline;padding:8px 10px;border:0;border-radius:8px;background:none;color:inherit;font:inherit;text-align:left;cursor:pointer}
.days button:hover{background:var(--line)}.days button.on{background:var(--acc);color:var(--bg)}
.days small{opacity:.75}.days b{font-variant-numeric:tabular-nums}
.hist{display:flex;gap:6px;height:150px;overflow-x:auto}
.hb{flex:1 0 34px;max-width:64px;display:flex;flex-direction:column;justify-content:flex-end;align-items:center;border:0;background:none;color:var(--mut);font:11px/1.5 inherit;padding:0;cursor:pointer}
.hb{font-family:inherit;font-size:11px}.hb i{display:block;width:70%;background:var(--bar);border-radius:3px 3px 0 0;flex:none}
.hb.on i{background:var(--acc)}.hb.on{color:var(--fg)}
.hb{height:100%}.hb i{height:calc((100% - 36px) * var(--v))}
button:focus-visible{outline:2px solid var(--acc);outline-offset:-2px}
@media(max-width:640px){.layout{grid-template-columns:1fr}.days{position:static;max-height:180px}}
.two{display:grid;grid-template-columns:1fr 1fr;gap:16px}@media(max-width:700px){.two{grid-template-columns:1fr}}
.mut{color:var(--mut);font-size:13px}ul{margin:0;padding-left:18px}
"""#
