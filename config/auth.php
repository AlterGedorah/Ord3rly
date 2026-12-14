<?php
declare(strict_types=1);

/*
 * Ord3rly — authentication, role guard, CSRF and small shared helpers.
 * Every page in /public requires this file, then calls require_login()
 * (and require_role('admin') for admin-only pages).
 */

use Ord3rly\Models\Admin;
use Ord3rly\Models\Cashier;

date_default_timezone_set('Asia/Manila');

/** Seconds of inactivity before a session is logged out (12 h covers a full shift). */
const AUTH_IDLE_SECONDS = 12 * 3600;

function auth_start(): void
{
    if (session_status() === PHP_SESSION_ACTIVE) {
        return;
    }
    session_name('ord3rly_sid');
    session_set_cookie_params([
        'lifetime' => 0,
        'path' => '/',
        'httponly' => true,
        'samesite' => 'Lax',
        'secure' => !empty($_SERVER['HTTPS']),
    ]);
    session_start();
}

/** @return array{user_id:int, username:string, full_name:string, role:string}|null */
function auth_user(): ?array
{
    auth_start();
    $u = $_SESSION['auth'] ?? null;
    if (!is_array($u)) {
        return null;
    }
    if (time() - (int) ($_SESSION['auth_seen'] ?? 0) > AUTH_IDLE_SECONDS) {
        auth_clear();
        return null;
    }
    $_SESSION['auth_seen'] = time();
    return $u;
}

function auth_set(int $userId, string $username, string $fullName, string $role): void
{
    auth_start();
    session_regenerate_id(true); // prevents session fixation
    $_SESSION['auth'] = [
        'user_id' => $userId,
        'username' => $username,
        'full_name' => $fullName,
        'role' => $role,
    ];
    $_SESSION['auth_seen'] = time();
}

function auth_clear(): void
{
    auth_start();
    $_SESSION = [];
    if (ini_get('session.use_cookies')) {
        $p = session_get_cookie_params();
        setcookie(session_name(), '', [
            'expires' => time() - 42000,
            'path' => $p['path'],
            'domain' => $p['domain'],
            'secure' => $p['secure'],
            'httponly' => $p['httponly'],
            'samesite' => 'Lax',
        ]);
    }
    session_destroy();
}

/** Redirect to login.php unless someone is signed in. Returns the session user. */
function require_login(): array
{
    $user = auth_user();
    if ($user === null) {
        $self = basename((string) ($_SERVER['SCRIPT_NAME'] ?? 'index.php'));
        $next = ($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'GET' && $self !== 'login.php'
            ? '?next=' . urlencode($self)
            : '';
        header('Location: login.php' . $next);
        exit;
    }
    return $user;
}

/** Show a 403 page unless the signed-in user has one of the given roles. */
function require_role(string ...$roles): array
{
    $user = require_login();
    if (!in_array($user['role'], $roles, true)) {
        deny_access();
    }
    return $user;
}

function deny_access(): never
{
    http_response_code(403);
    $pageTitle = 'Ord3rly — Access denied';
    $active = '';
    require __DIR__ . '/../public/partials/header.php';
    echo '<div class="page"><div class="empty card-flat py-5">'
        . '<i class="fa-solid fa-lock"></i>You do not have access to this page.'
        . '<div class="mt-3"><a class="btn btn-light" href="index.php">Back to POS</a></div>'
        . '</div></div>';
    require __DIR__ . '/../public/partials/footer.php';
    exit;
}

/** Whitelist for the ?next= redirect: a plain local page name only. */
function safe_next(?string $next): string
{
    return ($next !== null && preg_match('/^[a-z_]+\.php$/', $next) === 1 && is_file(__DIR__ . '/../public/' . $next))
        ? $next
        : 'index.php';
}

/* ---------- model factories (acting user comes from the session, never from the form) ---------- */

function make_cashier(PDO $pdo, array $u): Cashier
{
    return new Cashier($pdo, userId: $u['user_id'], username: $u['username'], isActive: true, fullName: $u['full_name'], role: $u['role']);
}

function make_admin(PDO $pdo, array $u): Admin
{
    return new Admin($pdo, userId: $u['user_id'], username: $u['username'], isActive: true, fullName: $u['full_name'], role: $u['role']);
}

/* ---------- CSRF ---------- */

function csrf_token(): string
{
    auth_start();
    if (empty($_SESSION['csrf'])) {
        $_SESSION['csrf'] = bin2hex(random_bytes(32));
    }
    return $_SESSION['csrf'];
}

function csrf_field(): string
{
    return '<input type="hidden" name="csrf" value="' . htmlspecialchars(csrf_token(), ENT_QUOTES, 'UTF-8') . '">';
}

/** Call at the top of every POST handler. */
function csrf_check(): void
{
    $sent = (string) ($_POST['csrf'] ?? '');
    if ($sent === '' || !hash_equals(csrf_token(), $sent)) {
        http_response_code(419);
        exit('Your session expired or the request was invalid. Go back, refresh the page and try again.');
    }
}

/* ---------- misc helpers ---------- */

function e(?string $s): string
{
    return htmlspecialchars((string) $s, ENT_QUOTES, 'UTF-8');
}

/** PDO wraps Postgres errors in a long SQLSTATE/CONTEXT string; show only the useful "ERROR: ..." line. */
function friendly_error(\Throwable $e): string
{
    if (preg_match('/ERROR:\s+(.+?)(?:\R|$)/', $e->getMessage(), $m) === 1) {
        return trim($m[1]);
    }
    return $e->getMessage();
}

function peso(float|string|null $n): string
{
    return '₱' . number_format((float) $n, 2);
}
function refreshCurrentUser(PDO $pdo): ?array
{
    $userId = $_SESSION['user_id'] ?? null;
    if (!$userId) {
        return null;
    }

    $stmt = $pdo->prepare('SELECT user_id, full_name, role, is_active FROM fn_get_user(:id)');
    $stmt->execute([':id' => (int) $userId]);
    $user = $stmt->fetch(PDO::FETCH_ASSOC);

    if (!$user || empty($user['is_active'])) {
        $_SESSION = [];
        if (session_status() === PHP_SESSION_ACTIVE) {
            session_destroy();
        }
        return null;
    }

    // Always use DB role rather than trusting the session copy
    $_SESSION['role'] = $user['role'];
    $_SESSION['full_name'] = $user['full_name'];
    return $user;
}