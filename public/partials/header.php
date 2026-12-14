<?php
/* Shared page top + sidebar. Set $pageTitle, $active and $railCount before including. */
$me = auth_user() ?? ['full_name' => '', 'role' => ''];

// key => [href, icon, label, roles allowed to see it]
$links = [
    'pos'     => ['index.php',   'cash-register', 'Cashier POS',   ['admin', 'cashier']],
    'orders'  => ['orders.php',  'fire-burner',   'Active Orders', ['admin', 'cashier']],
    'reports' => ['reports.php', 'chart-line',    'Sales Reports', ['admin']],
    'admin'   => ['admin.php',   'user-shield',   'Menu & Admin',  ['admin']],
    'staff'   => ['staff.php',   'users',         'Staff',         ['admin']],
];
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">
    <title><?= htmlspecialchars($pageTitle) ?></title>
    <link rel="icon" href="assets/icons/icon-192.png">
    <link rel="apple-touch-icon" href="assets/icons/icon-512.png">
    <link rel="stylesheet" href="assets/css/bootstrap.min.css">
    <link rel="stylesheet" href="assets/css/fontawesome.min.css">
    <link rel="stylesheet" href="assets/css/solid.min.css">
    <link rel="stylesheet" href="assets/css/theme.css">
    <link rel="stylesheet" href="assets/css/ord3rly.css">
    <link rel="stylesheet" href="assets/css/responsive.css">
</head>

<body>
    <div id="app">
        <aside class="rail">
            <div>
                <div class="rail-brand">
                    <div class="rail-logo"><i class="fa-solid fa-utensils"></i></div>
                    <div>
                        <div class="rail-title">JAME ORD3RLY</div>
                        <div class="rail-sub">PUP Sto. Tomas Canteen</div>
                    </div>
                </div>
                <nav class="rail-nav">
                    <?php foreach ($links as $key => [$href, $ic, $label, $roles]): ?>
                        <?php if (!in_array($me['role'], $roles, true)) {
                            continue;
                        } ?>
                        <a class="rail-link <?= $active === $key ? 'active' : '' ?>" href="<?= $href ?>" title="<?= htmlspecialchars($label) ?>">
                            <i class="fa-solid fa-<?= $ic ?>"></i><span class="lbl"><?= htmlspecialchars($label) ?></span>
                            <?php if ($key === 'orders' && !empty($railCount)): ?>
                                <span class="rail-badge"><?= (int) $railCount ?></span>
                            <?php endif; ?>
                        </a>
                    <?php endforeach; ?>
                </nav>
            </div>
            <?php if ($me['full_name'] !== ''): ?>
                <div class="rail-foot">
                    <div class="who">
                        <div class="avatar"><?= e(mb_strtoupper(mb_substr($me['full_name'], 0, 1))) ?></div>
                        <div>
                            <div class="who-name"><?= e($me['full_name']) ?></div>
                            <div class="who-role"><?= e(ucfirst($me['role'])) ?></div>
                        </div>
                    </div>
                    <form method="post" action="logout.php">
                        <?= csrf_field() ?>
                        <button class="btn btn-light w-100" type="submit" title="Sign out">
                            <i class="fa-solid fa-right-from-bracket"></i><span class="signout-lbl ms-2">Sign out</span>
                        </button>
                    </form>
                </div>
            <?php endif; ?>
        </aside>
        <main id="view">