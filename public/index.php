<?php

declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';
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
$authUser = require_login();                 // redirects to login.php when signed out
$cashier = make_cashier($pdo, $authUser);    // acting user comes from the session
$menuObjects = MenuItem::listAvailable($pdo);
$menuById = [];
foreach ($menuObjects as $m) {
    $menuById[$m->getItemId()] = $m;
}

// Show the result of the previous POST once (so refreshing never saves an order twice)
$flash = $_SESSION['flash'] ?? [];
unset($_SESSION['flash']);
$error = $flash['error'] ?? null;
$saved = $flash['saved'] ?? null;

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $action = $_POST['action'] ?? 'create_order';
    $result = [];

    try {
        if ($action === 'create_order') {
            $rawCart = json_decode((string) ($_POST['cart_json'] ?? '[]'), true, 512, JSON_THROW_ON_ERROR);
            $lineSpecs = [];
            $total = 0.0;
            foreach ($rawCart as $row) {
                $itemId = (int) ($row['item_id'] ?? 0);
                $qty = (int) ($row['quantity'] ?? 0);
                if (isset($menuById[$itemId]) && $qty >= 1) {
                    $lineSpecs[] = [
                        'menuItem' => $menuById[$itemId],
                        'quantity' => $qty,
                        'note' => (string) ($row['note'] ?? ''),
                    ];
                    $total += $menuById[$itemId]->getPrice() * $qty;
                }
            }

            $method = (string) ($_POST['payment_method'] ?? 'cash');
            $cashGiven = null;
            if ($method === 'cash') {
                $input = trim((string) ($_POST['cash_given'] ?? '0'));
                // shortcut: defaults empty cash_given to 0.0; change if empty input should mean exact change
                $cashGiven = $input === '' ? 0.0 : (float) $input;
            }
            $gcashRef = $method === 'gcash' ? trim((string) ($_POST['gcash_ref'] ?? '')) : null;

            $payment = new Payment(method: $method, cashGiven: $cashGiven, gcashRefNo: $gcashRef);
            $order = $cashier->createOrder($lineSpecs, $payment);

            $ticket = $order->getTickets()[0] ?? null;
            if ($ticket !== null) {
                $text = $ticket->buildReceiptText(
                    orderNo: $order->getOrderNo(),
                    orderTime: $order->getCreatedAt(),
                    cashier: $cashier->getFullName(),
                    orderItems: $order->getItems(),
                    totalAmount: $order->getTotalAmount(),
                    payment: $payment
                );
                $ticket->print($cashier->getUserId());
                $result['saved'] = [
                    'no' => $order->getOrderNo(),
                    'total' => $order->getTotalAmount(),
                    'text' => $text,
                    'url' => $ticket->getRawbtUrl(),
                    'ticket_id' => $ticket->getTicketId(),
                ];
            }
        } elseif ($action === 'mark_printed') {
            $tId = (int) ($_POST['ticket_id'] ?? 0);
            if ($tId > 0) {
                $t = new \Ord3rly\Models\Ticket($pdo, ticketId: $tId);
                $t->updatePrintStatus($cashier->getUserId(), 'printed');
            }
        }
    } catch (\Throwable $e) {
        $result['error'] = friendly_error($e);
    }

    $_SESSION['flash'] = $result;
    header('Location: index.php');
    exit;
}

$categories = $pdo->query('SELECT category_id, name FROM public.categories WHERE NOT is_deleted ORDER BY category_id')->fetchAll(PDO::FETCH_ASSOC);
$railCount = count($cashier->getActiveOrders());
$pageTitle = 'Ord3rly POS';
$active = 'pos';
?>
<?php require __DIR__ . '/partials/header.php'; ?>

