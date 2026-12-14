'use strict';
/* Cart + filters for index.php. The menu is printed by PHP; saving is a normal form POST. */
(() => {
    const $ = (s) => document.querySelector(s);
    const $$ = (s) => document.querySelectorAll(s);
    const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const peso = (n) => '₱' + Number(n).toFixed(2);

    let cart = [];
    let cat = 'all';
    let mtoOnly = false;

    const total = () => Math.round(cart.reduce((s, l) => s + l.price * l.qty, 0) * 100) / 100;

    function filterMenu() {
        const q = $('#q').value.trim().toLowerCase();
        $$('.dish').forEach((d) => {
            const inCat = q !== '' || cat === 'all' || d.dataset.cat === cat;
            const inSearch = d.dataset.name.toLowerCase().includes(q);
            const inMto = !mtoOnly || d.dataset.mto === '1';
            d.hidden = !(inCat && inSearch && inMto);
        });
    }

    function totals() {
        const t = total();
        const given = $('#cash').value === '' ? t : Number($('#cash').value);
        const count = cart.reduce((s, l) => s + l.qty, 0);
        $('#total').textContent = peso(t);
        $('#chlbl').textContent = given < t ? 'Short' : 'Change';
        $('#change').textContent = peso(Math.abs(given - t));
        $('#tcount').textContent = count + ' item(s) in ticket';
        $('#fab-t').textContent = count + ' · ' + peso(t);
        $('#save').disabled = cart.length === 0;
    }

    function render() {
        $('#lines').innerHTML = cart.length ? cart.map((l, i) => `
            <div class="line">
                <div class="line-top">
                    <div><div class="line-name">${esc(l.name)}</div><div class="line-sub">${peso(l.price)} each</div></div>
                    <div class="line-amt num">${peso(l.price * l.qty)}</div>
                </div>
                <input class="form-control" data-note="${i}" maxlength="100" placeholder="Add note" value="${esc(l.note)}">
                <div class="line-bot">
                    <div class="stepper">
                        <button type="button" data-do="dec" data-i="${i}"><i class="fa-solid fa-minus"></i></button>
                        <span>${l.qty}</span>
                        <button type="button" data-do="inc" data-i="${i}"><i class="fa-solid fa-plus"></i></button>
                    </div>
                    <button type="button" class="btn btn-sm btn-icon text-danger" data-do="rm" data-i="${i}"><i class="fa-solid fa-trash"></i></button>
                </div>
            </div>`).join('')
            : '<div class="empty"><i class="fa-solid fa-cart-shopping"></i>Ticket is empty.<br>Tap menu items to add.</div>';
        totals();
    }

    $$('.dish').forEach((d) => d.addEventListener('click', () => {
        const id = Number(d.dataset.id);
        const line = cart.find((l) => l.id === id);
        if (line) line.qty = Math.min(99, line.qty + 1);
        else cart.push({ id, name: d.dataset.name, price: Number(d.dataset.price), qty: 1, note: '' });
        render();
    }));

    $('#lines').addEventListener('click', (e) => {
        const b = e.target.closest('[data-do]');
        if (!b) return;
        const i = Number(b.dataset.i);
        if (b.dataset.do === 'inc') cart[i].qty = Math.min(99, cart[i].qty + 1);
        if (b.dataset.do === 'dec') cart[i].qty -= 1;
        if (b.dataset.do === 'rm' || cart[i].qty <= 0) cart.splice(i, 1);
        render();
    });
    $('#lines').addEventListener('input', (e) => {
        if (e.target.dataset.note !== undefined) cart[Number(e.target.dataset.note)].note = e.target.value;
    });

    $$('.cat-btn').forEach((b) => b.addEventListener('click', () => {
        cat = b.dataset.cat;
        $('#q').value = '';
        $$('.cat-btn').forEach((x) => x.classList.toggle('active', x === b));
        filterMenu();
    }));
    $('#q').addEventListener('input', filterMenu);
    $('#mto').addEventListener('click', () => {
        mtoOnly = !mtoOnly;
        $('#mto').classList.toggle('on', mtoOnly);
        filterMenu();
    });

    $$('.pay-methods .btn').forEach((b) => b.addEventListener('click', () => {
        const method = b.dataset.method.toLowerCase();
        $('#payMethod').value = method;
        $$('.pay-methods .btn').forEach((x) => x.classList.toggle('active', x === b));
        $('#cashp').hidden = method !== 'cash';
        $('#gcp').hidden = method !== 'gcash';
    }));
    $$("[data-cash]").forEach((b) =>
    b.addEventListener("click", () => {
        if (b.dataset.cash === "") {
        // Exact payment: automatically set cash given to order total
        $("#cash").value = total().toFixed(2);
        } else {

        $("#cash").value = b.dataset.cash;
        }

        totals();
    }),
    );

    $('#clear').addEventListener('click', () => {
        if (cart.length && confirm('Clear this ticket?')) { cart = []; render(); }
    });
    $('#fab').addEventListener('click', () => $('#pos').classList.add('show-ticket'));
    $('#closeT').addEventListener('click', () => $('#pos').classList.remove('show-ticket'));

    // Enter in a text box must not save the order by accident
    $('#orderForm').addEventListener('keydown', (e) => { if (e.key === 'Enter' && e.target.tagName === 'INPUT') e.preventDefault(); });

    $('#orderForm').addEventListener('submit', (e) => {
        const gcash = $('#payMethod').value === 'gcash';
        let problem = '';
        if (!cart.length) problem = 'Add at least one item first.';
        else if (!gcash && $('#cash').value !== '' && Number($('#cash').value) < total()) problem = 'Cash given is less than total.';
        if (problem) { e.preventDefault(); alert(problem); return; }
        $('#cartJson').value = JSON.stringify(cart.map((l) => ({ item_id: l.id, quantity: l.qty, note: l.note })));
        $('#save').disabled = true;
    });

    render();
})();
