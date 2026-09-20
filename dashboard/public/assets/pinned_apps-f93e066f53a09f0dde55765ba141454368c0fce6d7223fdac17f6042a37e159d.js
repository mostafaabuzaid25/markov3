jQuery(function(){let a='<div class="app-launcher-spinner"><div class="spinner-border" role="status"></div></div>';function r(e){$(e.currentTarget).before(a),$(".app-launcher-container").addClass("app-launcher-disabled"),$("[data-toggle='launcher-button']").removeClass("app-launcher-hover")}function c(){$(".app-launcher-container").removeClass("app-launcher-disabled"),$("[data-toggle='launcher-button']").addClass("app-launcher-hover"),$("div.app-launcher-spinner").remove()}$("[data-toggle='launcher-button'] .launcher-click").each((e,n)=>{$(n).on("click",r)}),$(window).on("pageshow",c)});
//# sourceMappingURL=/pun/sys/dashboard/assets/pinned_apps.js-276b54053aec28424ed8e39ea9a3a233c3cdf802b026f1bcb4d343bcc98f802f.map
//!
;
