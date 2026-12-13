'use strict';
/* PIN pad for login.php: collects 4 digits, then submits the form. */
(() => {
    const form = document.querySelector('#pin-form');
    const field = document.querySelector('#pin');
    const dots = document.querySelectorAll('#dots i');
    let pin = '';
    let sending = false;

    const paint = () => dots.forEach((dot, i) => dot.classList.toggle('on', i < pin.length));

    const add = (digit) => {
        if (sending || pin.length >= 4) return;
        pin += digit;
        paint();
        if (pin.length === 4) {
            sending = true;
            field.value = pin;
            form.submit();
        }
    };

    const erase = () => {
        if (sending) return;
        pin = pin.slice(0, -1);
        paint();
    };

    document.querySelectorAll('[data-digit]').forEach((btn) =>
        btn.addEventListener('click', () => add(btn.dataset.digit)));
    document.querySelector('#erase').addEventListener('click', erase);

    // physical keyboard
    document.addEventListener('keydown', (e) => {
        if (/^[0-9]$/.test(e.key)) add(e.key);
        if (e.key === 'Backspace') erase();
    });
})();