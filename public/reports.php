<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';
require_once __DIR__ . '/../models/User.php';
require_once __DIR__ . '/../models/Admin.php';

/** @var PDO $pdo */
$authUser = require_role('admin');
$admin = make_admin($pdo, $authUser);

/* ---------- date range ---------- */

const MAX_RANGE_DAYS = 366;

$tz = new DateTimeZone('Asia/Manila');
$today = new DateTimeImmutable('today', $tz);

function parse_ymd(mixed $v, DateTimeZone $tz): ?DateTimeImmutable
{
    if (!is_string($v) || $v === '') {
        return null;
    }
    $d = DateTimeImmutable::createFromFormat('!Y-m-d', $v, $tz);
    return ($d !== false && $d->format('Y-m-d') === $v) ? $d : null;
}

/** key => [label, from, to] */
$presets = [
    'today'     => ['Today',        $today,                                       $today],
    'yesterday' => ['Yesterday',    $today->modify('-1 day'),                     $today->modify('-1 day')],
    '7d'        => ['Last 7 days',  $today->modify('-6 days'),                    $today],
    'month'     => ['This month',   $today->modify('first day of this month'),    $today],
    'lastmonth' => ['Last month',   $today->modify('first day of last month'),    $today->modify('last day of last month')],
];

$from = $to = $today;
$range = (string) ($_GET['range'] ?? '');
if (isset($presets[$range])) {
    [, $from, $to] = $presets[$range];
} else {
    $f = parse_ymd($_GET['from'] ?? null, $tz);
    $t = parse_ymd($_GET['to'] ?? null, $tz);
    if ($f !== null && $t !== null) {
        [$from, $to] = $f <= $t ? [$f, $t] : [$t, $f];
    }
}

$notice = null;
if ($from->diff($to)->days > MAX_RANGE_DAYS - 1) {
    $from = $to->modify('-' . (MAX_RANGE_DAYS - 1) . ' days');
    $notice = 'Ranges are limited to ' . MAX_RANGE_DAYS . ' days; showing the latest ' . MAX_RANGE_DAYS . ' days up to ' . $to->format('M j, Y') . '.';
}
$fromS = $from->format('Y-m-d');
$toS = $to->format('Y-m-d');

/* ---------- data ---------- */

$error = null;
$summary = $byDay = $byCashier = $best = $mto = [];
try {
    $summary   = $admin->salesSummary($fromS, $toS);
    $byDay     = $admin->salesByDay($fromS, $toS);
    $byCashier = $admin->salesByCashier($fromS, $toS);
    $best      = $admin->bestSellers($fromS, $toS, 10);
    $mto       = $admin->madeToOrderSales($fromS, $toS);
} catch (\Throwable $ex) {
    $error = friendly_error($ex);
    if (stripos($error, 'does not exist') !== false) {
        $error .= ' — run schema/migration_01_auth_reports.sql on the database first.';
    }
}

$orders    = (int) ($summary['order_count'] ?? 0);
$gross     = (float) ($summary['gross_sales'] ?? 0);
$avg       = (float) ($summary['avg_order'] ?? 0);
$cash      = (float) ($summary['cash_sales'] ?? 0);
$gcash     = (float) ($summary['gcash_sales'] ?? 0);
$cancelN   = (int) ($summary['cancelled_count'] ?? 0);
$cancelAmt = (float) ($summary['cancelled_amount'] ?? 0);
$pct = static fn(float $part, float $whole): float => $whole > 0 ? round($part / $whole * 100, 1) : 0.0;

/* ---------- CSV export ---------- */

if (($_GET['export'] ?? '') === 'csv' && $error === null) {
    // Guard against spreadsheet formula injection in text cells (item / cashier names).
    $safe = static fn(mixed $v): mixed => is_string($v) && preg_match('/^[=+\-@\t\r]/', $v) === 1 ? "'" . $v : $v;

    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="ord3rly_sales_' . $fromS . '_to_' . $toS . '.csv"');
    $out = fopen('php://output', 'w');
    fwrite($out, "\xEF\xBB\xBF"); // UTF-8 BOM so Excel reads it correctly
    $put = static function (array $cells) use ($out, $safe): void {
        fputcsv($out, array_map($safe, $cells), ',', '"', '');
    };

    $put(['Ord3rly sales report', $fromS . ' to ' . $toS, 'Generated ' . date('Y-m-d H:i')]);
    $put([]);
    $put(['SUMMARY']);
    $put(['Paid orders', $orders]);
    $put(['Gross sales', number_format($gross, 2, '.', '')]);
    $put(['Average order', number_format($avg, 2, '.', '')]);
    $put(['Cash sales', number_format($cash, 2, '.', '')]);
    $put(['GCash sales', number_format($gcash, 2, '.', '')]);
    $put(['Cancelled orders', $cancelN]);
    $put(['Cancelled amount', number_format($cancelAmt, 2, '.', '')]);
    $put([]);
    $put(['SALES BY DAY']);
    $put(['Date', 'Orders', 'Sales']);
    foreach ($byDay as $r) {
        $put([$r['order_date'], $r['order_count'], $r['total_sales']]);
    }
    $put([]);
    $put(['BY CASHIER']);
    $put(['Cashier', 'Orders', 'Sales']);
    foreach ($byCashier as $r) {
        $put([$r['cashier'], $r['order_count'], $r['total_sales']]);
    }
    $put([]);
    $put(['BEST SELLERS']);
    $put(['Item', 'Qty sold', 'Sales']);
    foreach ($best as $r) {
        $put([$r['item_name'], $r['qty_sold'], $r['sales']]);
    }
    $put([]);
    $put(['MADE-TO-ORDER SALES']);
    $put(['Item', 'Qty sold', 'Sales']);
    foreach ($mto as $r) {
        $put([$r['item_name'], $r['qty_sold'], $r['sales']]);
    }
    fclose($out);
    exit;
}

