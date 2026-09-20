var i;$(document).ready(function(){i=$("#globus_endpoints").data("globusEndpoints")});function e(o){for(let t of i)if(o.startsWith(t.path))return t}function p(o){let t=e(o);if(t){let n=o.replace(t.path,t.endpoint_path);return n=n.replace("//","/"),"https://app.globus.org/file-manager?origin_id="+t.endpoint+"&origin_path="+n}}function a(o,t,n){e(o)?(t.removeClass("disabled"),n.prop("title","Open the current directory with Globus")):(t.addClass("disabled"),n.prop("title","No Globus endpoint associated with this directory"))}export{p as getGlobusLink,a as updateGlobusLink};
//# sourceMappingURL=/pun/sys/dashboard/assets/files/globus.js-1fffb227bce01da4b1296f3ad4c2651d1d9a8a6cd794af5f0a5f337856e3e003.map
//!
;
