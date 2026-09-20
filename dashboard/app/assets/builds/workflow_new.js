document.addEventListener("DOMContentLoaded",function(){let e=document.getElementById("select_all_launchers"),c=document.querySelectorAll(".launcher-checkbox");e.addEventListener("change",function(){c.forEach(n=>n.checked=e.checked)}),c.forEach(n=>{n.addEventListener("change",function(){let t=Array.from(c).every(d=>d.checked);e.checked=t})})});
//# sourceMappingURL=workflow_new.js.map
