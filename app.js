// عالم الشماغ — موقع عرض منتجات. مصدر الحقيقة الوحيد: data.json
// التطبيق يعدّل data.json في المستودع، والموقع يقرأه فيتحدث تلقائياً.
"use strict";

const $ = (id) => document.getElementById(id);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

let DATA = null;

function contactButtons(store) {
  const btns = [];
  if (store.whatsapp) btns.push({ label: "تواصل واتساب", href: store.whatsapp, primary: true });
  if (store.phone) btns.push({ label: "اتصال بالمحل", href: "tel:" + store.phone.replace(/\s/g, "") });
  if (store.instagram) btns.push({ label: "إنستجرام", href: store.instagram });
  if (store.tiktok) btns.push({ label: "تيك توك", href: store.tiktok });
  if (store.snapchat) btns.push({ label: "سناب شات", href: store.snapchat });
  if (store.x) btns.push({ label: "إكس", href: store.x });
  if (store.facebook) btns.push({ label: "فيسبوك", href: store.facebook });
  if (store.locationUrl) btns.push({ label: store.locationLabel || "موقع المحل", href: store.locationUrl });
  return btns;
}

function renderButtons(el, store) {
  el.innerHTML = contactButtons(store).map((b) =>
    `<a class="btn${b.primary ? "" : " secondary"}" href="${esc(b.href)}" target="_blank" rel="noopener">${esc(b.label)}</a>`
  ).join("");
}

function productImages(p, color) {
  if (color && color.images && color.images.length) return color.images;
  if (p.images && p.images.length) return p.images;
  return p.image ? [p.image] : [];
}

function galleryHtml(p, images) {
  if (!images.length) {
    return `<div class="card-media"><span class="card-placeholder" aria-hidden="true">${esc((p.name || "؟").trim().charAt(0))}</span></div>`;
  }
  const slides = images.map((src) =>
    `<div class="slide"><img src="${esc(src)}" alt="${esc(p.name)}" loading="lazy"></div>`).join("");
  const nav = images.length > 1 ? `
    <button class="gal-btn gal-prev" type="button" aria-label="الصورة السابقة">›</button>
    <button class="gal-btn gal-next" type="button" aria-label="الصورة التالية">‹</button>
    <div class="gal-dots">${images.map((_, i) =>
      `<span class="dot${i === 0 ? " active" : ""}"></span>`).join("")}</div>` : "";
  return `<div class="card-media gallery"><div class="gal-track">${slides}</div>${nav}</div>`;
}

function priceHtml(p, color) {
  const price = color && color.price !== null && color.price !== undefined && color.price !== ""
    ? color.price : p.price;
  if (price === null || price === undefined || price === "") return "";
  return `<p class="card-price">${esc(price)} ريال${p.priceNote ? `<small>${esc(p.priceNote)}</small>` : ""}</p>`;
}

function productCard(store, p) {
  const colors = (p.colors || []).filter((c) => c.name);
  const colorBtns = colors.length ? `<div class="colors" role="group" aria-label="الألوان">
    ${colors.map((c, i) => `<button type="button" class="color-btn" data-color="${i}"
      title="${esc(c.name)}" aria-label="لون ${esc(c.name)}">
      <span class="swatch" style="background:${esc(c.hex || "#d2d2d7")}"></span>${esc(c.name)}
    </button>`).join("")}
  </div>` : "";
  const ask = store.whatsapp
    ? `<a class="card-ask" href="${esc(store.whatsapp)}?text=${encodeURIComponent("أبغى أستفسر عن: " + p.name)}" target="_blank" rel="noopener">استفسر عنه ›</a>`
    : "";
  return `<article class="card" data-product="${esc(p.id)}">
    <div class="card-gallery">${galleryHtml(p, productImages(p, null))}</div>
    <div class="card-body">
      <h3>${esc(p.name)}</h3>
      ${colorBtns}
      <p class="card-desc">${esc(p.description || "")}</p>
      <div class="card-price-wrap">${priceHtml(p, null)}</div>
      ${ask}
    </div>
  </article>`;
}

