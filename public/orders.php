<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';
require_once __DIR__ . '/../models/User.php';
require_once __DIR__ . '/../models/Cashier.php';
require_once __DIR__ . '/../models/Order.php';

use Ord3rly\Models\Cashier;

/** @var PDO $pdo */
$authUser = require_login();                 // redirects to login.php when signed out
$cashier = make_cashier($pdo, $authUser);    // acting user comes from the session


if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();

    try {
        $orderId = (int) ($_POST['order_id'] ?? 0);
        $action = (string) ($_POST['action'] ?? '');

        // Resolve the logged-in user ID.
        $rawUserId = is_array($authUser)
            ? ($authUser['user_id'] ?? $authUser['id'] ?? null)
            : (is_object($authUser)
                ? ($authUser->userId ?? $authUser->user_id ?? $authUser->id ?? null)
                : null);

        $userId = (int) ($rawUserId ?? $_SESSION['user_id'] ?? 0);

        if ($userId <= 0) {
            throw new RuntimeException('Missing user ID.');
        }

        if ($orderId <= 0) {
            throw new InvalidArgumentException('Invalid order ID.');
        }

        // Find the order.
        $order = \Ord3rly\Models\Order::find($pdo, $orderId);

        if ($order === null) {
            throw new InvalidArgumentException(
                "Order #{$orderId} not found."
            );
        }

        // CANCEL ORDER
        if ($action === 'cancel_order') {

            $rawReason = trim(
                (string) ($_POST['cancel_reason'] ?? '')
            );

            $reason = $rawReason !== '' ? $rawReason : null;

            $order->cancel($userId, $reason);

        }

        // UPDATE ORDER STATUS
        elseif (isset($_POST['status'])) {

            $nextStatus = trim((string) $_POST['status']);

            // Only allow valid forward transitions.
            $allowedTransitions = [
                'pending' => 'preparing',
                'preparing' => 'ready',
                'ready' => 'served',
            ];

            $currentStatus = $order->getStatus();

            $expectedStatus = $allowedTransitions[$currentStatus] ?? null;

            if ($expectedStatus === null || $nextStatus !== $expectedStatus) {
                throw new DomainException(
                    'Invalid order status transition.'
                );
            }

            // Call the existing Order model method.
            $order->setStatus($nextStatus, $userId);

        } else {
            throw new InvalidArgumentException('Invalid order action.');
        }

    } catch (\Throwable $e) {
        $_SESSION['order_error'] = friendly_error($e);
    }

    header('Location: orders.php');
    exit;
}


$error = $_SESSION['order_error'] ?? null;
unset($_SESSION['order_error']);

$activeOrders = $cashier->getActiveOrders();
$details = $pdo->prepare('SELECT * FROM public.fn_order_details(:id)');

// current status => [next status, button label, chip class]
$flow = [
    'pending' => ['preparing', 'Start Preparing', 'chip-pending'],
    'preparing' => ['ready', 'Mark Ready', 'chip-preparing'],
    'ready' => ['served', 'Mark Served', 'chip-rdy'],
];

$railCount = count($activeOrders);
$pageTitle = 'Ord3rly — Active Orders';
$active = 'orders';
require __DIR__ . '/partials/header.php';
?>

<div class="page">
    <div class="page-head">
        <div>
            <h1>Active Orders &amp; Kitchen Queue</h1>
            <p>Move tickets from Pending to Served, or cancel with a reason.</p>
        </div>
        <a class="btn btn-light" href="orders.php"><i class="fa-solid fa-rotate"></i>Refresh</a>
    </div>

    <?php if ($error !== null): ?>
        <div class="alert alert-danger"><?= htmlspecialchars($error) ?></div>
    <?php endif; ?>

    <?php if ($activeOrders === []): ?>
        <div class="empty card-flat py-5"><i class="fa-solid fa-bell-concierge"></i>Kitchen queue is clear</div>
    <?php else: ?>
        <div class="queue">
            <?php foreach ($activeOrders as $ord): ?>
                <?php
                [$next, $label, $chip] = $flow[$ord['status']];
                $details->execute([':id' => $ord['order_id']]);
                ?>
                <article class="qcard">
                    <div class="qcard-head">
                        <div>
                            <span class="qnum">#<?= (int) $ord['order_no'] ?></span>
                            <div class="elapsed"><?= date('g:i A', strtotime($ord['created_at'])) ?> ·
                                <?= htmlspecialchars($ord['cashier']) ?>
                            </div>
                        </div>
                        <span class="chip <?= $chip ?>"><?= ucfirst($ord['status']) ?></span>
                    </div>
                    <div class="qbody">
                        <ul class="qitems">
                            <?php foreach ($details->fetchAll() as $line): ?>
                                <li>
                                    <span class="q"><?= (int) $line['quantity'] ?>×</span>
                                    <span>
                                        <?= htmlspecialchars($line['item_name']) ?>
                                        <?php if (!empty($line['note'])): ?>
                                            <span class="n"><?= htmlspecialchars($line['note']) ?></span>
                                        <?php endif; ?>
                                    </span>
                                </li>
                            <?php endforeach; ?>
                        </ul>
                        <div class="qpay"><span>Total</span><b>₱<?= number_format((float) $ord['total_amount'], 2) ?></b></div>
                    </div>
                    <!-- Inside <div class="qfoot"> in public/orders.php (replaces old cancel form): -->
                    <div class="qfoot">
                        <?php if (in_array((string) ($ord['status'] ?? ''), ['pending', 'preparing'], true)): ?>
                            <form method="post" class="d-flex gap-1 align-items-center"
                                onsubmit="return confirm('Cancel this order before it is ready?');">
                                <?= csrf_field() ?>
                                <input type="hidden" name="action" value="cancel_order">
                                <input type="hidden" name="order_id" value="<?= (int) $ord['order_id'] ?>">
                                <input type="text" name="cancel_reason" class="form-control form-control-sm"
                                    placeholder="Reason (optional)" maxlength="255">
                                <button class="btn btn-outline-danger btn-sm" type="submit">Cancel Order</button>
                            </form>
                        <?php endif; ?>
                        <form method="post" class="flex-grow-1">
                            <?= csrf_field() ?>
                            <input type="hidden" name="order_id" value="<?= (int) $ord['order_id'] ?>">
                            <button class="btn btn-primary w-100" type="submit" name="status"
                                value="<?= $next ?>"><?= $label ?></button>
                        </form>
                    </div>
                </article>
            <?php endforeach; ?>
        </div>
    <?php endif; ?>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>