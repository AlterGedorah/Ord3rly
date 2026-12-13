<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../models/User.php';
require_once __DIR__ . '/../models/Cashier.php';
require_once __DIR__ . '/../models/Admin.php';
require_once __DIR__ . '/../models/Category.php';
require_once __DIR__ . '/../models/MenuItem.php';
require_once __DIR__ . '/../models/OrderItem.php';
require_once __DIR__ . '/../models/Payment.php';
require_once __DIR__ . '/../models/Ticket.php';
require_once __DIR__ . '/../models/Order.php';

use Ord3rly\Models\Cashier;
use Ord3rly\Models\MenuItem;
use Ord3rly\Models\Payment;

/** @var PDO $pdo */
$cashier = new Cashier($pdo, userId: 1, username: 'cashier1', isActive: true, fullName: 'Cashier', role: 'cashier');
$menuObjects = MenuItem::listAvailable($pdo);
$menuById = [];
foreach ($menuObjects as $m) {
    $menuById[$m->getItemId()] = $m;
}

$error = null;
$receiptText = null;
$rawbtUrl = null;
$savedOrder = null;

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $action = $_POST['action'] ?? 'create_order';

    try {
        if ($action === 'create_order') {
            $rawCart = json_decode((string) ($_POST['cart_json'] ?? '[]'), true, 512, JSON_THROW_ON_ERROR);
            $lineSpecs = [];
            foreach ($rawCart as $row) {
                $itemId = (int) ($row['item_id'] ?? 0);
                $qty = (int) ($row['quantity'] ?? 0);
                if (isset($menuById[$itemId]) && $qty >= 1) {
                    $lineSpecs[] = [
                        'menuItem' => $menuById[$itemId],
                        'quantity' => $qty,
                        'note' => (string) ($row['note'] ?? ''),
                    ];
                }
            }

            $method = (string) ($_POST['payment_method'] ?? 'cash');
            $cashGiven = ($method === 'cash' && ($_POST['cash_given'] ?? '') !== '') ? (float) $_POST['cash_given'] : null;
            $gcashRef = ($method === 'gcash') ? trim((string) ($_POST['gcash_ref'] ?? '')) : null;

            $payment = new Payment(method: $method, cashGiven: $cashGiven, gcashRefNo: $gcashRef);
            $savedOrder = $cashier->createOrder($lineSpecs, $payment);

            $ticket = $savedOrder->getTickets()[0] ?? null;
            if ($ticket !== null) {
                $receiptText = $ticket->buildReceiptText(
                    orderNo: $savedOrder->getOrderNo(),
                    orderTime: $savedOrder->getCreatedAt(),
                    cashier: $cashier->getFullName(),
                    orderItems: $savedOrder->getItems(),
                    totalAmount: $savedOrder->getTotalAmount(),
                    payment: $payment
                );
                $ticket->print($cashier->getUserId());
                $rawbtUrl = $ticket->getRawbtUrl();
            }
        } elseif ($action === 'update_status') {
            $cashier->updateStatus((int) $_POST['order_id'], (string) $_POST['status']);
        } elseif ($action === 'mark_printed') {
            $tId = (int) ($_POST['ticket_id'] ?? 0);
            if ($tId > 0) {
                $t = new \Ord3rly\Models\Ticket($pdo, ticketId: $tId);
                $t->updatePrintStatus($cashier->getUserId(), 'printed');
            }
        }
    } catch (\Throwable $e) {
        $error = $e->getMessage();
    }
}

$activeOrders = $cashier->getActiveOrders();
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Ord3rly POS</title>
    <style>
        * {
            box-sizing: border-box;
            font-family: system-ui, -apple-system, sans-serif;
        }

        body {
            margin: 0;
            padding: 12px;
            background: #f4f5f7;
            color: #1a1a1a;
        }

        .grid {
            display: grid;
            grid-template-columns: 1.5fr 1fr;
            gap: 12px;
        }

        @media (max-width: 820px) {
            .grid {
                grid-template-columns: 1fr;
            }
        }

        .card {
            background: #fff;
            border: 1px solid #ddd;
            border-radius: 8px;
            padding: 12px;
            margin-bottom: 12px;
        }

        button,
        a.btn {
            min-height: 48px;
            padding: 10px 14px;
            font-size: 15px;
            border-radius: 6px;
            border: 1px solid #333;
            background: #fff;
            color: #111;
            cursor: pointer;
            text-decoration: none;
            display: inline-flex;
            align-items: center;
            justify-content: center;
        }

        button.primary,
        a.btn.primary {
            background: #111;
            color: #fff;
        }

        .items {
            display: grid;
            grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
            gap: 8px;
        }

        .item-btn {
            flex-direction: column;
            align-items: flex-start;
            text-align: left;
            gap: 4px;
        }

        .cart-row {
            display: flex;
            justify-content: space-between;
            align-items: center;
            gap: 8px;
            padding: 8px 0;
            border-bottom: 1px solid #eee;
        }

        input,
        select {
            min-height: 44px;
            padding: 8px;
            font-size: 15px;
            border: 1px solid #bbb;
            border-radius: 6px;
            width: 100%;
        }

        .alert-err {
            background: #ffe5e5;
            border: 1px solid #c00;
            color: #900;
            padding: 10px;
            border-radius: 6px;
            margin-bottom: 10px;
        }

        .alert-ok {
            background: #e6f7ed;
            border: 1px solid #1b7a43;
            color: #12542e;
            padding: 10px;
            border-radius: 6px;
            margin-bottom: 10px;
        }

        pre.receipt {
            background: #fafafa;
            border: 1px dashed #666;
            padding: 10px;
            overflow-x: auto;
            font-size: 13px;
        }
    </style>
