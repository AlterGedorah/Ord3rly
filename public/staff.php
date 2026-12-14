<?php

declare(strict_types=1);

require_once __DIR__ . '/../config/db_conn.php';
require_once __DIR__ . '/../config/auth.php';
require_once __DIR__ . '/../models/User.php';
require_once __DIR__ . '/../models/Admin.php';

/** @var PDO $pdo */
$authUser = require_role('admin');
$admin = make_admin($pdo, $authUser);
$meId = $authUser['user_id'];

const ROLES = ['admin', 'cashier'];

/** Returns an error message, or null when the password is acceptable. */
function password_problem(string $pw): ?string
{
    if (preg_match('/^\d{4}$/', $pw) !== 1) {
        return 'PIN must be exactly 4 digits.';
    }
    return null;
}

$flash = $_SESSION['staff_flash'] ?? [];
unset($_SESSION['staff_flash']);

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $result = [];

    try {
        $action = (string) ($_POST['action'] ?? '');
        $fullName = trim((string) ($_POST['full_name'] ?? ''));
        $role = (string) ($_POST['role'] ?? '');
        $password = (string) ($_POST['password'] ?? '');

        if ($fullName === '' || mb_strlen($fullName) > 80) {
            throw new \InvalidArgumentException('Full name is required (80 characters max).');
        }
        if (!in_array($role, ROLES, true)) {
            throw new \InvalidArgumentException('Role must be admin or cashier.');
        }

        if ($action === 'create_user') {
            $username = trim((string) ($_POST['username'] ?? ''));
            if (preg_match('/^[A-Za-z0-9_.-]{3,30}$/', $username) !== 1) {
                throw new \InvalidArgumentException('Username must be 3–30 characters: letters, numbers, dot, dash or underscore.');
            }
            if (($problem = password_problem($password)) !== null) {
                throw new \InvalidArgumentException($problem);
            }
            $admin->manageStaff($username, $fullName, $role, $password);
            $result['message'] = 'Account "' . $username . '" created.';
        } elseif ($action === 'update_user') {
            $targetId = (int) ($_POST['user_id'] ?? 0);
            if ($targetId <= 0) {
                throw new \InvalidArgumentException('Unknown user.');
            }
            $newPassword = $password === '' ? null : $password;
            if ($newPassword !== null && ($problem = password_problem($newPassword)) !== null) {
                throw new \InvalidArgumentException($problem);
            }
            $admin->manageStaff('', $fullName, $role, $newPassword, $targetId, isset($_POST['is_active']));
            $result['message'] = 'Account updated.' . ($newPassword !== null ? ' PIN was reset.' : '');
        } else {
            throw new \InvalidArgumentException('Unknown action.');
        }
    } catch (\Throwable $ex) {
        $result['error'] = friendly_error($ex);
    }

    $_SESSION['staff_flash'] = $result;
    header('Location: staff.php');
    exit;
}

$message = $flash['message'] ?? null;
$error = $flash['error'] ?? null;

$staff = [];
$pendingIds = [];
try {
    $staff = $admin->listStaff();
    $pendingIds = $admin->pendingStaffIds();
} catch (\Throwable $ex) {
    $error = $error ?? friendly_error($ex);
}
$truthy = static fn(mixed $v): bool => $v === true || $v === 't' || $v === 1 || $v === '1';

$pageTitle = 'Ord3rly — Staff';
$active = 'staff';
require __DIR__ . '/partials/header.php';
?>