<div class="pos" id="pos">
    <section class="pos-menu">
        <?php if ($error !== null): ?>
            <div class="alert alert-danger mb-0"><?= htmlspecialchars($error) ?></div>
        <?php endif; ?>

        <?php if ($saved !== null): ?>
            <div class="alert alert-success mb-0">
                <strong>Saved Order #<?= (int) $saved['no'] ?></strong> · ₱<?= number_format($saved['total'], 2) ?>
                <details class="my-2">
                    <summary>View ticket</summary>
                    <pre class="receipt"><?= htmlspecialchars($saved['text']) ?></pre>
                </details>
                <form method="post" class="d-flex gap-2">
                    <?= csrf_field() ?>
                    <input type="hidden" name="action" value="mark_printed">
                    <input type="hidden" name="ticket_id" value="<?= (int) $saved['ticket_id'] ?>">
                    <a class="btn btn-primary btn-sm" href="<?= htmlspecialchars($saved['url']) ?>">Print via RawBT</a>
                    <button class="btn btn-light btn-sm" type="submit">Mark Ticket Printed</button>
                </form>
            </div>
        <?php endif; ?>

        <div class="toolbar">
            <div class="input-icon">
                <i class="fa-solid fa-magnifying-glass"></i>
                <input id="q" type="search" class="form-control" placeholder="Search the menu…" autocomplete="off">
            </div>
            <button id="mto" class="btn btn-light btn-filter" type="button">
                <i class="fa-solid fa-fire-burner"></i><span>Made-To-Order Only</span>
            </button>
        </div>

        <div class="cat-strip">
            <button class="cat-btn active" data-cat="all" type="button"><i
                    class="fa-solid fa-utensils"></i><span>All</span></button>
            <?php foreach ($categories as $cat): ?>
                <button class="cat-btn" data-cat="<?= (int) $cat['category_id'] ?>" type="button">
                    <i class="fa-solid fa-bowl-food"></i><span><?= htmlspecialchars($cat['name']) ?></span>
                </button>
            <?php endforeach; ?>
        </div>

        <div class="pos-scroll">
            <div class="menu-grid">
                <?php foreach ($menuObjects as $item): ?>
                    <button type="button" class="dish" data-id="<?= $item->getItemId() ?>"
                        data-cat="<?= $item->getCategoryId() ?>" data-name="<?= htmlspecialchars($item->getName()) ?>"
                        data-price="<?= $item->getPrice() ?>" data-mto="<?= $item->isMadeToOrder() ? 1 : 0 ?>">
                        <div>
                            <div class="dish-name"><?= htmlspecialchars($item->getName()) ?></div>
                            <div class="dish-meta">
                                <?php if ($item->isMadeToOrder()): ?>
                                    <span class="chip chip-mto"><i class="fa-solid fa-fire-burner"></i> Made-To-Order</span>
                                <?php else: ?>
                                    <span class="chip chip-ready">Ready to serve</span>
                                <?php endif; ?>
                            </div>
                        </div>
                        <div class="dish-price num">
                            <span>₱<?= number_format($item->getPrice(), 2) ?></span><i class="fa-solid fa-plus"></i>
                        </div>
                    </button>
                <?php endforeach; ?>
            </div>
        </div>
    </section>

    <aside class="ticket">
        <form method="post" id="orderForm" class="ticket-form">
            <?= csrf_field() ?>
            <input type="hidden" name="action" value="create_order">
            <input type="hidden" name="cart_json" id="cartJson">
            <input type="hidden" name="payment_method" id="payMethod" value="cash">

            <div class="ticket-head">
                <div>
                    <h2>Order Details</h2>
                    <div class="small text-muted" id="tcount"></div>
                </div>
                <div class="d-flex gap-2">
                    <button id="clear" class="btn btn-outline-danger btn-sm" type="button">Clear</button>
                    <button id="closeT" class="btn btn-light btn-sm btn-icon d-lg-none" type="button"
                        aria-label="Close"><i class="fa-solid fa-xmark"></i></button>
                </div>
            </div>

            <div class="ticket-lines" id="lines"></div>

            <div class="ticket-foot">
                <div class="pay-methods">
                    <button class="btn active" data-method="Cash" type="button"><i
                            class="fa-solid fa-money-bill-wave"></i>Cash</button>
                    <button class="btn" data-method="GCash" type="button"><i
                            class="fa-solid fa-qrcode"></i>GCash</button>
                </div>
                <div class="pay-panel" id="cashp">
                    <div class="d-flex align-items-center justify-content-between gap-2">
                        <label class="fw-semibold" for="cash">Cash given (₱)</label>
                        <!-- Inside #cashp in public/index.php: -->
                        <input id="cash" name="cash_given" type="number" step="0.01" min="0" value="0"
                            class="form-control text-end fw-bold" style="max-width:132px" placeholder="0">
                    </div>
                    <div class="quick-cash">
                        <button class="btn btn-light" data-cash="" type="button">Exact</button>
                        <?php foreach ([100, 200, 500, 1000] as $v): ?>
                            <button class="btn btn-light" data-cash="<?= $v ?>" type="button"><?= $v ?></button>
                        <?php endforeach; ?>
                    </div>
                    <div class="change-row"><span id="chlbl">Change</span><b class="num" id="change">₱0.00</b></div>
                </div>
                <div class="pay-panel" id="gcp" hidden>
                    <label class="form-label mb-1" for="ref">GCash Reference # <span
                            class="text-muted">(optional)</span></label> <input id="ref" name="gcash_ref"
                        class="form-control" maxlength="30">
                </div>
                <div class="total-row"><span class="lbl">Total Amount</span><span class="amt num"
                        id="total">₱0.00</span></div>
                <button id="save" class="btn btn-primary btn-save w-100" type="submit" disabled><i
                        class="fa-solid fa-print"></i>Save &amp; Print</button>
            </div>
        </form>
    </aside>

    <button class="btn btn-primary cart-fab" id="fab" type="button"><i class="fa-solid fa-cart-shopping"></i><span
            id="fab-t"></span></button>
</div>

<script src="assets/js/pos.js"></script>
<?php require __DIR__ . '/partials/footer.php'; ?>