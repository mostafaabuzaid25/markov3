var e="product_cli_modal",r=`${e}_spinner`,a=`${e}_header`,u=`${e}_button`,h=`<button id="${u}" type="button" class="btn-close" data-bs-dismiss="modal" aria-label="Close"></button>`;function d(t=null){return t==null&&(t="no action"),`<div class="modal-header">
            <span class="h5 modal-title">${t}</span>
            ${h}
          </div>`}jQuery(function(){$('[data-toggle="cli"]').on("click",t=>p(t)),$(`#${a}`).replaceWith(d())});function p(t){let n=$(`#${t.target.id}`);if(n===void 0||n.data()=={})return;let c=n.data("title"),i=n.data("cmd"),l=n.data("target"),s=`$ <code><strong>${i}</strong></code>
`;$(`#${a}`).replaceWith(d(c));let o=new XMLHttpRequest;o.onreadystatechange=function(){this.status==200&&($(`#${e} .product-cli-body`).html(`${s}${this.responseText}`),$(`#${e} .product-cli-body`).scrollTop($(`#${e} .product-cli-body`)[0].scrollHeight))},o.onloadend=function(){$(`#${r}`).replaceWith(`
      <button class="btn-close float-end" data-bs-dismiss="modal">&times;</button>
    `),this.status!=200&&$(`#${e} .product-cli-body`).html(`${s}A fatal error has occurred`)},o.open("PATCH",l),o.setRequestHeader("X-CSRF-Token",$('meta[name="csrf-token"]').attr("content")),o.setRequestHeader("X-Requested-With","XMLHttpRequest"),o.send(),window.jQuery(`#${e}`).modal("show")}
//# sourceMappingURL=/pun/sys/dashboard/assets/products_show.js-7c39adacbdaee3a350b5f67ba3d6aaa6cfda6c77fdce713f733091253e004b43.map
//!
;