/* ---------- page ---------- */

$isSingleDay = $fromS === $toS;
$rangeLabel = $isSingleDay ? $from->format('l, F j, Y') : $from->format('M j, Y') . ' – ' . $to->format('M j, Y');
$maxDay = 0.0;
foreach ($byDay as $r) {
    $maxDay = max($maxDay, (float) $r['total_sales']);
}
$csvUrl = 'reports.php?' . http_build_query(['from' => $fromS, 'to' => $toS, 'export' => 'csv']);

$pageTitle = 'Ord3rly — Sales Reports';
$active = 'reports';
require __DIR__ . '/partials/header.php';
?>

<div class="page">
    <div class="page-head">
        <div>
            <h1>Sales Reports</h1>
            <p><?= e($rangeLabel) ?> · paid, non-cancelled orders</p>
        </div>
        <?php if ($error === null): ?>
            <a class="btn btn-light" href="<?= e($csvUrl) ?>"><i class="fa-solid fa-file-csv"></i> Export CSV</a>
        <?php endif; ?>
    </div>

    <div class="d-flex flex-wrap align-items-center gap-3 mb-3">
        <div class="seg seg-scroll">
            <?php foreach ($presets as $key => [$label, $pf, $pt]): ?>
                <a class="btn <?= ($pf->format('Y-m-d') === $fromS && $pt->format('Y-m-d') === $toS) ? 'active' : '' ?>"
                    href="reports.php?range=<?= e($key) ?>"><?= e($label) ?></a>
            <?php endforeach; ?>
        </div>
        <form method="get" class="d-flex align-items-center gap-2 flex-wrap">
            <input class="form-control" style="width:auto" type="date" name="from" value="<?= e($fromS) ?>" max="<?= e($today->format('Y-m-d')) ?>" required aria-label="From date">
            <span class="text-muted">to</span>
            <input class="form-control" style="width:auto" type="date" name="to" value="<?= e($toS) ?>" max="<?= e($today->format('Y-m-d')) ?>" required aria-label="To date">
            <button class="btn btn-primary" type="submit">Apply</button>
        </form>
    </div>

    <?php if ($notice !== null): ?>
        <div class="alert alert-warning"><?= e($notice) ?></div>
    <?php endif; ?>
    <?php if ($error !== null): ?>
        <div class="alert alert-danger"><?= e($error) ?></div>
    <?php else: ?>

        <div class="row g-3 mb-3">
            <div class="col-6 col-xl-3">
                <div class="card kpi main">
                    <div class="kpi-top"><span>Gross sales</span><span class="kpi-ic"><i class="fa-solid fa-coins"></i></span></div>
                    <div class="kpi-val num"><?= e(peso($gross)) ?></div>
                    <div class="kpi-sub"><?= $isSingleDay ? 'for the day' : 'across ' . count($byDay) . ' trading day(s)' ?></div>
                </div>
            </div>
            <div class="col-6 col-xl-3">
                <div class="card kpi">
                    <div class="kpi-top"><span>Paid orders</span><span class="kpi-ic"><i class="fa-solid fa-receipt"></i></span></div>
                    <div class="kpi-val num"><?= number_format($orders) ?></div>
                    <div class="kpi-sub">served or in progress</div>
                </div>
            </div>
            <div class="col-6 col-xl-3">
                <div class="card kpi">
                    <div class="kpi-top"><span>Average order</span><span class="kpi-ic"><i class="fa-solid fa-chart-line"></i></span></div>
                    <div class="kpi-val num"><?= e(peso($avg)) ?></div>
                    <div class="kpi-sub">per paid order</div>
                </div>
            </div>
            <div class="col-6 col-xl-3">
                <div class="card kpi">
                    <div class="kpi-top"><span>Cancelled</span><span class="kpi-ic"><i class="fa-solid fa-ban"></i></span></div>
                    <div class="kpi-val num"><?= number_format($cancelN) ?></div>
                    <div class="kpi-sub"><?= e(peso($cancelAmt)) ?> not counted in sales</div>
                </div>
            </div>
        </div>

        <?php if ($orders === 0 && $cancelN === 0): ?>
            <div class="empty card-flat py-5"><i class="fa-solid fa-chart-line"></i>No orders in this date range</div>
        <?php else: ?>

            <div class="row g-3 mb-3">
                <div class="col-lg-6">
                    <div class="card set-card h-100">
                        <h3>Payment methods</h3>
                        <?php foreach ([['Cash', 'money-bill-wave', $cash], ['GCash', 'qrcode', $gcash]] as [$lbl, $ic, $amt]): ?>
                            <div class="mb-3">
                                <div class="d-flex justify-content-between mb-1">
                                    <span><i class="fa-solid fa-<?= $ic ?> me-2 text-muted"></i><?= e($lbl) ?></span>
                                    <span class="num"><b><?= e(peso($amt)) ?></b> <span class="text-muted">· <?= $pct($amt, $gross) ?>%</span></span>
                                </div>
                                <div class="bar"><i style="width:<?= $pct($amt, $gross) ?>%"></i></div>
                            </div>
                        <?php endforeach; ?>
                    </div>
                </div>
                <div class="col-lg-6">
                    <div class="card set-card h-100 table-responsive">
                        <h3>By cashier</h3>
                        <?php if ($byCashier === []): ?>
                            <div class="text-muted">No paid orders.</div>
                        <?php else: ?>
                            <table class="table table-hover mb-0">
                                <thead><tr><th>Cashier</th><th class="text-end">Orders</th><th class="text-end">Sales</th></tr></thead>
                                <tbody>
                                    <?php foreach ($byCashier as $r): ?>
                                        <tr>
                                            <td><?= e((string) $r['cashier']) ?></td>
                                            <td class="text-end num"><?= number_format((int) $r['order_count']) ?></td>
                                            <td class="text-end num"><?= e(peso($r['total_sales'])) ?></td>
                                        </tr>
                                    <?php endforeach; ?>
                                </tbody>
                            </table>
                        <?php endif; ?>
                    </div>
                </div>
            </div>

            <div class="card set-card table-responsive mb-3">
                <h3>Sales by day</h3>
                <table class="table table-hover mb-0">
                    <thead><tr><th>Date</th><th class="text-end">Orders</th><th class="text-end">Sales</th><th style="width:40%"></th></tr></thead>
                    <tbody>
                        <?php foreach ($byDay as $r): ?>
                            <tr>
                                <td><?= e(date('D, M j, Y', strtotime((string) $r['order_date']))) ?></td>
                                <td class="text-end num"><?= number_format((int) $r['order_count']) ?></td>
                                <td class="text-end num"><?= e(peso($r['total_sales'])) ?></td>
                                <td><div class="rpt-bar"><div class="bar"><i style="width:<?= $maxDay > 0 ? round((float) $r['total_sales'] / $maxDay * 100, 1) : 0 ?>%"></i></div></div></td>
                            </tr>
                        <?php endforeach; ?>
                        <tr class="rpt-total">
                            <td>Total</td>
                            <td class="text-end num"><?= number_format($orders) ?></td>
                            <td class="text-end num"><?= e(peso($gross)) ?></td>
                            <td></td>
                        </tr>
                    </tbody>
                </table>
            </div>

            <div class="row g-3 mb-3">
                <div class="col-lg-6">
                    <div class="card set-card h-100 table-responsive">
                        <h3><i class="fa-solid fa-trophy me-2 text-muted"></i>Best sellers</h3>
                        <?php if ($best === []): ?>
                            <div class="text-muted">No items sold.</div>
                        <?php else: ?>
                            <table class="table table-hover mb-0">
                                <thead><tr><th>#</th><th>Item</th><th class="text-end">Qty</th><th class="text-end">Sales</th></tr></thead>
                                <tbody>
                                    <?php foreach ($best as $i => $r): ?>
                                        <tr>
                                            <td class="text-muted"><?= $i + 1 ?></td>
                                            <td><?= e((string) $r['item_name']) ?></td>
                                            <td class="text-end num"><?= number_format((int) $r['qty_sold']) ?></td>
                                            <td class="text-end num"><?= e(peso($r['sales'])) ?></td>
                                        </tr>
                                    <?php endforeach; ?>
                                </tbody>
                            </table>
                        <?php endif; ?>
                    </div>
                </div>
                <div class="col-lg-6">
                    <div class="card set-card h-100 table-responsive">
                        <h3><i class="fa-solid fa-fire-burner me-2 text-muted"></i>Made-to-order sales</h3>
                        <?php if ($mto === []): ?>
                            <div class="text-muted">No made-to-order items sold.</div>
                        <?php else: ?>
                            <table class="table table-hover mb-0">
                                <thead><tr><th>Item</th><th class="text-end">Qty</th><th class="text-end">Sales</th></tr></thead>
                                <tbody>
                                    <?php foreach ($mto as $r): ?>
                                        <tr>
                                            <td><?= e((string) $r['item_name']) ?></td>
                                            <td class="text-end num"><?= number_format((int) $r['qty_sold']) ?></td>
                                            <td class="text-end num"><?= e(peso($r['sales'])) ?></td>
                                        </tr>
                                    <?php endforeach; ?>
                                </tbody>
                            </table>
                        <?php endif; ?>
                    </div>
                </div>
            </div>

        <?php endif; ?>
    <?php endif; ?>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>
