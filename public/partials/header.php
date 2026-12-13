<?php
/* Shared page top + sidebar. Set $pageTitle, $active and $railCount before including. */
$links = [
    'pos'    => ['index.php',  'cash-register', 'Cashier POS'],
    'orders' => ['orders.php', 'fire-burner',   'Active Orders'],
    'admin'  => ['admin.php',  'user-shield',   'Menu & Admin'],
];
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title><?= htmlspecialchars($pageTitle) ?></title>
    <link rel="stylesheet" href="assets/css/bootstrap.min.css">
    <link rel="stylesheet" href="assets/css/fontawesome.min.css">
    <link rel="stylesheet" href="assets/css/solid.min.css">
    <link rel="stylesheet" href="assets/css/theme.css">
    <link rel="stylesheet" href="assets/css/ord3rly.css">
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
                    <?php foreach ($links as $key => [$href, $ic, $label]): ?>
                        <a class="rail-link <?= $active === $key ? 'active' : '' ?>" href="<?= $href ?>" title="<?= htmlspecialchars($label) ?>">
                            <i class="fa-solid fa-<?= $ic ?>"></i><span class="lbl"><?= htmlspecialchars($label) ?></span>
                            <?php if ($key === 'orders' && !empty($railCount)): ?>
                                <span class="rail-badge"><?= (int) $railCount ?></span>
                            <?php endif; ?>
                        </a>
                    <?php endforeach; ?>
                </nav>
            </div>
        </aside>
        <main id="view">