// معرض الصور: تمرير باللمس/الفأرة + أسهم + نقاط، وأزرار الألوان
// تبدّل الصور والسعر والوصف لبيانات اللون المختار.
function wireCards() {
  document.querySelectorAll(".card").forEach((card) => {
    const p = (DATA.categories || [])
      .flatMap((c) => c.products || [])
      .find((x) => x.id === card.dataset.product);
    if (!p) return;

    const wireGallery = () => {
      const track = card.querySelector(".gal-track");
      if (!track) return;
      const dots = card.querySelectorAll(".dot");
      const slideW = () => track.clientWidth || 1;
      const go = (dir) => {
        // RTL: التمرير يتقدم بقيم سالبة في أغلب المتصفحات.
        track.scrollBy({ left: dir * slideW(), behavior: "smooth" });
      };
      const prev = card.querySelector(".gal-prev");
      const next = card.querySelector(".gal-next");
      if (prev) prev.addEventListener("click", () => go(1));
      if (next) next.addEventListener("click", () => go(-1));
      track.addEventListener("scroll", () => {
        const i = Math.round(Math.abs(track.scrollLeft) / slideW());
        dots.forEach((d, j) => d.classList.toggle("active", j === i));
      }, { passive: true });
    };
    wireGallery();

    card.querySelectorAll(".color-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        const wasActive = btn.classList.contains("active");
        card.querySelectorAll(".color-btn")
          .forEach((b) => b.classList.remove("active"));
        const color = wasActive ? null : (p.colors || [])[Number(btn.dataset.color)];
        if (!wasActive) btn.classList.add("active");
        card.querySelector(".card-gallery").innerHTML =
          galleryHtml(p, productImages(p, color));
        card.querySelector(".card-price-wrap").innerHTML =
          priceHtml(p, color);
        card.querySelector(".card-desc").textContent =
          (color && color.description) || p.description || "";
        wireGallery();
      });
    });
  });
}

function render(query = "") {
  const store = DATA.store;
  const q = query.trim();
  const cats = (DATA.categories || [])
    .filter((c) => !c.hidden)
    .map((c) => ({
      ...c,
      products: (c.products || []).filter((p) => !p.hidden &&
        (!q || p.name.includes(q) || (p.description || "").includes(q) || c.name.includes(q))),
    }))
    .filter((c) => c.products.length > 0);

  $("catalog").innerHTML = cats.length
    ? cats.map((c) => `<section class="category" id="cat-${esc(c.id)}">
        <div class="category-head"><h2>${esc(c.name)}</h2>
        ${c.note ? `<p class="category-note">${esc(c.note)}</p>` : ""}</div>
        <div class="grid">${c.products.map((p) => productCard(store, p)).join("")}</div>
      </section>`).join("")
    : `<p class="empty">لا توجد نتائج مطابقة لبحثك.</p>`;
  wireCards();
}

function renderChrome() {
  const store = DATA.store;
  document.title = `${store.name} ${store.subtitle || ""}`.trim();
  $("storeName").textContent = store.name;
  $("storeSubtitle").textContent = store.subtitle || "";
  $("storeTagline").textContent = store.tagline || "";
  $("footerName").textContent = store.name;
  $("footerSub").textContent = store.subtitle || "";
  $("footerPhone").textContent = store.phone || "";
  if (store.phone) {
    const call = $("topbarCall");
    call.href = "tel:" + store.phone.replace(/\s/g, "");
    call.hidden = false;
  }
  const visible = (DATA.categories || []).filter((c) => !c.hidden);
  $("topNav").innerHTML = visible.map((c) =>
    `<a href="#cat-${esc(c.id)}">${esc(c.name)}</a>`).join("");
  $("chips").innerHTML = visible.map((c) =>
    `<a class="chip" href="#cat-${esc(c.id)}">${esc(c.name)}</a>`).join("");
  renderButtons($("heroActions"), store);
  renderButtons($("contactActions"), store);
}

fetch("data.json?v=" + Date.now())
  .then((r) => { if (!r.ok) throw new Error(r.status); return r.json(); })
  .then((data) => {
    DATA = data;
    renderChrome();
    render();
    $("searchInput").addEventListener("input", (e) => render(e.target.value));
  })
  .catch(() => {
    $("catalog").innerHTML =
      `<p class="empty">تعذّر تحميل المنتجات. تأكد من الاتصال ثم حدّث الصفحة.</p>`;
  });
