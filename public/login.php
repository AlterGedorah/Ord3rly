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

const ROLE_LABELS = ['admin' => 'Admin', 'cashier' => 'Cashier'];

$error = null;
$selected = null; // the staff member whose PIN pad is showing
$staff = [];
$next = safe_next($_GET['next'] ?? $_POST['next'] ?? null);
$staffId = (int) ($_POST['user_id'] ?? $_GET['staff'] ?? 0);

try {
    $staff = $pdo->query('SELECT * FROM public.fn_list_login_staff()')->fetchAll();
    foreach ($staff as $row) {
        if ((int) $row['user_id'] === $staffId) {
            $selected = $row;
        }
    }

    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        csrf_check();

        if ($selected !== null) {
            $lock = $pdo->prepare('SELECT public.fn_pin_lock_seconds(:id)');
            $lock->execute([':id' => $staffId]);
            $wait = (int) $lock->fetchColumn();

            if ($wait > 0) {
                $error = 'Too many wrong PINs. Try again in ' . $wait . ' seconds.';
            } else {
                $pin = (string) ($_POST['pin'] ?? '');
                $user = new User($pdo);
                $ok = preg_match('/^\d{4}$/', $pin) === 1 && $user->login($selected['username'], $pin);

                $attempt = $pdo->prepare('SELECT public.fn_pin_attempt(:id, :ok)');
                $attempt->bindValue(':id', $staffId, PDO::PARAM_INT);
                $attempt->bindValue(':ok', $ok, PDO::PARAM_BOOL);
                $attempt->execute();

                if ($ok) {
                    auth_set($user->getUserId(), $selected['username'], $user->getFullName(), $user->getRole());
                    header('Location: ' . $next);
                    exit;
                }
                $error = 'Wrong PIN. Try again.';
            }
        }
    }
} catch (\Throwable $e) {
    $error = 'Sign-in is unavailable right now: ' . friendly_error($e);
}

$initial = static fn(string $name): string => mb_strtoupper(mb_substr($name, 0, 1));
$nextQuery = '&next=' . urlencode($next);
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
        <main class="lock">
        <div class="lock-card">
            <?php if ($selected === null): ?>
                <div class="d-flex align-items-center gap-3 mb-4">
                    <div class="rail-logo lock-logo"><i class="fa-solid fa-utensils"></i></div>
                    <div>
                        <h1 class="h3 mb-0">JAME ORD3RLY</h1>
                        <div class="text-muted">PUP Sto. Tomas Canteen</div>
                    </div>
                </div>

                <?php if ($error !== null): ?>
                    <div class="alert alert-danger" role="alert"><?= e($error) ?></div>
                <?php endif; ?>

                <h2 class="h6 mb-2">Who's working?</h2>
                <div class="d-grid gap-2">
                    <?php foreach ($staff as $row): ?>
                        <a class="staff-tile" href="login.php?staff=<?= (int) $row['user_id'] ?><?= e($nextQuery) ?>">
                            <span class="avatar avatar-lg"><?= e($initial($row['full_name'])) ?></span>
                            <span class="flex-grow-1">
                                <span class="d-block fw-bold"><?= e($row['full_name']) ?></span>
                                <span class="d-block text-muted small"><?= e(ROLE_LABELS[$row['role']] ?? ucfirst($row['role'])) ?></span>
                            </span>
                            <i class="fa-solid fa-lock text-muted"></i>
                        </a>
                    <?php endforeach; ?>
                </div>
            <?php else: ?>
                <div class="text-center">
                    <span class="avatar avatar-xl mx-auto mb-3"><?= e($initial($selected['full_name'])) ?></span>
                    <h1 class="h4 mb-0"><?= e($selected['full_name']) ?></h1>
                    <div class="text-muted">Enter your 4-digit PIN</div>
                    <?php if ($error !== null): ?>
                        <div class="text-danger small fw-bold mt-2" role="alert"><?= e($error) ?></div>
                    <?php endif; ?>
                    <div class="pin-dots<?= $error !== null ? ' shake' : '' ?>" id="dots" aria-hidden="true"><i></i><i></i><i></i><i></i></div>
                </div>

                <form method="post" id="pin-form" autocomplete="off">
                    <?= csrf_field() ?>
                    <input type="hidden" name="next" value="<?= e($next) ?>">
                    <input type="hidden" name="user_id" value="<?= (int) $selected['user_id'] ?>">
                    <input type="hidden" name="pin" id="pin">
                </form>

                <div class="keypad">
                    <?php foreach (range(1, 9) as $n): ?>
                        <button class="btn" type="button" data-digit="<?= $n ?>"><?= $n ?></button>
                    <?php endforeach; ?>
                    <a class="btn" href="login.php?next=<?= e(urlencode($next)) ?>" aria-label="Choose another person"><i class="fa-solid fa-arrow-left"></i></a>
                    <button class="btn" type="button" data-digit="0">0</button>
                    <button class="btn" type="button" id="erase" aria-label="Delete last digit"><i class="fa-solid fa-delete-left"></i></button>
                </div>
                <script src="assets/js/login.js"></script>
            <?php endif; ?>
        </div>
    </main>
</body>

</html>