<div class="page">
    <div class="page-head">
        <div>
            <h1>Staff Accounts</h1>
            <p>Admins manage the menu, reports and staff. Cashiers can take orders and run the kitchen queue.</p>
        </div>
    </div>

    <?php if ($message !== null): ?>
        <div class="alert alert-success"><?= e($message) ?></div>
    <?php endif; ?>
    <?php if ($error !== null): ?>
        <div class="alert alert-danger"><?= e($error) ?></div>
    <?php endif; ?>

    <div class="row g-3">
        <div class="col-xl-4">
            <div class="card set-card">
                <h3>Add Account</h3>
                <form method="post" autocomplete="off">
                    <?= csrf_field() ?>
                    <input type="hidden" name="action" value="create_user">
                    <label class="form-label d-block">Full name
                        <input class="form-control" type="text" name="full_name" maxlength="80" required>
                    </label>
                    <label class="form-label d-block">Username
                        <input class="form-control" type="text" name="username" maxlength="30" autocapitalize="none" spellcheck="false" required>
                    </label>
                    <label class="form-label d-block">Role
                        <select class="form-select" name="role" required>
                            <option value="cashier">Cashier</option>
                            <option value="admin">Admin</option>
                        </select>
                    </label>
                    <label class="form-label d-block">PIN
                        <input class="form-control" type="password" name="password" inputmode="numeric" pattern="[0-9]{4}" maxlength="4" required autocomplete="new-password">
                        <span class="form-text">Exactly 4 digits.</span>
                    </label>
                    <button class="btn btn-primary mt-2" type="submit"><i class="fa-solid fa-user-plus"></i> Create account</button>
                </form>
            </div>
        </div>

        <div class="col-xl-8">
            <div class="card set-card table-responsive">
                <h3>All Accounts</h3>
                <table class="table mb-0">
                    <thead>
                        <tr>
                            <th>Name</th>
                            <th>Username</th>
                            <th>Role</th>
                            <th>Status</th>
                            <th style="min-width:230px"></th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php foreach ($staff as $row): ?>
                            <?php
                            $uid = (int) $row['user_id'];
                            $isMe = $uid === $meId;
                            $isActive = $truthy($row['is_active']);
                            $isPending = !$isActive && in_array($uid, $pendingIds, true);
                            ?>
                            <tr>
                                <td><?= e((string) $row['full_name']) ?><?= $isMe ? ' <span class="text-muted">(you)</span>' : '' ?></td>
                                <td><?= e((string) $row['username']) ?></td>
                                <td><span class="chip <?= $row['role'] === 'admin' ? 'chip-brand' : 'chip-ready' ?>"><?= e(ucfirst((string) $row['role'])) ?></span></td>
                                <td><span class="chip <?= $isActive ? 'chip-ok' : ($isPending ? 'chip-brand' : 'chip-bad') ?>"><?= $isActive ? 'Active' : ($isPending ? 'Pending approval' : 'Deactivated') ?></span></td>
                                <td>
                                    <details class="staff-edit">
                                        <summary><i class="fa-solid <?= $isPending ? 'fa-user-check' : 'fa-pen-to-square' ?> me-1"></i><?= $isPending ? 'Review &amp; approve' : 'Edit' ?></summary>
                                        <form method="post" autocomplete="off">
                                            <?= csrf_field() ?>
                                            <input type="hidden" name="action" value="update_user">
                                            <input type="hidden" name="user_id" value="<?= $uid ?>">
                                            <label class="form-label d-block">Full name
                                                <input class="form-control" type="text" name="full_name" maxlength="80" value="<?= e((string) $row['full_name']) ?>" required>
                                            </label>
                                            <?php if ($isMe): ?>
                                                <!-- you can't demote or deactivate yourself; the database enforces it too -->
                                                <input type="hidden" name="role" value="admin">
                                                <input type="hidden" name="is_active" value="1">
                                            <?php else: ?>
                                                <label class="form-label d-block">Role
                                                    <select class="form-select" name="role">
                                                        <?php foreach (ROLES as $r): ?>
                                                            <option value="<?= $r ?>" <?= $row['role'] === $r ? 'selected' : '' ?>><?= ucfirst($r) ?></option>
                                                        <?php endforeach; ?>
                                                    </select>
                                                </label>
                                                <label class="d-flex align-items-center gap-2 mb-2">
                                                    <input class="form-check-input mt-0" type="checkbox" name="is_active" value="1" <?= $isActive ? 'checked' : '' ?>>
                                                    <?= $isPending ? 'Approve account (tick to let them sign in)' : 'Account is active (can sign in)' ?> </label>
                                            <?php endif; ?> <label class="form-label d-block">New PIN <span class="text-muted">(leave blank to keep)</span>
                                                <input class="form-control" type="password" name="password" inputmode="numeric" pattern="[0-9]{4}" maxlength="4" autocomplete="new-password">
                                            </label>
                                            <button class="btn btn-primary btn-sm" type="submit">Save changes</button>
                                        </form>
                                    </details>
                                </td>
                            </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table>
            </div>
        </div>
    </div>
</div>

<?php require __DIR__ . '/partials/footer.php'; ?>