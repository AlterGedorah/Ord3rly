<?php
declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';
require_once __DIR__ . '/../models/User.php';

use Ord3rly\Models\User;

/** @var PDO $pdo */
auth_start();

if (auth_user() !== null) {
    header('Location: ' . safe_next($_GET['next'] ?? null));
    exit;
}

const MAX_ATTEMPTS = 5;
const LOCK_SECONDS = 60;

$error = null;
$username = '';
$next = safe_next($_GET['next'] ?? $_POST['next'] ?? null);

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();

    $lockedUntil = (int) ($_SESSION['login_locked_until'] ?? 0);
    if ($lockedUntil > time()) {
        $error = 'Too many failed attempts. Try again in ' . ($lockedUntil - time()) . ' seconds.';
    } else {
        $username = trim((string) ($_POST['username'] ?? ''));
        $password = (string) ($_POST['password'] ?? '');

        try {
            $user = new User($pdo);
            if ($username !== '' && $password !== '' && $user->login($username, $password)) {
                unset($_SESSION['login_fails'], $_SESSION['login_locked_until']);
                auth_set($user->getUserId(), $username, $user->getFullName(), $user->getRole());
                header('Location: ' . $next);
                exit;
            }

            $fails = (int) ($_SESSION['login_fails'] ?? 0) + 1;
            $_SESSION['login_fails'] = $fails;
            if ($fails >= MAX_ATTEMPTS) {
                $_SESSION['login_fails'] = 0;
                $_SESSION['login_locked_until'] = time() + LOCK_SECONDS;
                $error = 'Too many failed attempts. Try again in ' . LOCK_SECONDS . ' seconds.';
            } else {
                $error = 'Wrong username or password.';
            }
        } catch (\Throwable $e) {
            $error = 'Sign-in is unavailable right now: ' . friendly_error($e);
        }
    }
}
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Ord3rly — Sign in</title>
    <link rel="stylesheet" href="assets/css/bootstrap.min.css">
    <link rel="stylesheet" href="assets/css/fontawesome.min.css">
    <link rel="stylesheet" href="assets/css/solid.min.css">
    <link rel="stylesheet" href="assets/css/theme.css">
    <link rel="stylesheet" href="assets/css/ord3rly.css">
</head>

<body>
    <div class="lock">
        <div class="lock-card" style="max-width:420px">
            <div class="text-center mb-4">
                <div class="rail-logo mx-auto mb-2"><i class="fa-solid fa-utensils"></i></div>
                <h1 class="h4 mb-0">JAME ORD3RLY</h1>
                <div class="text-muted small">PUP Sto. Tomas Canteen · Sign in</div>
            </div>

            <?php if ($error !== null): ?>
                <div class="alert alert-danger" role="alert"><?= e($error) ?></div>
            <?php endif; ?>

            <form method="post" autocomplete="off">
                <?= csrf_field() ?>
                <input type="hidden" name="next" value="<?= e($next) ?>">
                <label class="form-label d-block">Username
                    <input class="form-control form-control-lg" type="text" name="username" maxlength="30"
                        value="<?= e($username) ?>" autocapitalize="none" spellcheck="false" required autofocus>
                </label>
                <label class="form-label d-block mt-2">Password
                    <input class="form-control form-control-lg" type="password" name="password" maxlength="200" required>
                </label>
                <button class="btn btn-primary btn-lg w-100 mt-3" type="submit">
                    <i class="fa-solid fa-right-to-bracket"></i> Sign in
                </button>
            </form>
        </div>
    </div>
</body>

</html>
