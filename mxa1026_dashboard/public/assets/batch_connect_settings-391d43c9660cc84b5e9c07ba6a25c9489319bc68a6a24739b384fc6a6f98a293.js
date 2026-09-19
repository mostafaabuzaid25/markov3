function n(){$("body").addClass("modal-open"),$("#full-page-spinner").removeClass("d-none")}function r(){$("body").removeClass("modal-open"),$("#full-page-spinner").addClass("d-none")}function o(){$(".full-page-spinner").each((e,a)=>{let t=$(a);t.is("a")?t.on("click",n):t.closest("form").on("submit",n)}),window.addEventListener("pageshow",e=>{e.persisted&&r()})}jQuery(function(){o()});
//# sourceMappingURL=/pun/sys/dashboard/assets/batch_connect_settings.js-bf39055ca78ae16c4ff442709fa41afeac3796fcab86d35842affd3a91833e22.map
//!
;