</head>

<body>
    <h2>Ord3rly POS</h2>

    <?php if ($error !== null): ?>
        <div class="alert-err"><?= htmlspecialchars($error, ENT_QUOTES, 'UTF-8') ?></div>
    <?php endif; ?>

    <?php if ($savedOrder !== null && $rawbtUrl !== null): ?>
        <?php $firstTicket = $savedOrder->getTickets()[0] ?? null; ?>
        <div class="card alert-ok">
            <strong>Saved Order #<?= $savedOrder->getOrderNo() ?></strong>
            — Total: ₱<?= number_format($savedOrder->getTotalAmount(), 2) ?>
            <pre class="receipt"><?= htmlspecialchars((string) $receiptText, ENT_QUOTES, 'UTF-8') ?></pre>
            <div style="display:flex; flex-wrap:wrap; gap:8px;">
                <a class="btn primary" href="<?= htmlspecialchars($rawbtUrl, ENT_QUOTES, 'UTF-8') ?>">Print via RawBT</a>
                <?php if ($firstTicket !== null): ?>
                    <form method="post" style="display:inline;">
                        <input type="hidden" name="action" value="mark_printed">
                        <input type="hidden" name="ticket_id" value="<?= $firstTicket->getTicketId() ?>">
                        <button type="submit">Mark Ticket Printed</button>
                    </form>
                <?php endif; ?>
            </div>
        </div>
    <?php endif; ?>

    <div class="grid">
        <div>
            <div class="card">
                <h3>Menu</h3>
                <div class="items">
                    <?php foreach ($menuObjects as $item): ?>
                        <button type="button" class="item-btn" onclick='addItem(<?= json_encode([
                            "item_id" => $item->getItemId(),
                            "name" => $item->getName(),
                            "price" => $item->getPrice(),
                        ], JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_QUOT | JSON_HEX_AMP) ?>)'>
                            <strong><?= htmlspecialchars($item->getName(), ENT_QUOTES, 'UTF-8') ?></strong>
                            <span>₱<?= number_format($item->getPrice(), 2) ?></span>
                        </button>
                    <?php endforeach; ?>
                </div>
            </div>

            <div class="card">
                <h3>Active Orders</h3>
                <?php if ($activeOrders === []): ?>
                    <p>No active orders.</p>
                <?php else: ?>
                    <?php foreach ($activeOrders as $ord): ?>
                        <div class="cart-row">
                            <div>
                                <strong>#<?= (int) $ord['order_no'] ?></strong>
                                (<?= htmlspecialchars((string) $ord['status'], ENT_QUOTES, 'UTF-8') ?>)
                                — ₱<?= number_format((float) $ord['total_amount'], 2) ?>
                            </div>
                            <form method="post" style="display:flex; gap:6px; margin:0;">
                                <input type="hidden" name="action" value="update_status">
                                <input type="hidden" name="order_id" value="<?= (int) $ord['order_id'] ?>">
                                <?php if ($ord['status'] === 'pending'): ?>
                                    <button type="submit" name="status" value="preparing">Preparing</button>
                                <?php elseif ($ord['status'] === 'preparing'): ?>
                                    <button type="submit" name="status" value="ready">Ready</button>
                                <?php elseif ($ord['status'] === 'ready'): ?>
                                    <button type="submit" name="status" value="served">Served</button>
                                <?php endif; ?>
                            </form>
                        </div>
                    <?php endforeach; ?>
                <?php endif; ?>
            </div>
        </div>

        <div class="card">
            <h3>Current Order</h3>
            <div id="cartList">Cart is empty.</div>
            <hr>
            <p><strong>Total: ₱<span id="totalDisplay">0.00</span></strong></p>

            <form method="post" id="orderForm" onsubmit="return prepareOrderSubmit()">
                <input type="hidden" name="action" value="create_order">
                <input type="hidden" name="cart_json" id="cartJson">

                <label>Payment Method
                    <select name="payment_method" id="payMethod" onchange="togglePaymentFields()">
                        <option value="cash">Cash</option>
                        <option value="gcash">GCash</option>
                    </select>
                </label>

                <div id="cashBox" style="margin-top:8px;">
                    <label>Cash Given (₱)
                        <input type="number" step="0.01" min="0" name="cash_given" id="cashGiven"
                            oninput="updateChange()">
                    </label>
                    <p>Change: <strong>₱<span id="changeDisplay">0.00</span></strong></p>
                </div>

                <div id="gcashBox" style="margin-top:8px; display:none;">
                    <label>GCash Reference No.
                        <input type="text" maxlength="30" name="gcash_ref" id="gcashRef">
                    </label>
                </div>

                <div style="display:flex; gap:8px; margin-top:12px;">
                    <button type="button" onclick="clearCart()">Clear</button>
                    <button type="submit" class="primary" style="flex:1;">Save &amp; Print Ticket</button>
                </div>
            </form>
        </div>
    </div>

    <script>
        let cart = [];

        function addItem(item) {
            const existing = cart.find(x => x.item_id === item.item_id);
            if (existing) {
                if (existing.quantity < 99) existing.quantity += 1;
            } else {
                cart.push({ item_id: item.item_id, name: item.name, price: item.price, quantity: 1, note: '' });
            }
            renderCart();
        }

        function changeQty(idx, delta) {
            cart[idx].quantity += delta;
            if (cart[idx].quantity <= 0) cart.splice(idx, 1);
            renderCart();
        }

        function setNote(idx, val) {
            cart[idx].note = val.slice(0, 100);
        }

        function clearCart() {
            cart = [];
            renderCart();
        }

        function getTotal() {
            return cart.reduce((sum, x) => sum + (x.price * x.quantity), 0);
        }

        function togglePaymentFields() {
            const m = document.getElementById('payMethod').value;
            document.getElementById('cashBox').style.display = m === 'cash' ? 'block' : 'none';
            document.getElementById('gcashBox').style.display = m === 'gcash' ? 'block' : 'none';
            updateChange();
        }

        function updateChange() {
            const total = getTotal();
            const given = parseFloat(document.getElementById('cashGiven').value || '0');
            const diff = given - total;
            document.getElementById('changeDisplay').textContent = (diff > 0 ? diff : 0).toFixed(2);
        }

        function renderCart() {
            const box = document.getElementById('cartList');
            if (cart.length === 0) {
                box.innerHTML = 'Cart is empty.';
                document.getElementById('totalDisplay').textContent = '0.00';
                updateChange();
                return;
            }
            box.innerHTML = cart.map((x, i) => `
        <div class="cart-row" style="flex-direction:column; align-items:stretch;">
          <div style="display:flex; justify-content:space-between; align-items:center;">
            <span><strong>${x.name}</strong> (₱${(x.price * x.quantity).toFixed(2)})</span>
            <div style="display:flex; gap:6px; align-items:center;">
              <button type="button" onclick="changeQty(${i}, -1)">-</button>
              <span>${x.quantity}</span>
              <button type="button" onclick="changeQty(${i}, 1)">+</button>
            </div>
          </div>
          <input type="text" placeholder="Note (max 100 chars)" maxlength="100" value="${x.note.replace(/"/g, '&quot;')}" oninput="setNote(${i}, this.value)" style="margin-top:6px;">
        </div>
      `).join('');
            document.getElementById('totalDisplay').textContent = getTotal().toFixed(2);
            updateChange();
        }

        function prepareOrderSubmit() {
            if (cart.length === 0) {
                alert('Add at least one item first.');
                return false;
            }
            const method = document.getElementById('payMethod').value;
            const total = getTotal();
            if (method === 'cash') {
                const given = parseFloat(document.getElementById('cashGiven').value || '0');
                if (given < total) {
                    alert('Cash given is less than total.');
                    return false;
                }
            } else if (method === 'gcash') {
                const ref = document.getElementById('gcashRef').value.trim();
                if (!ref) {
                    alert('GCash reference number is required.');
                    return false;
                }
            }
            document.getElementById('cartJson').value = JSON.stringify(
                cart.map(({ item_id, quantity, note }) => ({ item_id, quantity, note }))
            );
            return true;
        }
    </script>
</body>

</html>