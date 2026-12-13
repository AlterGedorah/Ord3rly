<?php

declare(strict_types=1);

/*
 * First-run setup: creates the very first admin account.
 * Only works while the database has no admin; afterwards it redirects to login.php.
 */

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';

/** @var PDO $pdo */
auth_start();

if (auth_user() !== null) {
    header('Location: index.php');
    exit;
}

$error = null;
$unavailable = false;
$old = ['full_name' => '', 'username' => ''];

try {
    $needsSetup = (bool) $pdo->query('SELECT public.fn_needs_setup()')->fetchColumn();
} catch (\Throwable $e) {
    $needsSetup = true;
    $unavailable = true;
    $error = 'Setup is not available yet. Run schema/migration_04_first_admin.sql on the database first. ('
        . friendly_error($e) . ')';
}

if (!$needsSetup) {
    header('Location: login.php');
    exit;
}

if (!$unavailable && $_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $old['full_name'] = trim((string) ($_POST['full_name'] ?? ''));
    $old['username'] = trim((string) ($_POST['username'] ?? ''));
    $pin = (string) ($_POST['pin'] ?? '');
    $pin2 = (string) ($_POST['pin_confirm'] ?? '');

    if ($old['full_name'] === '' || mb_strlen($old['full_name']) > 80) {
        $error = 'Full name is required (80 characters max).';
    } elseif (preg_match('/^[A-Za-z0-9_.-]{3,30}$/', $old['username']) !== 1) {
        $error = 'Username must be 3–30 characters: letters, numbers, dot, dash or underscore.';
    } elseif (preg_match('/^\d{4}$/', $pin) !== 1) {
        $error = 'PIN must be exactly 4 digits.';
    } elseif (preg_match('/^(\d)\1{3}$/', $pin) === 1 || in_array($pin, ['1234', '4321'], true)) {
        $error = 'That PIN is too easy to guess for an admin. Pick another.';
    } elseif (!hash_equals($pin, $pin2)) {
        $error = 'The two PINs do not match.';
    } else {
        try {
            $st = $pdo->prepare('SELECT public.fn_create_first_admin(:u, :h, :n)');
            $st->execute([
                ':u' => $old['username'],
                ':h' => password_hash($pin, PASSWORD_BCRYPT),
                ':n' => $old['full_name'],
            ]);
            $newId = (int) $st->fetchColumn();
            auth_set($newId, $old['username'], $old['full_name'], 'admin'); // sign them straight in
            header('Location: index.php');
            exit;
        } catch (\Throwable $ex) {
            $error = friendly_error($ex);
        }
    }
}
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Ord3rly — First-time setup</title>
    <link rel="stylesheet" href="assets/css/bootstrap.min.css">
    <link rel="stylesheet" href="assets/css/fontawesome.min.css">
    <link rel="stylesheet" href="assets/css/solid.min.css">
    <link rel="stylesheet" href="assets/css/theme.css">
    <link rel="stylesheet" href="assets/css/ord3rly.css">
</head>

<body>
    <main class="lock">
        <div class="lock-card">
            <div class="d-flex align-items-center gap-3 mb-4">
                <div class="rail-logo lock-logo"><i class="fa-solid fa-utensils"></i></div>
                <div>
                    <h1 class="h3 mb-0">Welcome to ORD3RLY</h1>
                    <div class="text-muted">First-time setup</div>
                </div>
            </div>

            <?php if ($error !== null): ?>
                <div class="alert alert-danger" role="alert"><?= e($error) ?></div>
            <?php endif; ?>

            <?php if (!$unavailable): ?>
                <h2 class="h6 mb-2">Create the admin account</h2>
                <p class="text-muted small">There are no accounts yet. This admin can manage the menu, reports and staff, and approve other people who sign up.</p>
                <form method="post" autocomplete="off" class="signup-form">
                    <?= csrf_field() ?>
                    <label class="form-label d-block">Full name
                        <input class="form-control" type="text" name="full_name" maxlength="80" value="<?= e($old['full_name']) ?>" required autofocus>
                    </label>
                    <label class="form-label d-block">Username
                        <input class="form-control" type="text" name="username" minlength="3" maxlength="30" pattern="[A-Za-z0-9_.\-]{3,30}" autocapitalize="none" spellcheck="false" value="<?= e($old['username']) ?>" required>
                        <span class="form-text">Letters, numbers, dot, dash or underscore.</span>
                    </label>
                    <div class="row g-2">
                        <div class="col-6">
                            <label class="form-label d-block">PIN
                                <input class="form-control" type="password" name="pin" inputmode="numeric" pattern="[0-9]{4}" maxlength="4" autocomplete="new-password" required>
                            </label>
                        </div>
                        <div class="col-6">
                            <label class="form-label d-block">Confirm PIN
                                <input class="form-control" type="password" name="pin_confirm" inputmode="numeric" pattern="[0-9]{4}" maxlength="4" autocomplete="new-password" required>
                            </label>
                        </div>
                    </div>
                    <div class="form-text mb-3">Exactly 4 digits. Avoid easy ones like 1234 or 0000.</div>
                    <button class="btn btn-primary w-100" type="submit"><i class="fa-solid fa-user-shield"></i> Create admin &amp; continue</button>
                </form>
            <?php endif; ?>
        </div>
    </main>
</body>

</html>