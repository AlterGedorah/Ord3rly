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
try {
    if ((bool) $pdo->query('SELECT public.fn_needs_setup()')->fetchColumn()) {
        header('Location: setup.php');
        exit;
    }
} catch (\Throwable $e) {
    // migration_04 not applied yet: carry on with the normal login page
}
const ROLE_LABELS = ['admin' => 'Admin', 'cashier' => 'Cashier'];

$error = null;
$notice = $_SESSION['login_notice'] ?? null; // one-time message, e.g. after signing up
unset($_SESSION['login_notice']);
$mode = (($_GET['mode'] ?? $_POST['mode'] ?? '') === 'signup') ? 'signup' : 'signin';
$old = ['full_name' => '', 'username' => ''];  // sign-up fields to refill after an error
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

        if (($_POST['action'] ?? '') === 'signup') {
            $mode = 'signup';
            $old['full_name'] = trim((string) ($_POST['full_name'] ?? ''));
            $old['username'] = trim((string) ($_POST['username'] ?? ''));
            $pin = (string) ($_POST['pin'] ?? '');
            $pin2 = (string) ($_POST['pin_confirm'] ?? '');

            // light throttle: 5 sign-up attempts per 10 minutes per browser session
            $recent = array_values(array_filter(
                (array) ($_SESSION['signup_times'] ?? []),
                static fn($t) => (int) $t > time() - 600
            ));

            if (count($recent) >= 5) {
                $error = 'Too many sign-up attempts. Please wait a few minutes.';
            } elseif ($old['full_name'] === '' || mb_strlen($old['full_name']) > 80) {
                $error = 'Full name is required (80 characters max).';
            } elseif (preg_match('/^[A-Za-z0-9_.-]{3,30}$/', $old['username']) !== 1) {
                $error = 'Username must be 3–30 characters: letters, numbers, dot, dash or underscore.';
            } elseif (preg_match('/^\d{4}$/', $pin) !== 1) {
                $error = 'PIN must be exactly 4 digits.';
            } elseif (!hash_equals($pin, $pin2)) {
                $error = 'The two PINs do not match.';
            } else {
                $recent[] = time();
                $_SESSION['signup_times'] = $recent;
                try {
                    $reg = $pdo->prepare('SELECT public.fn_register_user(:u, :h, :n)');
                    $reg->execute([
                        ':u' => $old['username'],
                        ':h' => password_hash($pin, PASSWORD_BCRYPT),
                        ':n' => $old['full_name'],
                    ]);
                    $_SESSION['login_notice'] = 'Account created for ' . $old['full_name']
                        . '. An admin needs to approve it before you can sign in.';
                    header('Location: login.php?next=' . urlencode($next));
                    exit;
                } catch (\Throwable $ex) {
                    $error = friendly_error($ex);
                }
            }
        } elseif ($selected !== null) {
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

if ($selected !== null) {
    $mode = 'signin'; // the PIN pad is always a sign-in screen
}

$initial = static fn(string $name): string => mb_strtoupper(mb_substr($name, 0, 1));
$nextQuery = '&next=' . urlencode($next);
?>
<!DOCTYPE html>
<html lang="en">

<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Ord3rly — Sign in / Sign up</title>
    <link rel="stylesheet" href="assets/css/bootstrap.min.css">
    <link rel="stylesheet" href="assets/css/fontawesome.min.css">
    <link rel="stylesheet" href="assets/css/solid.min.css">
    <link rel="stylesheet" href="assets/css/theme.css">
    <link rel="stylesheet" href="assets/css/ord3rly.css">
    <link rel="stylesheet" href="assets/css/responsive.css">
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

                <div class="auth-tabs" role="tablist">
                    <a class="<?= $mode === 'signin' ? 'on' : '' ?>" role="tab" href="login.php?next=<?= e(urlencode($next)) ?>">Sign in</a>
                    <a class="<?= $mode === 'signup' ? 'on' : '' ?>" role="tab" href="login.php?mode=signup&next=<?= e(urlencode($next)) ?>">Sign up</a>
                </div>

                <?php if ($notice !== null): ?>
                    <div class="alert alert-success" role="status"><?= e($notice) ?></div>
                <?php endif; ?>
                <?php if ($error !== null): ?>
                    <div class="alert alert-danger" role="alert"><?= e($error) ?></div>
                <?php endif; ?>

                <?php if ($mode === 'signup'): ?>
                    <h2 class="h6 mb-2">Create your account</h2>
                    <p class="text-muted small">New accounts are cashier accounts and must be approved by an admin before first sign-in.</p>
                    <form method="post" autocomplete="off" class="signup-form">
                        <?= csrf_field() ?>
                        <input type="hidden" name="action" value="signup">
                        <input type="hidden" name="mode" value="signup">
                        <input type="hidden" name="next" value="<?= e($next) ?>">
                        <label class="form-label d-block">Full name
                            <input class="form-control" type="text" name="full_name" maxlength="80" value="<?= e($old['full_name']) ?>" required>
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
                        <div class="form-text mb-3">Exactly 4 digits. You will use it to sign in.</div>
                        <button class="btn btn-primary w-100" type="submit"><i class="fa-solid fa-user-plus"></i> Create account</button>
                    </form>
                <?php else: ?>
                    <h2 class="h6 mb-2">Who's working?</h2>
                    <?php if ($staff === []): ?>
                        <div class="text-muted small">No active accounts yet. Use the Sign up tab to request one.</div>
                    <?php endif; ?>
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
                <?php endif; ?>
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